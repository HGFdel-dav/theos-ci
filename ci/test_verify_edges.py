#!/usr/bin/env python3
"""Edge tests for verify_package using synthetic tar/ar/DEB data only.

No sample is executed, installed, signed, or fetched. These tests intentionally
assert the intended parser contract; a failure is a production-parser finding,
not permission to weaken verification.
"""
import gzip
import plistlib
import re
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import test_verify_package as fixture
import verify_package


class PackageVerifierEdgeTests(unittest.TestCase):
    def setUp(self):
        self.temp = fixture.tempfile.TemporaryDirectory(prefix="keyboard-edge-fixture-")
        self.root = Path(self.temp.name)
        self.base = fixture.create_deb(self.root / "base.deb")

    def tearDown(self):
        self.temp.cleanup()

    def _replace_data_tar(self, raw_tar, filename="changed.deb"):
        ar = verify_package._ar_members(self.base.read_bytes())
        members = [(name, meta["bytes"]) for name, meta in ar.items()]
        members = [(name, gzip.compress(raw_tar, mtime=0) if name == "data.tar.gz" else payload)
                   for name, payload in members]
        target = self.root / filename
        target.write_bytes(fixture.ar_archive(members))
        return target

    def _data_entries(self, root_name="./"):
        ar = verify_package._ar_members(self.base.read_bytes())
        raw = verify_package._decompress(ar["data.tar.gz"]["bytes"],
                                         verify_package.MAX_DATA_TAR, "data.tar.gz")
        parsed = verify_package._tar_members(raw, "data")
        entries = [(root_name, b"", verify_package.DIR_MODE, "dir", "")]
        for name, item in sorted(parsed.items()):
            if item["kind"] == "directory":
                entries.append(("./" + name + "/", b"", item["mode"], "dir", ""))
            else:
                entries.append(("./" + name, item["bytes"], item["mode"], "file", ""))
        return entries

    def test_non_root_numeric_tar_owner_is_rejected_with_values(self):
        original = fixture.tar_archive([(".", b"", 0o755, "dir", ""),
                                        ("./edge", b"ok", 0o644, "file", "")])
        # Check both control/data, archive root/file, UID-only/GID-only/both.
        for label in ("control", "data"):
            for offset in (0, 512):
                for uid, gid in ((501, 0), (0, 20), (501, 20)):
                    with self.subTest(label=label, offset=offset, uid=uid, gid=gid):
                        raw = bytearray(original)
                        header = bytearray(raw[offset:offset + 512])
                        header[108:116] = fixture._octal(uid, 8)
                        header[116:124] = fixture._octal(gid, 8)
                        header[148:156] = b"        "
                        header[148:156] = ("%06o\0 " % sum(header)).encode("ascii")
                        self.assertEqual(len(header), 512)
                        raw[offset:offset + 512] = header
                        with self.assertRaisesRegex(ValueError, "non-root tar owner is forbidden for ") as caught:
                            verify_package._tar_members(bytes(raw), label)
                        self.assertIn("(uid=%d gid=%d)" % (uid, gid), str(caught.exception))

    def test_root_dot_directory_entry_is_accepted(self):
        """dm.pl/dpkg tar streams may encode the archive root as `.`."""
        raw = fixture.tar_archive([(".", b"", 0o755, "dir", ""),
                                   ("./edge", b"ok", 0o644, "file", "")])
        members = verify_package._tar_members(raw, "data")
        self.assertEqual(members["edge"]["bytes"], b"ok")

    def test_root_dot_slash_directory_entry_is_accepted(self):
        raw = fixture.tar_archive([("./", b"", 0o755, "dir", ""),
                                   ("./edge", b"ok", 0o644, "file", "")])
        members = verify_package._tar_members(raw, "data")
        self.assertEqual(members["edge"]["bytes"], b"ok")

    def test_ustar_prefix_decodes_long_resource_path_without_extensions(self):
        path = "d" * 90 + "/" + "r" * 24
        self.assertGreater(len(path.encode("utf-8")), 100)
        raw = fixture.tar_archive([(path, b"resource", 0o644, "file", "")])
        parsed = verify_package._tar_members(raw, "data")
        self.assertEqual(parsed[path]["bytes"], b"resource")
        # In the complete package this otherwise-valid member is rejected only
        # as an unexpected resource, not as malformed/unsupported tar syntax.
        package = self._replace_data_tar(raw, "long-name.deb")
        with self.assertRaisesRegex(ValueError, "payload file set mismatch"):
            verify_package.verify_deb(package, fixture.SOURCE)

    def test_dm_pl_directories_without_trailing_slashes_are_accepted(self):
        entries = self._data_entries(root_name=".")
        entries = [(name.rstrip("/") if kind == "dir" else name, data, mode, kind, link)
                   for name, data, mode, kind, link in entries]
        package = self._replace_data_tar(fixture.tar_archive(entries), "dm-pl-directories.deb")
        result = verify_package.verify_deb(package, fixture.SOURCE)
        self.assertEqual(result["verification"], "PASS")

    def test_truncated_ar_member_payload_is_rejected_at_ar_bounds(self):
        raw = fixture.ar_archive([("edge", b"x" * 100)])
        with self.assertRaisesRegex(ValueError, "ar member bounds: edge"):
            verify_package._ar_members(raw[:-1])

    def test_truncated_tar_member_payload_is_rejected_at_tar_bounds(self):
        raw = bytearray(fixture.tar_archive([("edge", b"payload", 0o644, "file", "")]))
        header = bytearray(raw[:512])
        header[124:136] = fixture._octal(4096, 12)
        header[148:156] = b"        "
        header[148:156] = ("%06o\0 " % sum(header)).encode("ascii")
        raw[:512] = header
        with self.assertRaisesRegex(ValueError, "truncated tar member"):
            verify_package._tar_members(bytes(raw), "data")

    def test_wrong_payload_mode_rejected_at_resource_mode_check(self):
        entries = self._data_entries()
        for i, (name, data, mode, kind, link) in enumerate(entries):
            if name.endswith("LocalSystemKeyboardUnifier.plist"):
                entries[i] = (name, data, 0o600, kind, link)
                break
        else:
            self.fail("filter resource absent from synthetic package")
        package = self._replace_data_tar(fixture.tar_archive(entries), "wrong-mode.deb")
        with self.assertRaisesRegex(ValueError, "payload mode mismatch for " + re.escape(fixture.FILTER)):
            verify_package.verify_deb(package, fixture.SOURCE)

    def test_gzip_expansion_over_data_limit_is_rejected(self):
        for bad in (gzip.compress(b"x" * (verify_package.MAX_DATA_TAR + 1), mtime=0),
                    gzip.compress(b"ok", mtime=0)[:-3],
                    gzip.compress(b"ok", mtime=0) + b"trailing"):
            with self.subTest(size=len(bad)):
                with self.assertRaises(ValueError):
                    verify_package._decompress(bad, verify_package.MAX_DATA_TAR, "data.tar.gz")

    def test_xz_stream_truncation_and_trailing_data_are_rejected(self):
        import lzma
        good=lzma.compress(b"valid archive bytes",format=lzma.FORMAT_XZ)
        self.assertEqual(verify_package._decompress(good,128,"data.tar.xz"),b"valid archive bytes")
        for bad in (good[:-2], good+b"trailing", good+lzma.compress(b"second")):
            with self.subTest(length=len(bad)):
                with self.assertRaises(ValueError):
                    verify_package._decompress(bad,128,"data.tar.xz")

    def test_unexpected_payload_file_rejected_at_file_set_check(self):
        package = fixture.create_deb(self.root / "extra-file.deb",
                                     extra_data=(("./unexpected-resource", b"x", 0o644, "file", ""),))
        with self.assertRaisesRegex(ValueError, "payload file set mismatch.*unexpected-resource"):
            verify_package.verify_deb(package, fixture.SOURCE)

    def test_control_maintainer_script_rejected_by_script_policy(self):
        package = fixture.create_deb(self.root / "script.deb",
                                     control_extras=(("postinst", b"#!/bin/sh\nexit 0\n"),))
        with self.assertRaisesRegex(ValueError, "maintainer scripts or unsupported control files are forbidden.*postinst"):
            verify_package.verify_deb(package, fixture.SOURCE)

    def test_plist_integer_zero_does_not_match_boolean_false(self):
        payload = fixture.fixture_entries()
        root = plistlib.loads(payload[fixture.ROOT])
        enabled = next(item for item in root["items"] if isinstance(item, dict) and item.get("key") == "enabled")
        self.assertIs(enabled["default"], False)
        enabled["default"] = 0
        payload[fixture.ROOT] = plistlib.dumps(root, fmt=plistlib.FMT_BINARY)
        package = fixture.create_deb(self.root / "plist-zero.deb", payload=payload)
        with self.assertRaisesRegex(ValueError, "preference specifiers semantic plist mismatch with source"):
            verify_package.verify_deb(package, fixture.SOURCE)

    def test_ustar_extension_type_is_rejected(self):
        raw = bytearray(fixture.tar_archive([("edge", b"x", 0o644, "file", "")]))
        header = bytearray(raw[:512])
        header[156:157] = b"x"  # PAX extended-header marker; never invoke extensions.
        header[148:156] = b"        "
        header[148:156] = ("%06o\0 " % sum(header)).encode("ascii")
        raw[:512] = header
        with self.assertRaisesRegex(ValueError, "tar links/extensions/special files are forbidden"):
            verify_package._tar_members(bytes(raw), "data")


if __name__ == "__main__":
    unittest.main(verbosity=2)
