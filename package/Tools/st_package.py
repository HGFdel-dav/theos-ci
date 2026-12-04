#!/usr/bin/env python3
"""Host-only SwapTune packaging checks. Never install, launch or compile iOS code."""
import argparse
import hashlib
import io
import json
import math
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import zlib

PROJECT = Path(__file__).resolve().parents[1]
LABEL = "dev.pear.swaptune.apply"
BUNDLE = "Library/PreferenceBundles/SwapTunePrefs.bundle/"
DAEMON = "Library/LaunchDaemons/" + LABEL + ".plist"
ENTRY = "Library/PreferenceLoader/Preferences/SwapTunePrefs.plist"
ICONS = {"icon.png": 29, "icon@2x.png": 58, "icon@3x.png": 87}
PAYLOAD = {"usr/bin/swaptune", DAEMON, ENTRY} | {
    BUNDLE + x for x in ("Info.plist", "Root.plist", "SwapTunePrefs", *ICONS)}
THEOS_COMMIT = "958fea4f779943505b15b93c88bb4db8d97b346d"
VERSION = "0.6.13"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def plist(data):
    import plistlib
    return plistlib.loads(data)


def png(data):
    """Decode the original 8-bit indexed PNG or the candidate RGBA, with CRCs."""
    require(data[:8] == b"\x89PNG\r\n\x1a\n", "not PNG")
    chunks, at = {}, 8
    order = []
    while at < len(data):
        require(at + 12 <= len(data), "truncated PNG chunk")
        n = struct.unpack_from(">I", data, at)[0]
        tag = data[at + 4:at + 8]
        end = at + 12 + n
        require(end <= len(data), "PNG chunk outside file")
        body = data[at + 8:end - 4]
        crc = struct.unpack_from(">I", data, end - 4)[0]
        require(zlib.crc32(tag + body) & 0xffffffff == crc, "PNG CRC mismatch")
        chunks.setdefault(tag, []).append(body)
        order.append(tag)
        at = end
        if tag == b"IEND":
            break
    require(at == len(data) and order[0] == b"IHDR" and order[-1] == b"IEND",
            "invalid PNG framing")
    require(len(chunks[b"IHDR"]) == 1 and len(chunks[b"IHDR"][0]) == 13,
            "invalid PNG IHDR")
    w, h, depth, color, compression, filtering, interlace = struct.unpack(
        ">IIBBBBB", chunks[b"IHDR"][0])
    require(0 < w <= 4096 and 0 < h <= 4096 and depth == 8 and color in (3, 6)
            and (compression, filtering, interlace) == (0, 0, 0), "unsupported PNG")
    bpp = 1 if color == 3 else 4
    stride = w * bpp
    raw = zlib.decompress(b"".join(chunks.get(b"IDAT", [])))
    require(len(raw) == h * (stride + 1), "PNG decoded size mismatch")
    prev, pixels = bytearray(stride), bytearray()
    palette = b"".join(chunks.get(b"PLTE", []))
    alpha = b"".join(chunks.get(b"tRNS", []))
    if color == 3:
        require(0 < len(palette) <= 768 and len(palette) % 3 == 0, "bad PNG palette")
    for y in range(h):
        start = y * (stride + 1)
        kind, row = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        require(kind <= 4, "invalid PNG row filter")
        for x in range(stride):
            a = row[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            p = a + b - c
            pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
            paeth = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
            row[x] = (row[x] + (0, a, b, (a + b) // 2, paeth)[kind]) & 255
        if color == 6:
            pixels.extend(row)
        else:
            for index in row:
                require(index * 3 + 3 <= len(palette), "PNG palette index out of range")
                pixels.extend(palette[index * 3:index * 3 + 3])
                pixels.append(alpha[index] if index < len(alpha) else 255)
        prev = row
    return w, h, color, bytes(pixels)


def rgba_png(w, h, pixels):
    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(
            ">I", zlib.crc32(tag + body) & 0xffffffff)
    require(len(pixels) == w * h * 4, "RGBA pixel size mismatch")
    raw = b"".join(b"\0" + pixels[y * w * 4:(y + 1) * w * 4] for y in range(h))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(
        ">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def control(data):
    values = {}
    for line in data.decode().splitlines():
        if not line:
            continue
        require(":" in line and not line[0].isspace(), "unsupported control field")
        key, value = line.split(":", 1)
        require(key not in values, "duplicate control field " + key)
        values[key] = value.strip()
    require(values.get("Package") == "dev.pear.swaptune", "wrong package identity")
    require(values.get("Version") == VERSION, "wrong provisional version")
    require(values.get("Architecture") == "iphoneos-arm64e", "wrong package architecture")
    dep = {s.strip() for s in values.get("Depends", "").split(",")}
    require({"preferenceloader", "firmware (>= 15.5)", "firmware (<< 15.6)",
             "dopamine-basebin-link | libjailbreak"} <= dep, "missing runtime dependency")
    return values


def render(data, scheme="roothide", prefix=""):
    require(scheme == "roothide" and prefix == "", "unsupported scheme/prefix pair")
    text = data.decode()
    for key, value in {"@SCHEME@": scheme, "@PREFIX@": prefix, "@LABEL@": LABEL}.items():
        text = text.replace(key, value)
    require(not re.search(r"@[A-Z_]+@", text), "unresolved packaging token")
    require("/var/jb" not in text and ".jbroot-" not in text and "/rootfs/" not in text,
            "foreign or fixed RootHide path in package template")
    return text.encode()


def maintainer(data, phase):
    patterns = {"postinst": "configure|abort-upgrade|abort-remove|abort-deconfigure",
                "prerm": "remove|upgrade|deconfigure|failed-upgrade"}
    require(phase in patterns, "unexpected maintainer")
    lines = [l.strip() for l in data.decode().splitlines() if l.strip()
             and (not l.strip().startswith("#") or l.strip() == "#!/bin/sh")]
    expected = ["#!/bin/sh", 'case "${1:-}" in', patterns[phase] + ") ;;",
                "*) exit 0 ;;", "esac",
                'launchctl bootout "system/' + LABEL + '" 2>/dev/null || true',
                'launchctl bootout "user/501/' + LABEL + '" 2>/dev/null || true', "exit 0"]
    require(lines == expected, "maintainer outside stop-only allowlist: " + phase)


def daemon(data):
    d = plist(data)
    require(set(d) == {"Label", "ProgramArguments", "Disabled", "RunAtLoad", "KeepAlive",
                       "ThrottleInterval", "STRequiresRuntimeRootResolution"},
            "unexpected launchd trigger/log/path key")
    require(d["Label"] == LABEL and d["ProgramArguments"] == ["/usr/bin/swaptune", "watch"],
            "wrong dormant daemon target")
    require(d["Disabled"] is True and d["RunAtLoad"] is False and d["KeepAlive"] is False,
            "daemon may auto-start")
    require(d["ThrottleInterval"] == 60 and d["STRequiresRuntimeRootResolution"] is True,
            "missing dormant-path contract")
    return d


def entry(data):
    d = plist(data)["entry"]
    require(d.get("bundle") == "SwapTunePrefs" and d.get("detail") == "STPrefsRootListController"
            and d.get("isController") is True and d.get("icon") == "icon.png"
            and d.get("cell") == "PSLinkCell", "PreferenceLoader entry mismatch")


def info(data):
    d = plist(data)
    expected = {"CFBundleIdentifier": "dev.pear.swaptune.prefs", "CFBundleExecutable": "SwapTunePrefs",
                "CFBundleName": "SwapTunePrefs", "CFBundlePackageType": "BNDL",
                "NSPrincipalClass": "STPrefsRootListController", "CFBundleVersion": VERSION,
                "CFBundleShortVersionString": VERSION, "MinimumOSVersion": "15.5"}
    require(all(d.get(k) == v for k, v in expected.items()), "prefs Info.plist mismatch")
    return d


def signature(data, offset, size):
    """Verify every embedded CodeDirectory's code pages, not Apple trust."""
    require(0 <= offset and offset + size <= len(data) and size >= 12, "signature range")
    blob = data[offset:offset + size]
    magic, length, count = struct.unpack_from(">III", blob)
    require(magic == 0xfade0cc0 and 12 + count * 8 <= length <= size, "signature SuperBlob")
    directories, entitlements = [], None
    for i in range(count):
        slot, at = struct.unpack_from(">II", blob, 12 + i * 8)
        require(12 + count * 8 <= at and at + 8 <= length, "signature child range")
        cmagic, clen = struct.unpack_from(">II", blob, at)
        require(clen >= 8 and at + clen <= length, "signature child length")
        child = blob[at:at + clen]
        if cmagic == 0xfade0c02:
            require(clen >= 44, "short CodeDirectory")
            fields = struct.unpack_from(">9I4B", child)
            _, _, version, flags, hoff, ident, special, slots, limit, hsize, htype, _, bits = fields
            if version >= 0x20300 and clen >= 64:
                wide = struct.unpack_from(">Q", child, 56)[0]
                limit = wide or limit
            algos = {1: ("sha1", 20), 2: ("sha256", 32), 3: ("sha256", 20), 4: ("sha384", 48)}
            require(htype in algos and hsize == algos[htype][1], "unsupported signature hash")
            require(bits <= 16 and 32 <= limit == offset, "CodeDirectory must cover the complete pre-signature region")
            page = (1 << bits) if bits else limit
            require(slots == math.ceil(limit / page) and slots > 0, "CodeDirectory slot count")
            require(hoff >= 44 + special * hsize and hoff + slots * hsize <= clen,
                    "CodeDirectory hash table bounds")
            require(44 <= ident < clen and b"\0" in child[ident:], "CodeDirectory identifier")
            for index in range(slots):
                actual = hashlib.new(algos[htype][0], data[index * page:min((index + 1) * page, limit)]).digest()[:hsize]
                stored = child[hoff + index * hsize:hoff + (index + 1) * hsize]
                require(actual == stored, "code-page hash mismatch at page " + str(index))
            directories.append({"slot": slot, "hash_type": htype, "code_pages": slots,
                                "code_limit": limit, "flags": flags})
        elif slot == 5:
            require(cmagic == 0xfade7171, "wrong XML entitlements blob")
            entitlements = plist(child[8:])
    require(directories, "no embedded CodeDirectory")
    return {"code_directories": directories, "xml_entitlements": entitlements,
            "scope": "code pages only; no Apple trust or resource/special-slot certification"}


def images(data):
    if data[:4] in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
        count = struct.unpack_from(">I", data, 4)[0]
        wide = data[:4] == b"\xca\xfe\xba\xbf"
        step = 32 if wide else 20
        require(0 < count <= 8 and 8 + step * count <= len(data), "invalid fat Mach-O")
        result = []
        for i in range(count):
            fields = struct.unpack_from(">IIQQII" if wide else ">5I", data, 8 + step * i)
            cpu, sub, offset, size = fields[:4]
            require(offset >= 8 + step * count and size >= 32 and offset + size <= len(data), "fat slice range")
            slice_images = images(data[offset:offset + size])
            require(len(slice_images) == 1 and slice_images[0]["cpu"] == cpu
                    and slice_images[0]["subtype"] == sub, "fat slice architecture mismatch")
            result.extend(slice_images)
        return result
    require(len(data) >= 32 and data[:4] == b"\xcf\xfa\xed\xfe", "not 64-bit little-endian Mach-O")
    _, cpu, subtype, filetype, count, command_size, flags, _ = struct.unpack_from("<8I", data)
    require(count <= 10000 and 32 + command_size <= len(data), "Mach-O load-command bounds")
    arch = "arm64e" if cpu == 0x100000c and subtype & 0xffffff == 2 else (
        "arm64" if cpu == 0x100000c and subtype & 0xffffff == 0 else "unsupported")
    d = {"cpu": cpu, "subtype": subtype, "arch": arch, "filetype": filetype,
         "flags": flags, "minimum_os": None, "sdk": None, "platform": None,
         "load_targets": [], "install_name": None, "imports": [], "public_own_symbols": []}
    sig, symtab, at = None, None, 32
    version_string = lambda v: f"{v >> 16}.{(v >> 8) & 255}.{v & 255}"
    for _ in range(count):
        require(at + 8 <= 32 + command_size, "truncated load command")
        cmd, size = struct.unpack_from("<II", data, at)
        require(size >= 8 and size % 4 == 0 and at + size <= 32 + command_size, "bad load command size")
        if cmd == 0x32:
            require(size >= 24, "short LC_BUILD_VERSION")
            platform, minimum, sdk, _ = struct.unpack_from("<4I", data, at + 8)
            d.update(platform=platform, minimum_os=version_string(minimum), sdk=version_string(sdk))
        elif cmd == 0x25:
            require(size >= 16, "short LC_VERSION_MIN_IPHONEOS")
            minimum, sdk = struct.unpack_from("<II", data, at + 8)
            d.update(platform=2, minimum_os=version_string(minimum), sdk=version_string(sdk))
        elif cmd in (0xc, 0xd, 0x80000018, 0x8000001f, 0x80000023):
            require(size >= 24, "short dylib command")
            name_at = struct.unpack_from("<I", data, at + 8)[0]
            require(24 <= name_at < size and b"\0" in data[at + name_at:at + size], "bad dylib name")
            name = data[at + name_at:at + size].split(b"\0", 1)[0].decode()
            if cmd == 0xd:
                d["install_name"] = name
            else:
                d["load_targets"].append(name)
        elif cmd == 0x1d:
            require(size == 16 and sig is None, "bad/duplicate LC_CODE_SIGNATURE")
            sig = struct.unpack_from("<II", data, at + 8)
        elif cmd == 2:
            require(size == 24 and symtab is None, "bad/duplicate LC_SYMTAB")
            symtab = struct.unpack_from("<4I", data, at + 8)
        at += size
    require(at == 32 + command_size and sig is not None and sig[0] >= at, "missing/overlapping signature")
    d["signature"] = signature(data, *sig)
    if symtab:
        symoff, nsyms, stroff, strsize = symtab
        require(symoff + nsyms * 16 <= len(data) and stroff + strsize <= len(data), "symbol table bounds")
        strings = data[stroff:stroff + strsize]
        for i in range(nsyms):
            index, kind, section, _, _ = struct.unpack_from("<IBBHQ", data, symoff + i * 16)
            require(index < strsize and b"\0" in strings[index:], "bad symbol string")
            name = strings[index:].split(b"\0", 1)[0].decode(errors="replace")
            if not kind & 0xe0 and kind & 1:
                if kind & 0x0e == 0:
                    d["imports"].append(name)
                elif not kind & 0x10 and (name.startswith("_ST") or "$_ST" in name):
                    d["public_own_symbols"].append(name)
    return [d]


def validate_image(data, product, project=PROJECT):
    parsed = images(data)
    require(len(parsed) == 1 and parsed[0]["arch"] == "arm64e", "candidate must be thin arm64e")
    d = parsed[0]
    require(d["filetype"] == (2 if product == "tool" else 6), "wrong Mach-O product type")
    require(d["platform"] == 2 and d["minimum_os"] == "15.5.0" and d["sdk"] == "15.5.0",
            "wrong compiled platform/minimum OS/SDK")
    for name in d["load_targets"]:
        allowed = name.startswith("/System/Library/") or name in {
            "/usr/lib/libSystem.B.dylib", "/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib",
            "@loader_path/.jbroot/usr/lib/libroothide.dylib"}
        require(allowed and "libjailbreak" not in name and "/var/jb" not in name,
                "unapproved dynamic load target: " + name)
    require(not d["public_own_symbols"], "own symbols are not hidden")
    require(not any(n == "_NSLog" or n.startswith(("_kread", "_kwrite", "_jbclient_initialize_primitives", "_gSystemInfo"))
                    for n in d["imports"]), "NSLog/direct libjailbreak import survives")
    if product == "tool":
        expected = plist((project / "Packaging/Tool.entitlements").read_bytes())
        require(d["signature"]["xml_entitlements"] == expected, "tool entitlements differ from source")
    else:
        require(d["install_name"] == "/" + BUNDLE + "SwapTunePrefs", "wrong prefs install name")
    return d


def source(project=PROJECT, baseline=None):
    control((project / "control").read_bytes())
    info((project / "Resources/Info.plist").read_bytes())
    plist((project / "Resources/Root.plist").read_bytes())  # specifiers belong to the parent
    entry((project / "Packaging/prefs-entry.plist").read_bytes())
    for phase in ("postinst", "prerm"):
        maintainer(render((project / ("Packaging/" + phase + ".in")).read_bytes()), phase)
        require(not (project / ("Packaging/" + phase)).exists(), "obsolete executable maintainer in source")
    daemon(render((project / ("Packaging/" + LABEL + ".plist.in")).read_bytes()))
    require(not (project / ("Packaging/" + LABEL + ".plist")).exists(), "obsolete active daemon in source")
    artwork = {}
    for name, size in ICONS.items():
        data = (project / "Resources" / name).read_bytes()
        w, h, color, pixels = png(data)
        require((w, h, color) == (size, size, 6), "icon must be sized RGBA: " + name)
        if baseline:
            old = png((baseline / "Resources" / name).read_bytes())
            require((w, h, pixels) == (old[0], old[1], old[3]), "original artwork changed")
        artwork[name] = {"size": size, "mode": "RGBA", "sha256": hashlib.sha256(data).hexdigest()}
    make = (project / "Makefile").read_text().replace("\\\n", " ")
    make_lines = "\n".join(l for l in make.splitlines() if not l.lstrip().startswith("#"))
    expected = {"ARCHS": "arm64e", "TARGET": "iphone:clang:15.5:15.5", "SDKVERSION": "15.5",
                "FINALPACKAGE": "1", "DEBUG": "0", "TOOL_NAME": "swaptune", "BUNDLE_NAME": "SwapTunePrefs",
                "swaptune_FILES": "$(wildcard Sources/*.m)", "SwapTunePrefs_FILES": "$(wildcard Sources/Prefs/*.m)",
                "swaptune_INSTALL_PATH": "/usr/bin", "SwapTunePrefs_INSTALL_PATH": "/Library/PreferenceBundles",
                "SwapTunePrefs_RESOURCE_DIRS": "Resources", "SwapTunePrefs_PRIVATE_FRAMEWORKS": "Preferences"}
    for key, value in expected.items():
        matches = re.findall(r"^(?:override\s+)?" + re.escape(key) + r"\s*(?::=|\?=|=)\s*(.*?)\s*$", make_lines, re.M)
        require(matches == [value], "wrong/duplicate Makefile declaration: " + key)
    for token in ("-fobjc-arc", "-fvisibility=hidden", "-dead_strip", "-DST_STRIP_NSLOG=1",
                  "STBuildGuard.h", "STPrefsSDK.h", "-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1",
                  "after-stage::", "st_package.py stage", "before-package::", "st_package.py verify-stage",
                  "after-package::", "st_package.py verify-deb", "ifneq ($(GITHUB_ACTIONS),true)"):
        require(token in make_lines, "missing build/package guard: " + token)
    require(re.findall(r"-DAPELIN_VERSION='\"([^\"\n]+)\"'", make_lines) == [VERSION],
            "compiled tool version differs from package version")
    require("-ljailbreak" not in make_lines and "-lkrw" not in make_lines, "libjailbreak must remain dynamic")
    header = (project / "Tools/STPrefsSDK.h").read_text()
    require("<Preferences/PSSpecifier.h>" in header and "<Preferences/PSListController.h>" in header,
            "missing real preference declarations")
    guard = (project / "Tools/STBuildGuard.h").read_text()
    require("#define NSLog(...)" in guard and "150500" in guard and "__has_feature(objc_arc)" in guard,
            "missing compile-time guard")
    archive = json.loads((project / "apelin-project.json").read_bytes())
    require(archive.get("active") is False and archive.get("buildSystem") == "Theos"
            and archive.get("proposedVersion") == VERSION
            and "products" not in archive and "environment" not in archive, "Apelin SDK18.5 still active or stale candidate version")
    return {"layer": "source-only", "status": "PASS", "sdk": "15.5", "arch": "arm64e",
            "scheme": "roothide", "artwork": artwork,
            "not_proven": ["ObjC compilation", "actual candidate DEB", "runtime read-only watch", "device loading"]}


def staged_path(stage, destination):
    root, path = stage.resolve(), stage
    for part in PurePosixPath(destination).parts:
        require(part not in ("..", "/"), "unsafe staging path")
        path = path / part
        require(not path.is_symlink(), "symlink in generated staging path")
        resolved = path.resolve()
        require(resolved == root or root in resolved.parents, "staging path escapes root")
    return path


def write_stage(stage, project=PROJECT, scheme="roothide", prefix=""):
    require(stage.is_dir() and not stage.is_symlink() and stage.resolve() != project.resolve(), "invalid staging root")
    additions = {DAEMON: (LABEL + ".plist.in", 0o644),
                 "DEBIAN/postinst": ("postinst.in", 0o755), "DEBIAN/prerm": ("prerm.in", 0o755)}
    for destination, (template, mode) in additions.items():
        data = render((project / "Packaging" / template).read_bytes(), scheme, prefix)
        daemon(data) if destination == DAEMON else maintainer(data, Path(destination).name)
        path = staged_path(stage, destination)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(mode)
    path = staged_path(stage, ENTRY)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((project / "Packaging/prefs-entry.plist").read_bytes())
    path.chmod(0o644)
    return {"layer": "stage-generation", "scheme": scheme, "prefix": prefix, "activation": "none"}


def verify_files(files, project=PROJECT, with_control=True):
    expected = PAYLOAD | {"DEBIAN/postinst", "DEBIAN/prerm"}
    if with_control:
        expected.add("DEBIAN/control")
    require(set(files) == expected, "unexpected/missing payload: " + str(sorted(set(files) ^ expected)))
    for name, (data, mode) in files.items():
        executable = name in {"usr/bin/swaptune", BUNDLE + "SwapTunePrefs", "DEBIAN/postinst", "DEBIAN/prerm"}
        require(mode == (0o755 if executable else 0o644), "wrong mode for " + name)
    for phase in ("postinst", "prerm"):
        actual = files["DEBIAN/" + phase][0]
        maintainer(actual, phase)
        require(actual == render((project / ("Packaging/" + phase + ".in")).read_bytes()), "stale generated maintainer")
    daemon(files[DAEMON][0])
    require(plist(files[DAEMON][0]) == plist(render((project / ("Packaging/" + LABEL + ".plist.in")).read_bytes())),
            "stale daemon manifest")
    entry(files[ENTRY][0])
    info(files[BUNDLE + "Info.plist"][0])
    for name in ("Info.plist", "Root.plist"):
        require(plist(files[BUNDLE + name][0]) == plist((project / "Resources" / name).read_bytes()), "stale prefs resource: " + name)
    require(plist(files[ENTRY][0]) == plist((project / "Packaging/prefs-entry.plist").read_bytes()), "stale prefs entry")
    for name, size in ICONS.items():
        data = files[BUNDLE + name][0]
        w, h, color, _ = png(data)
        require((w, h, color) == (size, size, 6) and data == (project / "Resources" / name).read_bytes(), "stale/invalid RGBA icon")
    if with_control:
        control(files["DEBIAN/control"][0])
    return {"layer": "actual-images-and-layout", "status": "PASS", "activation": "none",
            "tool": validate_image(files["usr/bin/swaptune"][0], "tool", project),
            "prefs": validate_image(files[BUNDLE + "SwapTunePrefs"][0], "prefs", project)}


def stage_files(stage):
    require(stage.is_dir() and not stage.is_symlink(), "invalid stage")
    files = {}
    for path in stage.rglob("*"):
        require(not path.is_symlink(), "stage symlink not allowed")
        if path.is_file():
            files[path.relative_to(stage).as_posix()] = (path.read_bytes(), path.stat().st_mode & 0o7777)
    return files


def deb_files(deb):
    require(shutil.which("dpkg-deb") is not None, "dpkg-deb unavailable; no package installation attempted")
    files = {}
    for flag, prefix in (("--fsys-tarfile", ""), ("--ctrl-tarfile", "DEBIAN/")):
        raw = subprocess.run(["dpkg-deb", flag, str(deb)], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as archive:
            for member in archive.getmembers():
                name = member.name
                while name.startswith("./"):
                    name = name[2:]
                require(not name.startswith("/") and ".." not in PurePosixPath(name).parts, "unsafe tar path")
                require(member.uid == 0 and member.gid == 0, "non-root DEB owner")
                if member.isdir():
                    require(member.mode == 0o755, "unexpected directory mode")
                    continue
                require(member.isfile(), "DEB symlink/special file not allowed")
                name = prefix + name
                require(name not in files, "duplicate DEB path")
                files[name] = (archive.extractfile(member).read(), member.mode)
    return files


def environment(theos):
    require(sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true",
            "environment preflight/build is restricted to a GitHub macOS runner")
    revision = subprocess.run(["git", "-C", str(theos), "rev-parse", "HEAD"], check=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode().strip()
    require(revision == THEOS_COMMIT, "unreviewed Theos revision")
    sdk = theos / "sdks/iPhoneOS15.5.sdk"
    settings = json.loads((sdk / "SDKSettings.json").read_bytes())
    require(settings.get("Version") == "15.5" and "arm64e" in settings["SupportedTargets"]["iphoneos"]["Archs"],
            "SDK is not iOS 15.5 with arm64e")
    pins = {"vendor/include": "e1132e2bbc3ca15c50e2311bcd349cb7353409e1",
            "vendor/lib": "85e9b5b8aff11bbefc59525c64c8f55149926e56"}
    for path, pin in pins.items():
        actual = subprocess.run(["git", "-C", str(theos / path), "rev-parse", "HEAD"], check=True,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode().strip()
        require(actual == pin, "unreviewed Theos submodule: " + path)
    for name in ("PSListController.h", "PSSpecifier.h", "PSTableCell.h"):
        require((theos / "vendor/include/Preferences" / name).is_file(), "missing Preferences header " + name)
    for path in (theos / "vendor/lib/iphone/roothide/libroothide.tbd",
                 sdk / "System/Library/PrivateFrameworks/Preferences.framework/Preferences.tbd"):
        text = path.read_text()
        require("arm64e" in text, "missing arm64e link stub " + str(path))
    require((theos / "vendor/mod/roothide/package/deb.mk").is_file(), "RootHide scheme module missing")
    for tool in ("make", "xcrun", "ldid", "dpkg-deb"):
        require(shutil.which(tool) is not None, "runner is not prepared: " + tool)
    return {"layer": "runner-preflight-only", "status": "PASS", "theos_commit": revision,
            "sdk": "15.5", "not_proven": ["compiler ABI", "link success", "device loading"]}


def normalize_icons(project):
    outputs, results = {}, {}
    for name, size in ICONS.items():
        old = (project / "Resources" / name).read_bytes()
        w, h, _, pixels = png(old)
        require((w, h) == (size, size), "invalid original icon size")
        new = rgba_png(w, h, pixels)
        require(png(new)[3] == pixels, "lossless conversion failed")
        outputs[name] = new
        results[name] = {"old_sha256": hashlib.sha256(old).hexdigest(),
                         "new_sha256": hashlib.sha256(new).hexdigest(),
                         "pixels_sha256": hashlib.sha256(pixels).hexdigest(), "size": size}
    for name, new in outputs.items():
        (project / "Resources" / name).write_bytes(new)
    return {"layer": "lossless-icon-normalization", "artwork_changed": False, "icons": results}


def original(deb):
    files = deb_files(deb)
    products = {}
    for name, (data, mode) in files.items():
        if name.endswith("/swaptune") or name.endswith("/SwapTunePrefs"):
            products[name] = [{k: d[k] for k in ("arch", "filetype", "minimum_os", "sdk", "load_targets", "signature")}
                              for d in images(data)]
    daemon_path = next(n for n in files if n.endswith(LABEL + ".plist"))
    return {"layer": "ORIGINAL-0.6.6-only", "deb": deb.name,
            "sha256": hashlib.sha256(deb.read_bytes()).hexdigest(),
            "control": files["DEBIAN/control"][0].decode(),
            "manifest": {n: {"size": len(data), "mode": oct(mode)} for n, (data, mode) in sorted(files.items())},
            "daemon": plist(files[daemon_path][0]), "products": products,
            "new_candidate_deb": "NOT BUILT"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("source", "stage", "verify-stage", "verify-deb", "environment", "normalize-icons", "original"))
    parser.add_argument("--project", type=Path, default=PROJECT)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--scheme", default="roothide")
    parser.add_argument("--prefix", default="")
    parser.add_argument("--stage", type=Path)
    parser.add_argument("--deb", type=Path)
    parser.add_argument("--theos", type=Path)
    parser.add_argument("--control", action="store_true")
    args = parser.parse_args()
    try:
        if args.action == "source":
            result = source(args.project, args.baseline)
        elif args.action == "normalize-icons":
            result = normalize_icons(args.project)
        elif args.action == "stage":
            require(args.stage is not None, "--stage is required")
            result = write_stage(args.stage, args.project, args.scheme, args.prefix)
        elif args.action == "verify-stage":
            require(args.stage is not None, "--stage is required")
            result = verify_files(stage_files(args.stage), args.project, args.control)
        elif args.action == "verify-deb":
            require(args.deb is not None, "--deb is required")
            result = verify_files(deb_files(args.deb), args.project, True)
            result.update(deb=args.deb.name, sha256=hashlib.sha256(args.deb.read_bytes()).hexdigest())
        elif args.action == "environment":
            require(args.theos is not None, "--theos is required")
            result = environment(args.theos)
        else:
            require(args.deb is not None, "--deb is required")
            result = original(args.deb)
        print(json.dumps(result, ensure_ascii=False, indent=2))
    except (ValueError, OSError, KeyError, struct.error, zlib.error, subprocess.CalledProcessError) as error:
        print("FAIL: " + str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
