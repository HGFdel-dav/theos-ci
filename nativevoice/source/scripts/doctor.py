#!/usr/bin/env python3
"""Read-only checks for generated projects; never builds or installs anything."""

import argparse
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import zlib
from pathlib import Path, PurePosixPath


TOKEN = re.compile(r"__[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)*__")
SYSTEM_METHODS = {
    "init", "dealloc", "specifiers", "readPreferenceValue", "setPreferenceValue",
    "initWithStyle", "refreshCellContentsWithSpecifier", "prepareForReuse",
    "layoutSubviews", "tableView", "viewDidAppear",
}
ICON_SIZES = {"icon.png": 29, "icon@2x.png": 58, "icon@3x.png": 87}


def validate_icon(path, expected_size):
    """Reject renamed JPEGs, corrupt PNGs and incorrect resolution, without Pillow."""
    raw = path if isinstance(path, bytes) else Path(path).read_bytes()
    if not raw.startswith(b"\x89PNG\r\n\x1a\n") or len(raw) > 2_000_000:
        raise ValueError("not a PNG or unexpectedly large")
    offset, chunks, idat, ended = 8, [], [], False
    while offset + 12 <= len(raw):
        size = struct.unpack_from(">I", raw, offset)[0]
        if size > len(raw) - offset - 12:
            raise ValueError("truncated PNG chunk")
        tag = raw[offset+4:offset+8]
        data = raw[offset+8:offset+8+size]
        crc = struct.unpack_from(">I", raw, offset+8+size)[0]
        if zlib.crc32(tag + data) != crc:
            raise ValueError("bad PNG checksum")
        chunks.append(tag)
        if len(chunks) == 1:
            if tag != b"IHDR" or size != 13:
                raise ValueError("missing PNG header")
            width, height, depth, color, compression, filtering, interlace = struct.unpack(">IIBBBBB", data)
            if (width, height) != (expected_size, expected_size):
                raise ValueError("wrong size (expected {}x{})".format(expected_size, expected_size))
            if (depth, color, compression, filtering, interlace) != (8, 6, 0, 0, 0):
                raise ValueError("expected 8-bit noninterlaced RGBA PNG")
        if tag == b"IDAT":
            idat.append(data)
        offset += 12 + size
        if tag == b"IEND":
            if size or offset != len(raw):
                raise ValueError("invalid PNG end")
            ended = True
            break
    if not ended or not idat:
        raise ValueError("incomplete PNG")
    expected = expected_size * (1 + expected_size * 4)
    try:
        inflater = zlib.decompressobj()
        pixels = inflater.decompress(b"".join(idat), expected + 1)
    except zlib.error as error:
        raise ValueError("invalid PNG image data") from error
    if len(pixels) != expected or not inflater.eof or inflater.unconsumed_tail or inflater.unused_data:
        raise ValueError("incomplete or oversized PNG image data")
    stride = 1 + expected_size * 4
    previous = bytearray(expected_size * 4)
    for row in range(expected_size):
        offset = row * stride
        filter_type = pixels[offset]
        if filter_type > 4:
            raise ValueError("invalid PNG scanline filter")
        current = bytearray(pixels[offset + 1:offset + stride])
        for index in range(len(current)):
            left = current[index - 4] if index >= 4 else 0
            above = previous[index]
            upper_left = previous[index - 4] if index >= 4 else 0
            if filter_type == 1:
                predictor = left
            elif filter_type == 2:
                predictor = above
            elif filter_type == 3:
                predictor = (left + above) // 2
            elif filter_type == 4:
                p = left + above - upper_left
                distances = (abs(p - left), abs(p - above), abs(p - upper_left))
                predictor = (left, above, upper_left)[distances.index(min(distances))]
            else:
                predictor = 0
            current[index] = (current[index] + predictor) & 255
        if row in (0, expected_size - 1) and (current[3] or current[-1]):
            raise ValueError("settings icon corners must be transparent")
        previous = current


def validate_deb_icons(deb, project, prefix, scheme):
    """Read a deb's tar stream without extracting package paths to disk."""
    deb = Path(deb)
    if not deb.is_file():
        raise ValueError("DEB file does not exist")
    bundle_name = prefix + "Prefs.bundle"
    entry_name = prefix + "Prefs.plist"
    command = shutil.which("dpkg-deb")
    if not command:
        raise ValueError("dpkg-deb is required for package validation")
    proc = subprocess.Popen([command, "--fsys-tarfile", str(deb)], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE)
    bundles, entries, bundle_files = {}, {}, {}
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as archive:
            for member in archive:
                if not member.isfile():
                    continue
                parts = tuple(p for p in PurePosixPath(member.name).parts if p not in ("", "."))
                if ".." in parts or PurePosixPath(member.name).is_absolute():
                    continue
                for i in range(len(parts)-2):
                    if parts[i:i+3] == ("Library", "PreferenceBundles", bundle_name):
                        root = parts[:i]
                        rel = parts[i+3:]
                        bundle_files.setdefault(root, set()).add("/".join(rel))
                        if len(rel) == 1 and rel[0] in {"Info.plist", prefix + "Root.plist", *ICON_SIZES}:
                            stream = archive.extractfile(member)
                            if stream is not None:
                                data = stream.read(2_000_001)
                                if len(data) > 2_000_000:
                                    raise ValueError("oversized PreferenceBundle resource")
                                bundles[(root, rel[0])] = data
                for i in range(len(parts)-3):
                    if parts[i:i+3] == ("Library", "PreferenceLoader", "Preferences") and parts[i+3] == entry_name:
                        stream = archive.extractfile(member)
                        if stream is not None:
                            entries[parts[:i]] = stream.read(1_000_001)
        stderr = proc.stderr.read().decode("utf-8", "replace")
        status = proc.wait()
        if status:
            raise ValueError("dpkg-deb could not read package: " + stderr[-500:])
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        if proc.stdout:
            proc.stdout.close()
        if proc.stderr:
            proc.stderr.close()
    roots = set(bundle_files)
    if len(roots) != 1:
        raise ValueError("expected exactly one PreferenceBundle at the package install root")
    root = next(iter(roots))
    expected_root = {"roothide": (), "rootless": ("var", "jb"), "rootful": ()}[scheme]
    if root != expected_root:
        raise ValueError("PreferenceBundle install root differs from {} scheme".format(scheme))
    if root not in entries:
        raise ValueError("PreferenceLoader entry missing or installed under another root")
    required = {"Info.plist", prefix + "Root.plist", *ICON_SIZES}
    missing = required - bundle_files[root]
    if missing:
        raise ValueError("DEB is missing PreferenceBundle files: " + ", ".join(sorted(missing)))
    try:
        entry = plistlib.loads(entries[root])["entry"]
        info = plistlib.loads(bundles[(root, "Info.plist")])
    except Exception as error:
        raise ValueError("invalid PreferenceLoader entry or bundle Info.plist") from error
    if entry.get("icon") != "icon.png" or entry.get("bundle") != prefix + "Prefs":
        raise ValueError("DEB entry must use icon.png and matching bundle name")
    if entry.get("detail") != info.get("NSPrincipalClass"):
        raise ValueError("DEB entry controller differs from bundle principal class")
    executable = info.get("CFBundleExecutable")
    if not executable or executable not in bundle_files[root]:
        raise ValueError("DEB PreferenceBundle executable is missing")
    for filename, size in ICON_SIZES.items():
        data = bundles.get((root, filename))
        if data is None:
            raise ValueError("DEB icon could not be read: " + filename)
        validate_icon(data, size)
        source = Path(project) / (prefix + "Prefs") / "Resources" / filename
        if source.read_bytes() != data:
            raise ValueError("DEB icon differs from project source: " + filename)
    install_root = "/" + "/".join(root) if root else ""
    return "DEB icons verified at {}/Library/PreferenceBundles/{}".format(
        install_root, bundle_name)


def check_project(project):
    project = Path(project)
    results = []

    def report(level, message):
        results.append((level, message))

    try:
        meta = json.loads((project / "tweak.json").read_text(encoding="utf-8"))
        prefix, symbol, domain = meta["class_prefix"], meta["symbol_prefix"], meta["package"]
        if meta["schema"] != 1:
            raise ValueError("unsupported tweak.json schema")
        if not re.fullmatch(r"[A-Z][A-Za-z0-9]+", prefix):
            raise ValueError("invalid class_prefix")
        if not re.fullmatch(r"[a-z][a-z0-9]*_[a-z][a-z0-9]*", symbol):
            raise ValueError("invalid symbol_prefix")
        if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", domain):
            raise ValueError("invalid package")
        if not all(isinstance(meta[key], bool) for key in ("preferences", "slider")):
            raise ValueError("preferences and slider must be booleans")
        if meta["slider"] and not meta["preferences"]:
            raise ValueError("slider requires preferences")
        if meta.get("sdk_version") != "15.5":
            raise ValueError("this device baseline requires iPhoneOS15.5.sdk")
    except (OSError, ValueError, KeyError, TypeError) as error:
        report("ERROR", "Cannot read project metadata: " + str(error))
        return results

    if any(char.isspace() for char in str(project.resolve())):
        report("ERROR", "Theos project path contains whitespace")
    required = [
        "control", "Makefile", "STATUS.md", "build.sh", "scripts/doctor.py", prefix + "Build.mk", prefix + ".plist",
        "Hooks/" + prefix + "Main.xm",
    ]
    if meta["preferences"]:
        required += [
            "Headers/" + prefix + "Private.h",
            "Sources/" + prefix + "Config.h", "Sources/" + prefix + "Config.m",
            "Sources/" + prefix + "Preferences.h", "Sources/" + prefix + "Paths.h",
        ]
    if meta.get("github_actions", False):
        required.append(".github/workflows/build.yml")
    if meta["preferences"]:
        required += [
            prefix + "Prefs/Makefile", prefix + "Prefs/" + prefix + "RootListController.h",
            prefix + "Prefs/" + prefix + "RootListController.m",
            prefix + "Prefs/Resources/Info.plist", prefix + "Prefs/Resources/" + prefix + "Root.plist",
            "layout/Library/PreferenceLoader/Preferences/" + prefix + "Prefs.plist",
            "scripts/icon_art.py",
        ]
        required += [prefix + "Prefs/Resources/" + name for name in ICON_SIZES]
    if meta["slider"]:
        required += [prefix + "Prefs/" + prefix + "SliderCell" + ext for ext in (".h", ".m")]
    for name in required:
        if not (project / name).is_file():
            report("ERROR", "Missing " + name)

    control = {}
    try:
        for line in (project / "control").read_text(encoding="utf-8").splitlines():
            if line and not line[0].isspace():
                key, value = line.split(":", 1)
                control[key] = value.strip()
        if control.get("Package") != domain:
            report("ERROR", "control Package differs from tweak.json")
        depends = control.get("Depends", "")
        if meta["preferences"] and "preferenceloader" not in depends:
            report("ERROR", "PreferenceBundle requires preferenceloader dependency")
    except (OSError, ValueError) as error:
        report("ERROR", "Invalid control: " + str(error))

    plists = {}
    ignored_dirs = {".theos", "packages", ".git", "theos-roothide", "theos", "__pycache__"}
    for directory, dirs, files in os.walk(project):
        dirs[:] = [name for name in dirs if name not in ignored_dirs]
        for filename in files:
            path = Path(directory) / filename
            if not path.is_file():
                continue
            relative = path.relative_to(project).as_posix()
            # Vendored C and upstream header templates are checked against their
            # own licenses/manifests, not NativeVoice's symbol-prefix rules.
            if relative.startswith("Transport/vendor/"):
                continue
            if path.suffix not in {".m", ".h", ".xm", ".plist", ".mk", ".sh", ".json", ".yml", ".yaml"} and path.name not in {"Makefile", "control"}:
                continue
            try:
                raw = path.read_bytes()
                if raw.startswith(b"\xef\xbb\xbf"):
                    report("ERROR", relative + ": UTF-8 BOM")
                text = raw.decode("utf-8")
            except (OSError, UnicodeError) as error:
                report("ERROR", relative + ": " + str(error))
                continue
            if TOKEN.search(text):
                report("ERROR", relative + ": unresolved template token")
            if path.suffix == ".sh" and b"\r\n" in raw:
                report("ERROR", relative + ": shell script requires LF line endings")
            if path.suffix == ".plist":
                try:
                    decoded = plistlib.loads(raw)
                    if not isinstance(decoded, dict):
                        raise ValueError("top-level plist must be a dictionary")
                    plists[relative] = decoded
                except Exception as error:
                    report("ERROR", relative + ": invalid plist: " + str(error))
            if path.suffix not in {".h", ".m", ".xm"}:
                continue
            # The Objective-C modules use the documented short prefix NV; the
            # package/filter/files retain the full LocalNativeVoice identity.
            if not path.stem.startswith(prefix) and not path.stem.startswith("NV"):
                report("ERROR", relative + ": custom source filename lacks plugin prefix")
            for declaration in re.finditer(
                    r"@(interface|implementation|protocol)\s+([A-Za-z_]\w*)(?:\s*\((\w*)\))?", text):
                kind, name, category = declaration.groups()
                if category is not None and category:
                    if not category.startswith(prefix):
                        report("ERROR", relative + ": unnamespaced category " + category)
                elif not (kind != "implementation" and relative.startswith("Headers/")):
                    if not name.startswith(prefix) and not name.startswith("NV"):
                        report("ERROR", relative + ": unnamespaced class/protocol " + name)
            function_pattern = (
                r"^[ \t]*(?:(?:static|inline|extern)\s+)*(?:const\s+)?"
                r"(?:void|BOOL|bool|id|int|char|long|short|double|float|size_t|"
                r"[A-Z]\w*(?:<[^>\n]+>)?)\s+\**\s*([A-Za-z_]\w*)\s*\("
            )
            if not relative.startswith("Headers/"):
                for function in re.findall(function_pattern, text, re.M):
                    if not (function.startswith(symbol + "_") or function.startswith("nv_") or function.startswith("NV")):
                        report("ERROR", relative + ": custom function lacks plugin prefix: " + function)
            # Selectors inside NV-prefixed Objective-C classes are class-scoped;
            # globally shared C entry points still have to use an NV prefix above.
            if path.suffix != ".xm" and not relative.startswith("Headers/") and not path.stem.startswith("NV"):
                for method in re.findall(r"^[+-]\s*\([^)]*\)\s*([A-Za-z_]\w*)", text, re.M):
                    if method not in SYSTEM_METHODS and not method.startswith(symbol + "_"):
                        report("ERROR", relative + ": custom selector lacks plugin prefix: " + method)
            for include in re.findall(r'^\s*#import\s+"([^"]+)"', text, re.M):
                candidates = [path.parent / include, project / "Sources" / include,
                              project / "Headers" / include, project / "Shared" / include]
                if not any(item.is_file() for item in candidates):
                    report("ERROR", relative + ": missing local import " + include)

    filter_plist = plists.get(prefix + ".plist", {})
    try:
        bundles = filter_plist["Filter"]["Bundles"]
        if not bundles or not all(isinstance(item, str) for item in bundles):
            raise ValueError("Bundles must be a nonempty list of strings")
        if meta["bundle"] not in bundles:
            report("WARN", "Filter changed from manifest bundle; review and update tweak.json")
        if bundles == ["com.apple.mobilenotes"]:
            hook = (project / "Hooks" / (prefix + "Main.xm")).read_text(encoding="utf-8")
            if "UIApplication" in hook and "SpringBoard" not in hook:
                report("NOTE", "Notes-only allowlist and UIApplication input event hook verified statically")
            else:
                report("ERROR", "Notes allowlist must pair with the scoped UIApplication hook")
        elif bundles != ["com.apple.springboard"]:
            report("WARN", "Custom filter; verify target methods and injection settings before install")
    except (KeyError, TypeError, ValueError) as error:
        report("ERROR", "Invalid injection filter: " + str(error))

    if meta["preferences"]:
        entry_path = "layout/Library/PreferenceLoader/Preferences/" + prefix + "Prefs.plist"
        entry = plists.get(entry_path, {}).get("entry", {})
        if not isinstance(entry, dict):
            report("ERROR", "PreferenceLoader entry must be a dictionary")
            entry = {}
        info = plists.get(prefix + "Prefs/Resources/Info.plist", {})
        if entry.get("bundle") != prefix + "Prefs" or entry.get("detail") != prefix + "RootListController":
            report("ERROR", "PreferenceLoader entry has mismatched bundle/controller")
        prefs_makefile = project / (prefix + "Prefs") / "Makefile"
        try:
            build_text = prefs_makefile.read_text(encoding="utf-8")
            resource_decl = prefix + "Prefs_RESOURCE_FILES = "
            resources = [line[len(resource_decl):].split() for line in build_text.splitlines()
                         if line.startswith(resource_decl)]
            expected = ["Resources/" + name for name in ICON_SIZES]
            if len(resources) != 1 or not set(expected).issubset(resources[0]):
                report("ERROR", "PreferenceBundle Makefile must package all three icon PNGs")
        except OSError as error:
            report("ERROR", "Cannot read PreferenceBundle Makefile: " + str(error))
        if entry.get("icon") != "icon.png":
            report("ERROR", "PreferenceLoader entry icon must be icon.png (filename only)")
        if entry.get("cell") != "PSLinkCell" or entry.get("isController") is not True:
            report("ERROR", "PreferenceLoader entry cell/isController mismatch")
        if entry.get("label") != meta.get("display_name"):
            report("ERROR", "PreferenceLoader entry label differs from project display name")
        if info.get("CFBundleExecutable") != prefix + "Prefs":
            report("ERROR", "PreferenceBundle executable differs from bundle name")
        if info.get("NSPrincipalClass") != entry.get("detail") or info.get("CFBundleIdentifier") != domain + ".preferences":
            report("ERROR", "PreferenceBundle Info.plist identity mismatch")
        for filename, size in ICON_SIZES.items():
            icon = project / (prefix + "Prefs") / "Resources" / filename
            if icon.is_file():
                try:
                    validate_icon(icon, size)
                except (OSError, ValueError) as error:
                    report("ERROR", "Invalid settings icon " + filename + ": " + str(error))
        root = plists.get(prefix + "Prefs/Resources/" + prefix + "Root.plist", {})
        items = root.get("items", [])
        if not isinstance(items, list):
            report("ERROR", "Preference specifiers must be a list")
            items = []
        for item in items:
            if not isinstance(item, dict):
                report("ERROR", "Preference specifier must be a dictionary")
                continue
            if "key" in item and item.get("defaults") != domain:
                report("ERROR", "Preference key uses another plugin's domain: " + str(item["key"]))
            cell_class = item.get("cellClass")
            if cell_class and (not isinstance(cell_class, str) or not cell_class.startswith(prefix)):
                report("ERROR", "Custom cell lacks plugin namespace: " + str(cell_class))
        if meta["slider"] and not any(isinstance(item, dict) and item.get("cellClass") == prefix + "SliderCell" for item in items):
            report("ERROR", "Slider component has no plist specifier")
    if not any(level == "ERROR" for level, _ in results):
        report("OK", "Project structure, local imports, plist identities and namespaces")
    report("NOTE", "Static checks only; not a Theos compile or device test")
    return results


def check_environment(scheme):
    results = []
    theos = os.environ.get("THEOS")
    if not theos:
        results.append(("ERROR", "THEOS is not set"))
    else:
        root = Path(theos).expanduser()
        for name in ("makefiles/common.mk", "makefiles/tweak.mk", "makefiles/bundle.mk"):
            if not (root / name).is_file():
                results.append(("ERROR", "Missing toolchain file: " + str(root / name)))
        include_roots = [root / "include", root / "vendor/include"]
        header = "roothide.h" if scheme == "roothide" else "rootless.h"
        if not any((include / header).is_file() for include in include_roots):
            results.append(("ERROR", "Missing toolchain header: " + header))
        if not list((root / "sdks").glob("iPhoneOS*.sdk")):
            results.append(("WARN", "No Theos-local iOS SDK found; verify SDKROOT or platform SDK discovery"))
    for command in ("make", "perl", "clang", "dpkg-deb"):
        binary = shutil.which(command)
        results.append(("OK" if binary else "WARN",
                        command + (": " + binary if binary else " not on PATH; check Theos toolchain overrides")))
    if os.name == "nt":
        results.append(("WARN", "Native Windows is not a supported Theos build environment; use WSL/Linux or a configured device shell"))
    if scheme == "roothide":
        results.append(("NOTE", "Roothide additionally requires its compatible Theos fork and libraries"))
    results.append(("NOTE", "Environment checks do not establish Minis import or on-device build compatibility"))
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", nargs="?")
    parser.add_argument("--environment", action="store_true")
    parser.add_argument("--scheme", choices=("rootful", "rootless", "roothide"), default="roothide")
    parser.add_argument("--deb", help="built package to inspect for packaged settings icons")
    args = parser.parse_args()
    if not args.project and (not args.environment or args.deb):
        parser.error("provide a project directory (or --environment alone)")
    results = check_project(args.project) if args.project else []
    if args.deb:
        try:
            meta = json.loads((Path(args.project)/"tweak.json").read_text(encoding="utf-8"))
            if meta["preferences"]:
                message = validate_deb_icons(args.deb, args.project, meta["class_prefix"], args.scheme)
                results.append(("OK", message))
            else:
                results.append(("NOTE", "No PreferenceBundle; settings icon check not applicable"))
        except (OSError, ValueError, KeyError, TypeError, tarfile.TarError) as error:
            results.append(("ERROR", "DEB settings icon check failed: " + str(error)))
    if args.environment:
        results += check_environment(args.scheme)
    for level, message in results:
        print("[{}] {}".format(level, message))
    return 1 if any(level == "ERROR" for level, _ in results) else 0


if __name__ == "__main__":
    sys.exit(main())
