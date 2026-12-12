#!/usr/bin/env python3
"""Synthetic parser fixtures only; no Mach-O or Rust compilation occurs."""
import pathlib
import sys
import unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import macho_verify


def thin(subtype=2, filetype=1, version_command=False, minimum=0x000F0500):
    commands = b""
    count = 0
    if version_command:
        commands = __import__("struct").pack("<6I", 0x32, 24, 2, minimum,
                                                0x001F0000, 0)
        count = 1
    s = subtype if subtype < 0x80000000 else subtype - 0x100000000
    return __import__("struct").pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C,
                                      s, filetype, count, len(commands), 0, 0) + commands


def ar_member(name, data):
    fields = [name + "/", "0", "0", "0", "100644", str(len(data))]
    widths = [16, 12, 6, 6, 8, 10]
    head = "".join(str(v).ljust(w)[:w] for v, w in zip(fields, widths)) + "`\n"
    body = head.encode("ascii") + data
    if len(data) & 1:
        body += b"\n"
    return body


def bsd_ar_member(name, data):
    payload = name.encode("ascii") + b"\x00" + data
    fields = ["#1/%d" % len(name + "\x00"), "0", "0", "0", "100644", str(len(payload))]
    widths = [16, 12, 6, 6, 8, 10]
    head = "".join(str(v).ljust(w)[:w] for v, w in zip(fields, widths)) + "`\n"
    body = head.encode("ascii") + payload
    if len(payload) & 1:
        body += b"\n"
    return body


def archive(*members):
    return macho_verify.AR_MAGIC + b"".join(ar_member(n, d) for n, d in members)


class MachOProbeTests(unittest.TestCase):
    def test_arm64e_archive_requires_full_subtype(self):
        result = macho_verify.parse_file(archive(("probe.o", thin())), "x.a", 2, False, None)
        self.assertEqual(result["kind"], "static_archive")
        self.assertEqual(result["members"][0]["cpu_subtype_full"], "0x00000002")

    def test_archive_ignores_bsd_symbol_table(self):
        data = archive(("__.SYMDEF SORTED", b"\x00\x01\x02\x03"), ("probe.o", thin()))
        result = macho_verify.parse_file(data, "x.a", 2, False, None)
        self.assertEqual(len(result["members"]), 1)
        self.assertEqual(result["members"][0]["name"], "x.a(probe.o)")

    def test_archive_ignores_extended_name_symbol_table(self):
        # LLVM ar on macOS stores long member names BSD-style as "#1/<len>".
        data = (macho_verify.AR_MAGIC
                + bsd_ar_member("__.SYMDEF SORTED", b"\x00\x01\x02\x03")
                + bsd_ar_member("probe.o", thin()))
        result = macho_verify.parse_file(data, "x.a", 2, False, None)
        self.assertEqual(len(result["members"]), 1)
        self.assertEqual(result["members"][0]["name"], "x.a(probe.o)")

    def test_archive_rejects_plain_arm64_member(self):
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(archive(("wrong.o", thin(subtype=0))), "x.a", 2, False, None)

    def test_archive_rejects_mixed_subtypes(self):
        data = archive(("good.o", thin()), ("wrong.o", thin(subtype=0x80000002)))
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(data, "x.a", 2, False, None)

    def test_linked_ios_image_requires_exact_deployment(self):
        image = thin(subtype=2, filetype=2, version_command=True)
        result = macho_verify.parse_file(image, "probe", 2, True, "15.5.0")
        self.assertEqual(result["build"]["platform"], 2)
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(image, "probe", 2, True, "14.0.0")

    def test_linked_image_rejects_non_ios_platform(self):
        import struct
        commands = struct.pack("<6I", 0x32, 24, 1, 0x000F0500, 0x001F0000, 0)
        s = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 2, 2, 1, 24, 0, 0) + commands
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(s, "probe", 2, True, "15.5.0")

    def test_archive_rejects_deployment_checks_as_noop(self):
        data = archive(("probe.o", thin()))
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(data, "x.a", 2, True, None)

    def test_truncated_archive_rejected(self):
        with self.assertRaises(macho_verify.VerifyError):
            macho_verify.parse_file(macho_verify.AR_MAGIC + b"short", "x.a", 2, False, None)


if __name__ == "__main__":
    unittest.main(verbosity=2)
