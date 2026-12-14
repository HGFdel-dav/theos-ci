#!/usr/bin/env python3
"""Self-contained parser tests using synthetic (not iOS-built) Mach-O/DEB fixtures."""
import gzip
import hashlib
import io
import os
import plistlib
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import macho_verify
import verify_package

SOURCE = HERE.parent
DATA = "data.tar.gz"
CONTROL = "control.tar.gz"
DYLIB = "Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.dylib"
PREFBIN = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/LocalSystemKeyboardUnifierPrefs"
FILTER = "Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.plist"
INFO = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/Info.plist"
ROOT = "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/LocalSystemKeyboardUnifierRoot.plist"
LOADER = "Library/PreferenceLoader/Preferences/LocalSystemKeyboardUnifierPrefs.plist"


def synthetic_macho(corrupt=False):
    """Return a tiny unsigned-trust synthetic arm64e Mach-O with valid page hashes."""
    build = struct.pack("<6I", 0x32, 24, 2, 0x000F0000, 0x000F0500, 0)
    sig_cmd_size, sig_offset = 16, 32 + 24 + 16
    identifier = b"com.local.synthetic\0"
    cd_length = 44 + len(identifier) + 32
    super_length = 20 + cd_length
    signature_command = struct.pack("<4I", 0x1D, sig_cmd_size, sig_offset, super_length)
    header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0x80000002, 6, 2, len(build) + len(signature_command), 0, 0)
    prefix = header + build + signature_command
    hash_offset = 44 + len(identifier)
    digest = hashlib.sha256(prefix).digest()
    if corrupt:
        digest = bytes([digest[0] ^ 1]) + digest[1:]
    directory = struct.pack(
        ">9I4BI", 0xFADE0C02, cd_length, 0x20001, 0,
        hash_offset, 44, 0, 1, sig_offset, 32, 2, 0, 12, 0
    ) + identifier + digest
    superblob = struct.pack(">4I", 0xFADE0CC0, super_length, 1, 0) + struct.pack(">I", 20) + directory
    assert len(prefix) == sig_offset and len(superblob) == super_length
    return prefix + superblob


def _octal(value, size):
    text = ("%0*o" % (size - 1, value)).encode("ascii") + b"\0"
    if len(text) != size:
        raise ValueError("octal field overflow")
    return text


def tar_archive(entries):
    """entries: (path, bytes, mode, kind, linkname), with kind file/dir/symlink."""
    output = bytearray()
    for name, data, mode, kind, linkname in entries:
        name_bytes = name.encode("utf-8")
        prefix_bytes = b""
        if len(name_bytes) > 100:
            for split in (i for i, byte in enumerate(name_bytes) if byte == 47):
                if split <= 155 and len(name_bytes) - split - 1 <= 100:
                    prefix_bytes, name_bytes = name_bytes[:split], name_bytes[split + 1:]
                    break
            else:
                raise ValueError("fixture path too long")
        header = bytearray(512)
        header[:len(name_bytes)] = name_bytes
        header[100:108] = _octal(mode, 8)
        header[108:116] = _octal(0, 8)
        header[116:124] = _octal(0, 8)
        header[124:136] = _octal(len(data), 12)
        header[136:148] = _octal(0, 12)
        header[148:156] = b"        "
        header[156:157] = {"file": b"0", "dir": b"5", "symlink": b"2"}[kind]
        link = linkname.encode("utf-8")
        header[157:157 + len(link)] = link
        header[257:263] = b"ustar\0"
        header[263:265] = b"00"
        header[345:345 + len(prefix_bytes)] = prefix_bytes
        checksum = sum(header)
        header[148:156] = ("%06o\0 " % checksum).encode("ascii")
        output.extend(header)
        output.extend(data)
        output.extend(bytes((-len(data)) % 512))
    output.extend(bytes(1024))
    return bytes(output)


def ar_archive(members):
    output = bytearray(b"!<arch>\n")
    for name, content in members:
        header = (name + "/").encode("ascii").ljust(16)
        header += b"0           "[:12] + b"0     " + b"0     "
        header += b"100644  " + ("%-10d" % len(content)).encode("ascii") + b"`\n"
        assert len(header) == 60, len(header)
        output.extend(header)
        output.extend(content)
        if len(content) & 1:
            output.extend(b"\n")
    return bytes(output)


def fixture_entries():
    info_source = plistlib.loads((SOURCE / "plugin/LocalSystemKeyboardUnifierPrefs/Resources/Info.plist").read_bytes())
    info_source["CFBundleShortVersionString"] = "0.1.6"
    info_source["CFBundleVersion"] = "0.1.6"
    return {
        DYLIB: synthetic_macho(),
        PREFBIN: synthetic_macho(),
        FILTER: (SOURCE / "plugin/LocalSystemKeyboardUnifier.plist").read_bytes(),
        INFO: plistlib.dumps(info_source, fmt=plistlib.FMT_BINARY),
        ROOT: (SOURCE / "plugin/LocalSystemKeyboardUnifierPrefs/Resources/LocalSystemKeyboardUnifierRoot.plist").read_bytes(),
        LOADER: (SOURCE / "plugin/layout/Library/PreferenceLoader/Preferences/LocalSystemKeyboardUnifierPrefs.plist").read_bytes(),
    } | {
        "Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/" + icon:
            (SOURCE / "plugin/LocalSystemKeyboardUnifierPrefs/Resources" / icon).read_bytes()
        for icon in ("icon.png", "icon@2x.png", "icon@3x.png")
    }


def _tar_entries(payload, control_text, control_extras=(), extra_data=(), symlink=False, traversal=False):
    control = [("./", b"", 0o755, "dir", "")]
    control.append(("./control", control_text.encode("utf-8"), 0o644, "file", ""))
    for name, data in control_extras:
        control.append(("./" + name, data, 0o755 if name in ("postinst", "preinst", "postrm", "prerm") else 0o644, "file", ""))
    entries = [("./", b"", 0o755, "dir", "")]
    dirs = set()
    for path in payload:
        parts = path.split("/")[:-1]
        for i in range(1, len(parts) + 1):
            dirs.add("/".join(parts[:i]))
    entries.extend(("./" + name + "/", b"", 0o755, "dir", "") for name in sorted(dirs))
    entries.extend(("./" + name, data, verify_package.EXPECTED_FILES.get(name, 0o644), "file", "")
                   for name, data in payload.items())
    entries.extend(extra_data)
    if traversal:
        entries.append(("./../escape", b"evil", 0o644, "file", ""))
    if symlink:
        entries.append(("./Library/unsafe-link", b"", 0o777, "symlink", "../../outside"))
    return tar_archive(control), tar_archive(entries)


def create_deb(path, payload=None, version="0.1.6", architecture="iphoneos-arm64e",
               control_extras=(), extra_data=(), symlink=False, traversal=False,
               corrupt_signature=False):
    payload = dict(payload if payload is not None else fixture_entries())
    if corrupt_signature:
        payload[DYLIB] = synthetic_macho(corrupt=True)
    control_text = (SOURCE / 'plugin/control').read_text(encoding='utf-8').replace(
        'Version: 0.1.6', 'Version: ' + version).replace('Architecture: iphoneos-arm64e', 'Architecture: ' + architecture)
    control_tar, data_tar = _tar_entries(payload, control_text, control_extras, extra_data,
                                         symlink=symlink, traversal=traversal)
    control_gz = gzip.compress(control_tar, mtime=0)
    data_gz = gzip.compress(data_tar, mtime=0)
    path.write_bytes(ar_archive([
        ("debian-binary", b"2.0\n"),
        (CONTROL, control_gz),
        (DATA, data_gz),
    ]))
    return path


class PackageVerifierTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="keyboard-verify-fixture-")
        self.root = Path(self.temp.name)
        self.counter = 0

    def tearDown(self):
        self.temp.cleanup()

    def package(self, **kwargs):
        self.counter += 1
        return create_deb(self.root / ("fixture-%02d.deb" % self.counter), **kwargs)

    def rejects(self, **kwargs):
        artifact = self.package(**kwargs)
        with self.assertRaises((ValueError, OSError, struct.error)):
            verify_package.verify_deb(artifact, SOURCE)

    def test_synthetic_macho_signature(self):
        result = macho_verify.verify_macho(synthetic_macho(), "synthetic-test-only")
        self.assertEqual(result["architecture"], "arm64e")
        self.assertEqual(result["signature"]["code_directories"][0]["code_limit"], 72)
        self.assertEqual(len(result["signature"]["page_receipts"]), 1)

    def test_valid_fixture_passes_and_reports_scope(self):
        result = verify_package.verify_deb(self.package(), SOURCE, self.root / "out")
        self.assertEqual(result["verification"], "PASS")
        files = [m for m in result["payload_members"] if m["kind"] == "file"]
        self.assertEqual(len(files), 9)
        self.assertEqual({m['path'] for m in files}, set(fixture_entries()))
        self.assertEqual(result["binaries"][0]["signature"]["code_directories"][0]["code_pages"], 1)
        self.assertTrue((self.root / "out/VERIFICATION.json").is_file())

    def test_corrupt_signature_page_is_rejected(self):
        self.rejects(corrupt_signature=True)

    def test_wrong_arm64_abi_subtype_is_rejected(self):
        payload = fixture_entries()
        image = bytearray(payload[DYLIB])
        struct.pack_into("<I", image, 8, 2)
        payload[DYLIB] = bytes(image)
        self.rejects(payload=payload)

    def test_truncated_macho_is_rejected(self):
        payload = fixture_entries()
        payload[DYLIB] = synthetic_macho()[:-5]
        self.rejects(payload=payload)

    def test_path_traversal_is_rejected(self):
        self.rejects(traversal=True)

    def test_symlink_is_rejected(self):
        self.rejects(symlink=True)

    def test_missing_bundle_executable_is_rejected(self):
        payload = fixture_entries()
        del payload[PREFBIN]
        self.rejects(payload=payload)

    def test_missing_icon_is_rejected(self):
        payload = fixture_entries()
        del payload["Library/PreferenceBundles/LocalSystemKeyboardUnifierPrefs.bundle/icon@3x.png"]
        self.rejects(payload=payload)

    def test_wrong_version_is_rejected(self):
        self.rejects(version="0.1.4")

    def test_wrong_architecture_is_rejected(self):
        self.rejects(architecture="iphoneos-arm64")

    def test_filter_mismatch_is_rejected(self):
        payload = fixture_entries()
        payload[FILTER] = plistlib.dumps({"Filter": {"Bundles": ["com.apple.springboard"]}})
        self.rejects(payload=payload)

    def test_control_script_is_rejected(self):
        self.rejects(control_extras=(("postinst", b"#!/bin/sh\nexit 0\n"),))


if __name__ == "__main__":
    unittest.main(verbosity=2)
