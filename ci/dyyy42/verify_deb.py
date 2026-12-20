#!/usr/bin/env python3
"""DYYY 41.1.42 static-only DEB gate; never builds, installs or edits inputs.

CLI: --deb PATH --scheme rootless|roothide --source SOURCE/debs/DYYY
     --built-dylib PATH --output OUT [--dsym PATH] [--collect]
OUT must be absent or empty and outside SOURCE. Always emits PACKAGE-VERIFY.json
and SHA256SUMS; --collect additionally copies the DEB, DYYY.dylib and DYYY.plist.
An explicit --dsym is UUID/architecture-exact checked with xcrun, then zipped;
without it the report explicitly makes no dSYM verification claim.
"""
import argparse
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import zipfile

VERSION = "41.1.42"
PACKAGE = "com.huami.dyyy"
MANIFEST_PATH = Path(__file__).with_name("SOURCE-INPUTS.json")
SOURCE_PREFIX = "debs/DYYY/"
SOURCE_COUNT = 93
MAX_DEB = 16 * 1024 * 1024
MAX_TAR = 64 * 1024 * 1024
GENERATED_DIRS = {".theos", "packages"}
FILTER_SHA256 = "87307ef833b4039be90b49f9198e8d2e93b417f6a5f315a8ac8d4689cc26c2b6"
FILTER = {"Filter": {"Bundles": ["com.ss.iphone.ugc.Aweme", "com.ss.iphone.ugc.aweme.lite"]}}
LEGACY_DIR = "ci/dyyy-regex-cache/"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate manifest key: " + key)
        result[key] = value
    return result


def safe_name(name):
    require(bool(name) and "\\" not in name and not any(ord(c) < 32 or ord(c) == 127 for c in name),
            "unsafe tar path")
    path = PurePosixPath(name)
    require(not path.is_absolute() and ".." not in path.parts, "unsafe tar path")
    return str(path)


def checked_file(path, limit):
    path = Path(path)
    require(not path.is_symlink() and path.is_file(), "not a regular input file: " + str(path))
    require(path.stat().st_size <= limit, "input exceeds size limit: " + str(path))
    data = path.read_bytes()
    require(len(data) <= limit, "input grew beyond size limit")
    return data


def load_legacy(source_root, manifest):
    """Import the approved original parser without creating source __pycache__."""
    paths = {}
    for name in ("macho_verify.py", "verify_package.py"):
        key = LEGACY_DIR + name
        expected = manifest["files"].get(key)
        require(isinstance(expected, dict), "legacy parser missing from manifest: " + key)
        path = source_root / key
        raw = checked_file(path, 1024 * 1024)
        require(sha(raw) == expected["sha256"] and len(raw) == expected["bytes"],
                "legacy parser differs from manifest: " + key)
        paths[name] = path
    old_bytecode = sys.dont_write_bytecode
    sentinel = object()
    previous = sys.modules.get("macho_verify", sentinel)
    try:
        sys.dont_write_bytecode = True
        def load(name, path):
            spec = importlib.util.spec_from_file_location(name, path)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            return module
        macho = load("macho_verify", paths["macho_verify.py"])
        sys.modules["macho_verify"] = macho
        return load("_dyyy29_original_package", paths["verify_package.py"])
    finally:
        sys.dont_write_bytecode = old_bytecode
        if previous is sentinel:
            sys.modules.pop("macho_verify", None)
        else:
            sys.modules["macho_verify"] = previous


def verify_source(source):
    source = Path(source)
    require(not source.is_symlink() and source.is_dir(), "invalid source directory")
    source = source.resolve()
    require(source.name == "DYYY" and source.parent.name == "debs", "source must be SOURCE/debs/DYYY")
    raw_manifest = checked_file(MANIFEST_PATH, 1024 * 1024)
    manifest = json.loads(raw_manifest, object_pairs_hook=unique_object)
    require(manifest.get("version") == VERSION, "wrong source manifest version")
    entries = {key[len(SOURCE_PREFIX):]: value for key, value in manifest["files"].items()
               if key.startswith(SOURCE_PREFIX)}
    require(len(entries) == SOURCE_COUNT, "source manifest must contain exactly 93 DYYY files")
    for name in entries:
        require(safe_name(name) == name and name != ".", "unsafe source manifest path")
    actual = set()
    for root, dirs, files in os.walk(source, followlinks=False):
        root = Path(root)
        for name in list(dirs):
            path = root / name
            require(not path.is_symlink(), "source directory link: " + str(path))
            if root == source and name in GENERATED_DIRS:
                dirs.remove(name)
        for name in files:
            path = root / name
            require(not path.is_symlink() and stat.S_ISREG(path.lstat().st_mode), "source non-regular file")
            actual.add(path.relative_to(source).as_posix())
    require(actual == set(entries), "source file set differs from 93-file manifest")
    hashes = {}
    for name, expected in sorted(entries.items()):
        path = source / name
        data = checked_file(path, 16 * 1024 * 1024)
        require(sha(data) == expected["sha256"] and len(data) == expected["bytes"],
                "source hash/size differs: " + name)
        require(stat.S_IMODE(path.stat().st_mode) == expected["mode"], "source mode differs: " + name)
        hashes[name] = sha(data)
    require(hashes.get("DYYY.plist") == FILTER_SHA256, "filter source differs from approved fixed input")
    legacy = load_legacy(source.parent.parent, manifest)
    binding = {"source_files": SOURCE_COUNT, "source_sha256": hashes,
               "source_manifest": {"sha256": sha(raw_manifest), "prefix": SOURCE_PREFIX,
                                   "excluded_generated_directories": sorted(GENERATED_DIRS),
                                   "legacy_verifier_sha256": {name: manifest["files"][LEGACY_DIR + name]["sha256"]
                                                              for name in ("macho_verify.py", "verify_package.py")}}}
    return binding, legacy


def command(args):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90)
    require(p.returncode == 0, "command failed: " + args[0] + " " + p.stderr.decode(errors="replace")[-500:])
    require(len(p.stdout) <= MAX_TAR, "command output exceeds size limit")
    return p.stdout


def ar_members(raw):
    """Reject ambiguous AR wrappers before asking dpkg-deb to decompress tar."""
    require(raw.startswith(b"!<arch>\n"), "not a DEB ar archive")
    names, contents, at = [], {}, 8
    while at < len(raw):
        require(at + 60 <= len(raw), "truncated ar header")
        header = raw[at:at + 60]
        require(header[58:] == b"`\n", "invalid ar header")
        name = header[:16].decode("ascii").strip().removesuffix("/")
        text = header[48:58].strip()
        require(re.fullmatch(rb"[0-9]+", text) is not None, "invalid ar member size")
        size = int(text)
        at += 60
        require(name not in contents and at + size <= len(raw), "duplicate/truncated ar member")
        contents[name] = raw[at:at + size]
        names.append(name)
        at += size
        if size % 2:
            require(raw[at:at + 1] == b"\n", "invalid ar padding")
            at += 1
    suffixes = ("", ".gz", ".xz", ".bz2", ".lzma", ".zst")
    require(len(names) == 3 and names[0] == "debian-binary" and contents[names[0]] == b"2.0\n",
            "unexpected DEB ar members/version")
    require(names[1] in {"control.tar" + x for x in suffixes}
            and names[2] in {"data.tar" + x for x in suffixes}, "unexpected DEB tar members/order")
    return names


def tar_members(raw, legacy):
    """Harden the original tar parser: numeric owners, full modes, no aliases."""
    require(len(raw) <= MAX_TAR and len(raw) % 512 == 0, "invalid tar size")
    seen = set()
    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as archive:
        for member in archive:
            require(len(seen) < 128, "too many tar members")
            name = safe_name(member.name)
            require(name not in seen, "duplicate tar path")
            seen.add(name)
            require(member.type in (tarfile.REGTYPE, tarfile.AREGTYPE, tarfile.DIRTYPE)
                    and not member.issparse(), "unexpected link/device/sparse member")
            require(member.isdir() or name != ".", "tar root must be a directory")
            require((member.uid, member.gid) == (0, 0), "tar owner must be numeric 0:0: " + name)
            require(member.mode in (0o644, 0o755), "unexpected tar mode: " + name)
            require(not member.isdir() or member.mode == 0o755, "directory mode not 0755")
            require(0 <= member.size <= MAX_TAR and (not member.isdir() or member.size == 0),
                    "invalid tar member size")
        require(not any(raw[archive.offset:]), "nonzero data after tar end")
    result = legacy.tar_members(raw)
    require(set(result) == seen, "tar parser path disagreement")
    return result


def member_report(member):
    return {key: member[key] for key in ("mode", "uid", "gid", "uname", "gname", "directory")}


def verify(deb, scheme, source, built_dylib):
    """Return (report, dylib_bytes, filter_bytes); do not write any inputs."""
    require(scheme in ("rootless", "roothide"), "unknown scheme")
    source = Path(source)
    binding, legacy = verify_source(source)
    deb = Path(deb)
    raw = checked_file(deb, MAX_DEB)
    wrapper = ar_members(raw)
    built = checked_file(built_dylib, 32 * 1024 * 1024)
    # dpkg-deb sees an immutable host snapshot, not a possibly changing build path.
    with tempfile.TemporaryDirectory(prefix="dyyy29-deb-") as tmp:
        snapshot = Path(tmp) / "input.deb"
        snapshot.write_bytes(raw)
        control = tar_members(command(["dpkg-deb", "--ctrl-tarfile", str(snapshot)]), legacy)
        payload = tar_members(command(["dpkg-deb", "--fsys-tarfile", str(snapshot)]), legacy)
    controls = {key: value for key, value in control.items() if not value["directory"]}
    require(set(controls) == {"control"}, "unexpected maintainer script/metadata")
    require({key for key, value in control.items() if value["directory"]} <= {"."},
            "unexpected control directory")
    require(controls["control"]["mode"] == 0o644, "wrong control mode")
    meta = legacy.fields(controls["control"]["data"])
    expected = legacy.fields((source / "control").read_bytes())
    architecture = "iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64"
    require(expected.get("Version") == VERSION and expected.get("Package") == PACKAGE,
            "source version/package differs")
    require(meta.get("Package") == PACKAGE and meta.get("Version") == VERSION
            and meta.get("Architecture") == architecture, "wrong package/version/architecture")
    for key, value in expected.items():
        if key not in ("Version", "Architecture"):
            require(meta.get(key) == value, "source control differs: " + key)
    require(set(meta) == set(expected) | {"Installed-Size"}, "unexpected package metadata")
    require(re.fullmatch(r"[0-9]+", meta["Installed-Size"]) is not None, "invalid Installed-Size")
    stem = ("var/jb/" if scheme == "rootless" else "") + "Library/MobileSubstrate/DynamicLibraries/"
    expected_files = {stem + "DYYY.dylib", stem + "DYYY.plist"}
    files = {key: value for key, value in payload.items() if not value["directory"]}
    require(set(files) == expected_files, "unexpected package payload")
    allowed_dirs = {"."}
    for name in expected_files:
        allowed_dirs.update(str(parent) for parent in PurePosixPath(name).parents)
    require({key for key, value in payload.items() if value["directory"]} == allowed_dirs,
            "unexpected/missing package directories")
    library, filtering = files[stem + "DYYY.dylib"], files[stem + "DYYY.plist"]
    require(library["mode"] == 0o755 and filtering["mode"] == 0o644, "wrong dylib/filter modes")
    require(plistlib.loads(filtering["data"]) == FILTER, "filter meaning not source-identical")
    require(built == library["data"], "built-dylib != DEB payload")
    image = legacy.verify_dual(library["data"])
    install = ("@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib"
               if scheme == "roothide" else "@rpath/DYYY.dylib")
    for item in image["slices"]:
        require(item["install_name"] == install, "wrong scheme-specific install name")
        require(item["minimum_os"] == "14.0.0", "deployment minimum changed from approved source")
        require(item["signature"]["xml_entitlements"] is None, "unexpected entitlements")
        require(all(target.startswith("/System/Library/") or target in
                    ("/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib", "/usr/lib/libSystem.B.dylib")
                    for target in item["load_targets"]), "unexpected dependency target")
    result = {
        "schema": "dyyy29-static-v1", "status": "PASS", "scheme": scheme, "package": meta,
        "deb_sha256": sha(raw), "deb_bytes": len(raw), "ar_members": wrapper,
        "built_dylib_sha256": sha(built), "built_dylib_matches_payload": True,
        "payload_files": {name: dict(member_report(value), sha256=sha(value["data"]),
                                     bytes=len(value["data"])) for name, value in sorted(files.items())},
        "payload_directories": {name: member_report(value) for name, value in sorted(payload.items())
                                if value["directory"]},
        "control_entries": {name: member_report(value) for name, value in sorted(control.items())},
        "control_files": ["control"], "maintainer_scripts": [],
        "maintainer_scripts_state": "VERIFIED_ABSENT_CONTROL_ONLY",
        "maintainer_scripts_absent": {name: True for name in ("preinst", "postinst", "prerm", "postrm", "config", "triggers")},
        "numeric_owner_state": "VERIFIED_ALL_CONTROL_AND_PAYLOAD_0_0", "numeric_owner_warning": [],
        "filter_state": "SOURCE_ANCHORED_SEMANTICS_MATCH", "image": image,
        "dsym": [], "dsym_state": "NOT_REQUESTED_NOT_VERIFIED",
        "verification_scope": "HOST_STATIC_ONLY", "runtime_verified": False,
        "source_binding_scope": "89 manifest inputs plus original parsers; generated .theos/packages excluded",
        "not_verified": ["Apple trust, signature special slots and resources",
                         "compiler/toolchain provenance (SDK load-command metadata only)",
                         "installation, RootHide/TrollFools loading or injection", "feature operation",
                         "power/temperature", "dSYM (not supplied)"],
        "product_files_modified": False,
    }
    result.update(binding)
    return result, library["data"], filtering["data"]


def uuid_pairs(text):
    pairs = []
    pattern = r"UUID:\s+([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s+\((arm64e?)\)\s+.+"
    for line in text.splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(pattern, line.strip())
        require(match is not None, "unexpected dwarfdump UUID output")
        pairs.append((match[2], match[1].replace("-", "").lower()))
    require(len(pairs) == 2 and len(set(pairs)) == 2, "dSYM must have exactly two unique architecture/UUID records")
    return set(pairs)


def collect_dsym(dsym, out, result):
    """Check one explicit complete dual dSYM; never auto-discover or accept a subset."""
    root = Path(dsym)
    require(not root.is_symlink() and root.is_dir() and root.name.endswith(".dSYM"), "invalid dSYM bundle")
    require(safe_name(root.name) == root.name, "unsafe dSYM name")
    with tempfile.TemporaryDirectory(prefix="dyyy29-dsym-") as tmp:
        snapshot = Path(tmp) / root.name
        snapshot.mkdir()
        paths, total = [], 0
        for directory, dirs, files in os.walk(root, followlinks=False):
            directory = Path(directory)
            for name in dirs:
                require(not (directory / name).is_symlink(), "dSYM directory link")
            for name in files:
                path = directory / name
                relative = path.relative_to(root)
                require(safe_name(relative.as_posix()) == relative.as_posix(), "unsafe dSYM path")
                data = checked_file(path, 512 * 1024 * 1024)
                total += len(data)
                require(total <= 512 * 1024 * 1024 and len(paths) < 4096, "dSYM exceeds size/file limit")
                copied = snapshot / relative
                copied.parent.mkdir(parents=True, exist_ok=True)
                copied.write_bytes(data)
                paths.append(copied)
        require(paths, "empty dSYM bundle")
        actual = uuid_pairs(command(["xcrun", "dwarfdump", "--uuid", str(snapshot)]).decode())
        expected = {(item["arch"], item["uuid"].lower()) for item in result["image"]["slices"]}
        require(actual == expected, "dSYM UUID/architecture set does not exactly match dylib")
        archive = out / "DYYY.dylib.dSYM.zip"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as zipped:
            for path in sorted(paths):
                zipped.write(path, path.relative_to(snapshot.parent).as_posix())
    result["dsym"] = [{"file": archive.name, "sha256": sha(archive.read_bytes()),
                       "uuids": sorted(uuid for _, uuid in actual),
                       "architecture_uuids": {arch: uuid for arch, uuid in sorted(actual)}}]
    result["dsym_state"] = "EXACT_UUID_ARCH_MATCH_ZIPPED"
    result["not_verified"].remove("dSYM (not supplied)")


def output_path(path, source):
    path = Path(path)
    require(not path.is_symlink(), "output must not be a symlink")
    path = path.resolve()
    source_root = Path(source).resolve().parent.parent
    require(path != source_root and source_root not in path.parents, "output must be outside source repository")
    if path.exists():
        require(path.is_dir() and not any(path.iterdir()), "output must be absent or empty (no stale PASS)")
    return path


def write_output(out, source, deb, result, library, filtering, collect=False, dsym=None):
    out = output_path(out, source)
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".dyyy29-output-", dir=out.parent) as tmp:
        stage = Path(tmp)
        result["collected_files"] = []
        if collect:
            name = Path(deb).name
            reserved = {"PACKAGE-VERIFY.json", "SHA256SUMS", "DYYY.dylib", "DYYY.plist", "DYYY.dylib.dSYM.zip"}
            require(safe_name(name) == name and name not in reserved, "unsafe/colliding DEB basename")
            raw = checked_file(deb, MAX_DEB)
            require(sha(raw) == result["deb_sha256"] and len(raw) == result["deb_bytes"], "DEB changed since verification")
            for filename, data, mode in ((name, raw, 0o644), ("DYYY.dylib", library, 0o755), ("DYYY.plist", filtering, 0o644)):
                (stage / filename).write_bytes(data)
                (stage / filename).chmod(mode)
                result["collected_files"].append(filename)
        if dsym is not None:
            collect_dsym(dsym, stage, result)
            result["collected_files"].append("DYYY.dylib.dSYM.zip")
        report = stage / "PACKAGE-VERIFY.json"
        report.write_text(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        report.chmod(0o644)
        names = sorted(path.name for path in stage.iterdir() if path.is_file())
        (stage / "SHA256SUMS").write_text("".join(sha((stage / name).read_bytes()) + "  " + name + "\n" for name in names), encoding="utf-8")
        (stage / "SHA256SUMS").chmod(0o644)
        output_path(out, source)  # Recheck destination before the atomic publish.
        os.replace(stage, out)
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deb", required=True)
    parser.add_argument("--scheme", required=True, choices=("rootless", "roothide"))
    parser.add_argument("--source", required=True)
    parser.add_argument("--built-dylib", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--dsym")
    parser.add_argument("--collect", action="store_true")
    args = parser.parse_args(argv)
    try:
        out = output_path(args.output, args.source)
        result, library, filtering = verify(args.deb, args.scheme, args.source, args.built_dylib)
        write_output(out, args.source, args.deb, result, library, filtering, args.collect, args.dsym)
        print("PACKAGE_STATIC_PASS", args.scheme, result["deb_sha256"], "HOST_STATIC_ONLY", flush=True)
        return 0
    except Exception as error:
        print("PACKAGE_VERIFY_FAIL: " + str(error), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
