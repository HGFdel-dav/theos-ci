#!/usr/bin/env python3
"""Extract and inspect a Debian package without dpkg.

Only what this project needs: read the ar archive, decode control.tar.* and
data.tar.* members, print the control stanza as "Key: value" lines, list the
payload, and unpack it to a directory.

Usage:
  deb_extract.py <pkg.deb> <dest-dir> [--manifest out.txt] [--control out.txt]
"""

from __future__ import annotations

import argparse
import io
import lzma
import pathlib
import sys
import tarfile


AR_MAGIC = b"!<arch>\n"


def iter_ar(data: bytes):
    """Yield (name, payload) for each regular member of an ar archive."""
    if not data.startswith(AR_MAGIC):
        raise SystemExit("not an ar archive (missing !<arch> magic)")
    offset = len(AR_MAGIC)
    while offset + 60 <= len(data):
        header = data[offset:offset + 60]
        name = header[:16].decode("ascii", "replace").strip()
        size_text = header[48:58].decode("ascii", "replace").strip()
        if not size_text:
            break
        try:
            size = int(size_text)
        except ValueError:
            raise SystemExit(f"corrupt ar member size: {size_text!r}")
        start = offset + 60
        end = start + size
        if end > len(data):
            raise SystemExit(f"truncated ar member: {name}")
        if name.endswith("/"):
            name = name[:-1]
        yield name, data[start:end]
        offset = end + (size % 2)  # members are 2-byte aligned


def decompress(name: str, payload: bytes) -> bytes:
    lowered = name.lower()
    if lowered.endswith(".xz"):
        return lzma.decompress(payload)
    if lowered.endswith(".gz"):
        import gzip
        return gzip.decompress(payload)
    if lowered.endswith(".zst"):
        try:
            import zstandard  # type: ignore
        except ImportError:
            raise SystemExit("zstd payload unsupported without zstandard module")
        return zstandard.ZstdDecompressor().decompress(payload)
    if lowered.endswith(".tar"):
        return payload
    if lowered.endswith(".lzma"):
        return lzma.decompress(payload)
    raise SystemExit(f"unsupported compression for {name}")


def read_tar(blob: bytes) -> tarfile.TarFile:
    return tarfile.open(fileobj=io.BytesIO(blob), mode="r:")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("deb")
    parser.add_argument("dest")
    parser.add_argument("--manifest")
    parser.add_argument("--control")
    args = parser.parse_args(argv)

    raw = pathlib.Path(args.deb).read_bytes()
    members = dict(iter_ar(raw))

    data_name = control_name = None
    for name in members:
        if name.startswith("data.tar"):
            data_name = name
        elif name.startswith("control.tar"):
            control_name = name
    if data_name is None or control_name is None:
        raise SystemExit(f"missing control/data members: {sorted(members)}")

    control_tar = read_tar(decompress(control_name, members[control_name]))
    control_text = ""
    for entry in control_tar.getmembers():
        if entry.isfile() and entry.name.lstrip("./") == "control":
            control_text = control_tar.extractfile(entry).read().decode("utf-8")
            break
    if not control_text:
        raise SystemExit("control file not found in control archive")
    stanza = control_text.strip() + "\n"

    if args.control:
        control_out = pathlib.Path(args.control)
        control_out.parent.mkdir(parents=True, exist_ok=True)
        control_out.write_text(stanza, encoding="utf-8")
    sys.stdout.write(stanza)

    data_tar = read_tar(decompress(data_name, members[data_name]))
    dest = pathlib.Path(args.dest)
    dest.mkdir(parents=True, exist_ok=True)
    lines = []
    for entry in data_tar.getmembers():
        name = entry.name.lstrip("./")
        if not name:
            continue
        mode = format(entry.mode & 0o7777, "04o")
        size = entry.size if entry.isfile() else 0
        lines.append(f"{mode} {size:>9} {name}")
        if entry.isdir():
            (dest / name).mkdir(parents=True, exist_ok=True)
        elif entry.issym():
            target = dest / name
            target.parent.mkdir(parents=True, exist_ok=True)
            if target.exists() or target.is_symlink():
                target.unlink()
            target.symlink_to(entry.linkname)
        elif entry.isfile():
            target = dest / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with data_tar.extractfile(entry) as src, open(target, "wb") as out:
                out.write(src.read())
            target.chmod(entry.mode & 0o7777)

    manifest = "\n".join(lines) + "\n"
    if args.manifest:
        manifest_out = pathlib.Path(args.manifest)
        manifest_out.parent.mkdir(parents=True, exist_ok=True)
        manifest_out.write_text(manifest, encoding="utf-8")
    sys.stdout.write(manifest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
