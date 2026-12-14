#!/usr/bin/env python3
"""Strict, bounded, static verification of the 0.1.9 RootHide DEB.

The verifier never extracts to disk, executes package content, or establishes
Apple trust/runtime compatibility. All archives and Mach-O data are inspected
in memory with size and structural bounds.
"""
import argparse
import hashlib
import json
import lzma
import os
from pathlib import Path
import plistlib
import re
import stat
import struct
import sys
import zlib

try:
    import macho_verify
except ImportError:  # package-style import
    from . import macho_verify

PACKAGE = "com.local.systemkeyboardunifier"
VERSION = "0.1.9"
ARCHITECTURE = "iphoneos-arm64e"
DIR_MODE = 0o755
MAX_DEB = 16 * 1024 * 1024
MAX_CONTROL_TAR = 256 * 1024
MAX_DATA_TAR = 24 * 1024 * 1024

DYLIB_PATH = "Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.dylib"
PREFBIN_PATH = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/LocalSystemKeyboardUnifierPrefs"
FILTER_PATH = "Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.plist"
INFO_PATH = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/Info.plist"
ROOT_PATH = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/LocalSystemKeyboardUnifierRoot.plist"
LOADER_PATH = "Library/PreferenceLoader/Preferences/LocalSystemKeyboardUnifierPrefs.plist"
ICON_PATHS = (
    "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/icon.png",
    "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/icon@2x.png",
    "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/icon@3x.png",
)
BINARY_PATHS = (DYLIB_PATH, PREFBIN_PATH)
EXPECTED_FILES = {
    DYLIB_PATH: 0o755,
    PREFBIN_PATH: 0o755,
    FILTER_PATH: 0o644,
    INFO_PATH: 0o644,
    ROOT_PATH: 0o644,
    LOADER_PATH: 0o644,
    ICON_PATHS[0]: 0o644,
    ICON_PATHS[1]: 0o644,
    ICON_PATHS[2]: 0o644,
}


def require(condition, message):
    """Raise ValueError for any failed verification condition."""
    if not condition:
        raise ValueError(message)


def _bounded_read(path, limit, label):
    path = Path(path)
    try:
        info = path.lstat()
    except OSError:
        raise
    require(stat.S_ISREG(info.st_mode), label + " must be a regular non-symlink file")
    require(info.st_size <= limit, label + " size limit exceeded")
    data = path.read_bytes()
    require(len(data) <= limit, label + " size limit exceeded")
    return data


def _ar_number(field, base, label):
    raw = field.strip(b" \0")
    require(raw and all(c in (b"0123456789" if base == 10 else b"01234567") for c in [bytes([v]) for v in raw]),
            "invalid ar " + label)
    try:
        return int(raw, base)
    except ValueError as exc:
        raise ValueError("invalid ar " + label) from exc


def _ar_members(raw):
    """Parse ordinary System-V ar members; reject truncation and duplicates."""
    require(isinstance(raw, bytes), "ar input must be bytes")
    require(len(raw) <= MAX_DEB, "DEB size limit exceeded")
    require(raw.startswith(b"!<arch>\n"), "invalid ar global header")
    members = {}
    pos = 8
    while pos < len(raw):
        require(len(raw) - pos >= 60, "truncated ar member header")
        header = raw[pos:pos + 60]
        require(header[58:60] == b"`\n", "invalid ar member header terminator")
        try:
            name_field = header[:16].decode("ascii", "strict").rstrip(" ")
        except UnicodeDecodeError as exc:
            raise ValueError("invalid non-ASCII ar member name") from exc
        require(name_field and not name_field.startswith(("#1/", "/")), "unsupported ar member name encoding")
        name = name_field[:-1] if name_field.endswith("/") else name_field
        require(name and "/" not in name and "\\" not in name and name not in (".", ".."),
                "unsafe ar member name")
        mtime = _ar_number(header[16:28], 10, "timestamp")
        uid = _ar_number(header[28:34], 10, "uid")
        gid = _ar_number(header[34:40], 10, "gid")
        mode = _ar_number(header[40:48], 8, "mode")
        size = _ar_number(header[48:58], 10, "size")
        start = pos + 60
        end = start + size
        require(end >= start and end <= len(raw), "ar member bounds: " + name)
        require(name not in members, "duplicate ar member: " + name)
        content = raw[start:end]
        pos = end
        if size & 1:
            require(pos < len(raw), "ar member bounds: " + name)
            require(raw[pos:pos + 1] == b"\n", "invalid ar member padding: " + name)
            pos += 1
        members[name] = {"bytes": content, "size": size, "mode": mode,
                         "mtime": mtime, "uid": uid, "gid": gid}
    require(pos == len(raw), "trailing ar bytes")
    return members


def _decompress(member, limit, label):
    """Decode one complete gzip or XZ stream with a hard output cap."""
    require(isinstance(member, bytes), label + " compressed input must be bytes")
    require(len(member) <= MAX_DEB, label + " compressed-size limit exceeded")
    require(isinstance(limit, int) and limit >= 0, "invalid decompressed-size limit")
    output = bytearray()
    try:
        if label.endswith(".gz"):
            decoder = zlib.decompressobj(16 + zlib.MAX_WBITS)
            for offset in range(0, len(member), 64 * 1024):
                chunk = member[offset:offset + 64 * 1024]
                pending = chunk
                while pending:
                    piece = decoder.decompress(pending, min(1024 * 1024, limit + 1 - len(output)))
                    output.extend(piece)
                    require(len(output) <= limit, label + " decompressed-size limit exceeded")
                    pending = decoder.unconsumed_tail
                    if decoder.eof:
                        require(not decoder.unused_data and not pending and offset + len(chunk) == len(member),
                                label + " trailing/concatenated compressed data")
                        break
                    if not pending:
                        break
                if decoder.eof:
                    break
            require(decoder.eof, label + " incomplete compressed stream")
            require(not decoder.unused_data and not decoder.unconsumed_tail,
                    label + " trailing/concatenated compressed data")
        elif label.endswith(".xz"):
            decoder = lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
            for offset in range(0, len(member), 64 * 1024):
                chunk = member[offset:offset + 64 * 1024]
                require(not decoder.eof, label + " trailing/concatenated compressed data")
                pending = chunk
                while True:
                    piece = decoder.decompress(pending, max_length=min(1024 * 1024, limit + 1 - len(output)))
                    output.extend(piece)
                    require(len(output) <= limit, label + " decompressed-size limit exceeded")
                    require(not decoder.unused_data, label + " trailing/concatenated compressed data")
                    if decoder.eof:
                        require(offset + len(chunk) == len(member), label + " trailing compressed data")
                        break
                    if decoder.needs_input:
                        break
                    pending = b""
                if decoder.eof:
                    break
            require(decoder.eof, label + " incomplete compressed stream")
            require(not decoder.unused_data, label + " trailing/concatenated compressed data")
        else:
            raise ValueError("unsupported compressed archive: " + label)
        return bytes(output)
    except (OSError, EOFError, lzma.LZMAError, zlib.error) as exc:
        raise ValueError("invalid compressed archive " + label + ": " + str(exc)) from exc


def _parse_control(raw):
    """Parse a strict Debian control stanza, retaining continuation text."""
    if isinstance(raw, bytes):
        try:
            text = raw.decode("utf-8", "strict")
        except UnicodeDecodeError as exc:
            raise ValueError("control file is not UTF-8") from exc
    else:
        require(isinstance(raw, str), "control input must be bytes or text")
        text = raw
    require("\0" not in text and "\r" not in text, "invalid control line ending or NUL")
    fields = {}
    current = None
    for line_number, line in enumerate(text.split("\n"), 1):
        if not line:
            require(line_number == len(text.split("\n")), "multiple/embedded control stanzas are forbidden")
            continue
        if line[0] in " \t":
            require(current is not None, "orphan control continuation line")
            fields[current] += "\n" + line[1:]
            continue
        require(":" in line, "malformed control field at line %d" % line_number)
        key, value = line.split(":", 1)
        require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*", key) is not None,
                "invalid control field name at line %d" % line_number)
        lowered = key.lower()
        require(lowered not in (k.lower() for k in fields), "duplicate control field: " + key)
        require(value.startswith(" ") and not value.startswith("  "),
                "invalid control field separator: " + key)
        fields[key] = value[1:]
        current = key
    require(fields, "empty control file")
    return fields


def _tar_octal(field, label):
    """Decode a POSIX tar octal number; base-256 extensions are not allowed."""
    require(field and not (field[0] & 0x80), "invalid tar " + label)
    raw = field.strip(b" \0")
    if not raw:
        return 0
    require(all(48 <= value <= 55 for value in raw), "invalid tar " + label)
    try:
        return int(raw, 8)
    except ValueError as exc:
        raise ValueError("invalid tar " + label) from exc


def _tar_string(field, label):
    stop = field.find(b"\0")
    if stop < 0:
        stop = len(field)
    raw = field[:stop]
    require(not any(field[stop + 1:]) if stop < len(field) else True,
            "invalid tar " + label + " padding")
    try:
        return raw.decode("utf-8", "strict")
    except UnicodeDecodeError as exc:
        raise ValueError("tar " + label + " is not UTF-8") from exc


def _tar_members(raw, label):
    """Parse bounded USTAR regular files/directories; never follow extensions."""
    require(isinstance(raw, bytes), "tar input must be bytes")
    limit = MAX_CONTROL_TAR if label == "control" else MAX_DATA_TAR
    require(len(raw) <= limit, label + " tar size limit exceeded")
    require(len(raw) >= 1024 and len(raw) % 512 == 0, "invalid/truncated tar archive length")
    members = {}
    pos = 0
    ended = False
    entries = 0
    while pos + 512 <= len(raw):
        header = raw[pos:pos + 512]
        if header == bytes(512):
            require(pos + 1024 <= len(raw) and raw[pos + 512:pos + 1024] == bytes(512),
                    "bad tar end marker")
            require(not any(raw[pos + 1024:]), "nonzero data after tar end marker")
            ended = True
            break
        entries += 1
        require(entries <= 100000, "tar entry count limit exceeded")
        stored_checksum = _tar_octal(header[148:156], "checksum")
        check = bytearray(header)
        check[148:156] = b"        "
        require(sum(check) == stored_checksum, "tar header checksum mismatch")
        try:
            magic = header[257:263]
            version = header[263:265]
            require(magic in (b"ustar\0", b"ustar ") and version in (b"00", b"  "),
                    "unsupported tar header format")
            name = _tar_string(header[0:100], "name")
            prefix = _tar_string(header[345:500], "prefix")
            if prefix:
                name = prefix + "/" + name
            require(name, "empty tar member name")
            mode = _tar_octal(header[100:108], "mode")
            uid = _tar_octal(header[108:116], "uid")
            gid = _tar_octal(header[116:124], "gid")
            size = _tar_octal(header[124:136], "size")
            _tar_octal(header[136:148], "mtime")
            typeflag = header[156:157]
            linkname = _tar_string(header[157:257], "link name")
            devmajor = _tar_octal(header[329:337], "device major")
            devminor = _tar_octal(header[337:345], "device minor")
        except (IndexError, struct.error) as exc:
            raise ValueError("malformed tar header") from exc
        require(not (mode & ~0o7777), "invalid tar mode")
        require(uid == 0 and gid == 0,
                "non-root tar owner is forbidden for %r (uid=%d gid=%d)" % (name, uid, gid))
        if typeflag in (b"x", b"g", b"L", b"K"):
            raise ValueError("tar links/extensions/special files are forbidden")
        require(typeflag in (b"0", b"\0", b"5"),
                "tar links/extensions/special files are forbidden")
        require(not linkname and devmajor == 0 and devminor == 0,
                "tar links/extensions/special files are forbidden")
        start = pos + 512
        end = start + size
        padded_end = end + ((-size) % 512)
        require(end >= start and padded_end <= len(raw), "truncated tar member: " + name)
        content = raw[start:end]
        require(not any(raw[end:padded_end]), "nonzero tar member padding: " + name)
        pos = padded_end

        if name in (".", "./"):
            require(typeflag == b"5" and size == 0 and mode == DIR_MODE,
                    "invalid tar archive-root directory")
            continue
        require(not name.startswith("/") and "\\" not in name and "\0" not in name,
                "unsafe tar member path: " + repr(name))
        if name.startswith("./"):
            name = name[2:]
        is_dir = typeflag == b"5"
        if is_dir:
            require(size == 0, "invalid tar directory entry: " + name)
            if name.endswith("/"):
                name = name[:-1]
        else:
            require(not name.endswith("/"), "invalid tar file path: " + name)
        parts = name.split("/")
        require(name and all(part not in ("", ".", "..") for part in parts),
                "unsafe tar member path: " + repr(name))
        require(name not in members, "duplicate tar member: " + name)
        require(mode == (DIR_MODE if is_dir else mode & 0o777), "invalid tar mode: " + name)
        members[name] = {"kind": "directory" if is_dir else "file", "bytes": content,
                         "mode": mode, "uid": uid, "gid": gid}
    require(ended, "missing tar end marker")
    return members


def _canonical_plist(data, label):
    try:
        value = plistlib.loads(data)
    except Exception as exc:
        raise ValueError("invalid " + label + " plist: " + str(exc)) from exc
    try:
        canonical = plistlib.dumps(value, sort_keys=True)
    except Exception as exc:
        raise ValueError("unsupported " + label + " plist value") from exc
    return value, canonical


def _validate_png(data, expected_size, label):
    """Validate PNG framing, CRCs, RGBA IHDR and bounded decoded scanlines."""
    require(isinstance(data, bytes) and len(data) >= 57 and data.startswith(b"\x89PNG\r\n\x1a\n"),
            "invalid PNG: " + label)
    pos = 8
    chunks = []
    saw_idat = False
    idat_done = False
    ended = False
    compressed = bytearray()
    width = height = None
    while pos < len(data):
        require(pos + 12 <= len(data), "truncated PNG chunk: " + label)
        length = struct.unpack_from(">I", data, pos)[0]
        kind = data[pos + 4:pos + 8]
        end = pos + 12 + length
        require(end <= len(data), "truncated PNG chunk: " + label)
        body = data[pos + 8:pos + 8 + length]
        crc = struct.unpack_from(">I", data, pos + 8 + length)[0]
        require(zlib.crc32(kind + body) & 0xffffffff == crc, "PNG CRC mismatch: " + label)
        require(kind.isalpha() and kind[0] & 0x20 == 0, "invalid/ancillary PNG chunk: " + label)
        if not chunks:
            require(kind == b"IHDR" and length == 13, "PNG IHDR must be first: " + label)
            width, height, depth, color, compression, filtering, interlace = struct.unpack(">IIBBBBB", body)
            require((width, height) == (expected_size, expected_size) and depth == 8 and color == 6
                    and compression == filtering == interlace == 0,
                    "PNG must be non-interlaced RGBA8 at exact dimensions: " + label)
        elif kind == b"IHDR":
            raise ValueError("duplicate PNG IHDR: " + label)
        if kind == b"IDAT":
            require(not idat_done and len(compressed) <= 1024 * 1024 - length,
                    "invalid/oversized PNG IDAT: " + label)
            saw_idat = True
            compressed.extend(body)
        else:
            if saw_idat:
                idat_done = True
            require(kind in (b"IHDR", b"IEND", b"sRGB", b"gAMA", b"cHRM", b"pHYs"),
                    "unsupported PNG chunk: " + label)
            if kind == b"IEND":
                require(length == 0 and saw_idat and end == len(data), "invalid PNG IEND: " + label)
                ended = True
                break
        chunks.append(kind)
        pos = end
    require(ended, "missing PNG IEND: " + label)
    decoder = zlib.decompressobj()
    try:
        scanlines = decoder.decompress(bytes(compressed), (width * 4 + 1) * height + 1)
        scanlines += decoder.flush()
    except zlib.error as exc:
        raise ValueError("invalid PNG image data: " + label) from exc
    require(decoder.eof and not decoder.unused_data and not decoder.unconsumed_tail,
            "invalid PNG compressed stream: " + label)
    row_size = width * 4 + 1
    require(len(scanlines) == row_size * height, "PNG scanline length mismatch: " + label)
    require(all(scanlines[row * row_size] <= 4 for row in range(height)), "invalid PNG filter: " + label)
    return {"width": width, "height": height, "format": "RGBA8", "sha256": hashlib.sha256(data).hexdigest()}


def _read_source(root, relative):
    path = root / relative
    return _bounded_read(path, MAX_DATA_TAR, "source file " + relative)


def _same_source_plist(data, source_data, label, require_source_bytes=False):
    value, canonical = _canonical_plist(data, label)
    expected, expected_canonical = _canonical_plist(source_data, "source " + label)
    require(canonical == expected_canonical, label + " semantic plist mismatch with source")
    if require_source_bytes:
        require(data == source_data, label + " bytes differ from exact source payload")
    return value


def _preference_item(root, key):
    require(isinstance(root, dict) and isinstance(root.get("items"), list),
            "preference specifiers semantic plist mismatch with source")
    matches = [item for item in root["items"] if isinstance(item, dict) and item.get("key") == key]
    require(len(matches) == 1, "preference default missing/duplicate: " + key)
    return matches[0]


def _validate_preference_defaults(root):
    enabled = _preference_item(root, "enabled")
    require(type(enabled.get("default")) is bool and enabled["default"] is False,
            "user preference enabled default must be boolean false")
    require(type(enabled.get("enabled")) is bool and enabled["enabled"] is True,
            "user preference enabled control must remain available")
    expected = {
        "enableSmoothCaret": (False, bool),
        "lowerKeyboardBottomHeight": (0, int),
        "lexiconEnabled": (False, bool),
    }
    for key, (default, value_type) in expected.items():
        item = _preference_item(root, key)
        require(type(item.get("default")) is value_type and item["default"] == default,
                "disabled preference default/type mismatch: " + key)
        require(type(item.get("enabled")) is bool and item["enabled"] is False,
                "unimplemented preference must remain disabled: " + key)


def _verify_control_archive(raw, source_root):
    entries = _tar_members(raw, "control")
    files = {name: item for name, item in entries.items() if item["kind"] == "file"}
    directories = {name: item for name, item in entries.items() if item["kind"] == "directory"}
    allowed_files = {"control", "md5sums"}
    unsupported = sorted(set(files) - allowed_files)
    if unsupported:
        raise ValueError("maintainer scripts or unsupported control files are forbidden: " + ", ".join(unsupported))
    require(not directories, "unsupported control archive directories: " + ", ".join(sorted(directories)))
    require("control" in files, "control archive is missing control")
    for name, item in files.items():
        require(item["mode"] == 0o644, "control file mode mismatch: " + name)
    actual = _parse_control(files["control"]["bytes"])
    source_bytes = _read_source(source_root, "plugin/control")
    expected = _parse_control(source_bytes)
    actual_without_size = {key: value for key, value in actual.items() if key.lower() != "installed-size"}
    require(actual_without_size == expected, "DEB control fields differ from plugin/control")
    require(actual.get("Package") == PACKAGE and actual.get("Version") == VERSION
            and actual.get("Architecture") == ARCHITECTURE,
            "DEB package identity/version/architecture mismatch")
    require(actual.get("Depends", "").split(", ") == ["mobilesubstrate", "preferenceloader"],
            "DEB dependencies mismatch")
    for key, value in actual.items():
        require(key.lower() in {field.lower() for field in expected} | {"installed-size"},
                "unexpected control field: " + key)
    if "Installed-Size" in actual:
        require(re.fullmatch(r"[0-9]+", actual["Installed-Size"]) is not None,
                "invalid Installed-Size field")
    md5sums = {}
    if "md5sums" in files:
        try:
            text = files["md5sums"]["bytes"].decode("ascii", "strict")
        except UnicodeDecodeError as exc:
            raise ValueError("md5sums is not ASCII") from exc
        require(text.endswith("\n") and "\r" not in text, "malformed md5sums file")
        for line in text.splitlines():
            match = re.fullmatch(r"([0-9a-f]{32})  ([^\x00\r\n]+)", line)
            if match is None:
                match = re.fullmatch(r"([0-9a-f]{32}) \*([^\x00\r\n]+)", line)
            require(match is not None, "malformed md5sums line")
            digest, path = match.groups()
            require(path not in md5sums and not path.startswith("/")
                    and all(part not in ("", ".", "..") for part in path.split("/")),
                    "unsafe/duplicate md5sums path")
            md5sums[path] = digest
    return actual, files, md5sums


def _verify_md5sums(md5sums, payload):
    if not md5sums:
        return
    files = {name: item for name, item in payload.items() if item["kind"] == "file"}
    require(set(md5sums) == set(files), "md5sums file set mismatch")
    for name, item in files.items():
        require(hashlib.md5(item["bytes"]).hexdigest() == md5sums[name],
                "md5sums digest mismatch: " + name)


def _verify_payload(payload, source_root):
    files = {name: item for name, item in payload.items() if item["kind"] == "file"}
    file_names = set(files)
    expected_names = set(EXPECTED_FILES)
    if file_names != expected_names:
        missing = sorted(expected_names - file_names)
        unexpected = sorted(file_names - expected_names)
        raise ValueError("payload file set mismatch: missing=%r unexpected=%r" % (missing, unexpected))
    for name, mode in EXPECTED_FILES.items():
        require(files[name]["mode"] == mode, "payload mode mismatch for " + name)
    expected_dirs = set()
    for name in EXPECTED_FILES:
        parts = name.split("/")[:-1]
        for index in range(1, len(parts) + 1):
            expected_dirs.add("/".join(parts[:index]))
    dirs = {name: item for name, item in payload.items() if item["kind"] == "directory"}
    unexpected_dirs = sorted(set(dirs) - expected_dirs)
    require(not unexpected_dirs, "payload directory set mismatch: " + ", ".join(unexpected_dirs))
    for name, item in dirs.items():
        require(item["mode"] == DIR_MODE, "payload directory mode mismatch for " + name)

    sources = {
        FILTER_PATH: "plugin/LocalSystemKeyboardUnifier.plist",
        ROOT_PATH: "plugin/LocalSystemKeyboardUnifierPrefs/Resources/LocalSystemKeyboardUnifierRoot.plist",
        LOADER_PATH: "plugin/layout/Library/PreferenceLoader/Preferences/LocalSystemKeyboardUnifierPrefs.plist",
        ICON_PATHS[0]: "plugin/LocalSystemKeyboardUnifierPrefs/Resources/icon.png",
        ICON_PATHS[1]: "plugin/LocalSystemKeyboardUnifierPrefs/Resources/icon@2x.png",
        ICON_PATHS[2]: "plugin/LocalSystemKeyboardUnifierPrefs/Resources/icon@3x.png",
    }
    source_info = _read_source(source_root, "plugin/LocalSystemKeyboardUnifierPrefs/Resources/Info.plist")
    info = _same_source_plist(files[INFO_PATH]["bytes"], source_info, "preference Info",
                              require_source_bytes=False)
    require(info.get("CFBundleShortVersionString") == VERSION and info.get("CFBundleVersion") == VERSION
            and info.get("CFBundleExecutable") == "LocalSystemKeyboardUnifierPrefs",
            "preference Info version/executable mismatch")
    require(info.get("NSPrincipalClass") == "LocalSystemKeyboardUnifierRootListController",
            "preference principal class mismatch")
    parsed_plists = {}
    for name, relative in sources.items():
        source_data = _read_source(source_root, relative)
        if name == FILTER_PATH:
            value = _same_source_plist(files[name]["bytes"], source_data, "injection filter",
                                       require_source_bytes=False)
            require(value == {"Filter": {"Bundles": ["com.apple.mobilenotes"]}},
                    "injection filter must target only com.apple.mobilenotes")
            parsed_plists[name] = value
        elif name == ROOT_PATH:
            value = _same_source_plist(files[name]["bytes"], source_data,
                                       "preference specifiers", require_source_bytes=False)
            _validate_preference_defaults(value)
            parsed_plists[name] = value
        elif name == LOADER_PATH:
            value = _same_source_plist(files[name]["bytes"], source_data, "PreferenceLoader",
                                       require_source_bytes=False)
            require(value.get("entry", {}).get("icon") == "icon.png",
                    "PreferenceLoader icon entry mismatch")
            parsed_plists[name] = value
        else:
            icon_index = ICON_PATHS.index(name)
            icon_info = _validate_png(files[name]["bytes"], (29, 58, 87)[icon_index], name)
            require(files[name]["bytes"] == source_data, "icon bytes differ from exact source payload: " + name)
            parsed_plists[name] = icon_info

    binary_reports = []
    for name in BINARY_PATHS:
        report = macho_verify.verify_macho(files[name]["bytes"], name)
        require(report.get("architecture") == "arm64e", "binary is not arm64e: " + name)
        require(report.get("signature", {}).get("code_pages", 1) is not None,
                "missing Mach-O page verification report: " + name)
        binary_reports.append(report)
    payload_reports = []
    for name in sorted(payload):
        item = payload[name]
        data = item["bytes"]
        payload_reports.append({
            "path": name,
            "kind": item["kind"],
            "mode_octal": "%04o" % item["mode"],
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })
    icons = [{"file": name, **parsed_plists[name]} for name in ICON_PATHS]
    return binary_reports, payload_reports, icons


def verify_deb(deb_path, source_root=None, out_dir=None):
    """Verify one DEB against its local source tree and optionally write receipt."""
    deb_path = Path(deb_path)
    if source_root is None:
        source_root = Path(__file__).resolve().parent.parent
    source_root = Path(source_root)
    require(source_root.is_dir(), "source root is not a directory")
    raw = _bounded_read(deb_path, MAX_DEB, "DEB")
    ar = _ar_members(raw)
    allowed = {"debian-binary", "control.tar.gz", "control.tar.xz", "data.tar.gz", "data.tar.xz"}
    unexpected = sorted(set(ar) - allowed)
    require(not unexpected, "unexpected ar members: " + ", ".join(unexpected))
    require("debian-binary" in ar, "missing debian-binary ar member")
    control_names = [name for name in ("control.tar.gz", "control.tar.xz") if name in ar]
    data_names = [name for name in ("data.tar.gz", "data.tar.xz") if name in ar]
    require(len(control_names) == 1 and len(data_names) == 1 and len(ar) == 3,
            "DEB must contain exactly debian-binary, control archive and data archive")
    debian_binary = ar["debian-binary"]["bytes"]
    require(debian_binary == b"2.0\n", "unsupported debian-binary version")
    control_raw = _decompress(ar[control_names[0]]["bytes"], MAX_CONTROL_TAR, control_names[0])
    data_raw = _decompress(ar[data_names[0]]["bytes"], MAX_DATA_TAR, data_names[0])
    fields, control_files, md5sums = _verify_control_archive(control_raw, source_root)
    payload = _tar_members(data_raw, "data")
    binaries, payload_reports, icons = _verify_payload(payload, source_root)
    _verify_md5sums(md5sums, payload)
    receipt = {
        "verification": "PASS",
        "package": {
            "file": deb_path.name,
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
            "fields": fields,
            "debian_binary": debian_binary.decode("ascii"),
        },
        "ar_members": [
            {"file": name, "bytes": item["size"], "sha256": hashlib.sha256(item["bytes"]).hexdigest(),
             "mode_octal": "%04o" % item["mode"]}
            for name, item in ar.items()
        ],
        "binaries": binaries,
        "payload_members": payload_reports,
        "icons": icons,
        "md5sums": md5sums,
    }
    if out_dir is not None:
        out_path = Path(out_dir)
        out_path.mkdir(parents=True, exist_ok=True)
        destination = out_path / "VERIFICATION.json"
        encoded = json.dumps(receipt, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
        destination.write_text(encoded, encoding="utf-8")
    return receipt


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", help="DEB to inspect; package code is never executed")
    parser.add_argument("out_dir", help="directory for VERIFICATION.json")
    args = parser.parse_args(argv)
    try:
        result = verify_deb(args.deb, out_dir=args.out_dir)
    except (OSError, ValueError, struct.error) as exc:
        parser.exit(1, "FAIL DEB verification: " + str(exc) + "\n")
    print("PASS", result["package"]["file"], result["package"]["sha256"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
