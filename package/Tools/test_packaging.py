#!/usr/bin/env python3
"""Synthetic host fixtures only: no iOS compilation, DEB build or device calls."""
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tempfile
import unittest
import st_package as p


def fake_image(product="tool", sdk=0x0f0500, minimum=0x0f0500, subtype=0x80000002,
               load="/System/Library/Frameworks/Foundation.framework/Foundation",
               symbol=None, exported=False, entitlements=None):
    """A data fixture with load commands + hashes, NOT executable machine code."""
    def dylib(cmd, name):
        raw = name.encode() + b"\0"
        size = (24 + len(raw) + 7) & ~7
        return struct.pack("<6I", cmd, size, 24, 0, 0, 0) + raw + b"\0" * (size - 24 - len(raw))
    commands = [struct.pack("<6I", 0x32, 24, 2, minimum, sdk, 0), dylib(0xc, load)]
    if product == "prefs":
        commands.append(dylib(0xd, "/" + p.BUNDLE + "SwapTunePrefs"))
    strings = b"\0" + (symbol.encode() + b"\0" if symbol else b"")
    if symbol:
        commands.append(struct.pack("<6I", 2, 24, 400, 1, 416, len(strings)))
    if product == "tool" and entitlements is None:
        entitlements = p.plist((p.PROJECT / "Packaging/Tool.entitlements").read_bytes())
    identifier, offset = b"fixture\0", 512
    hoff = 44 + len(identifier)
    cdlen = hoff + 32
    xml = (struct.pack(">II", 0xfade7171, 8 + len(plistlib.dumps(entitlements))) + plistlib.dumps(entitlements)) if entitlements is not None else b""
    count = 2 if xml else 1
    siglen = 12 + count * 8 + cdlen + len(xml)
    commands.append(struct.pack("<4I", 0x1d, 16, offset, siglen))
    raw_commands = b"".join(commands)
    header = struct.pack("<8I", 0xfeedfacf, 0x100000c, subtype, 2 if product == "tool" else 6,
                         len(commands), len(raw_commands), 0, 0)
    data = bytearray(header + raw_commands + b"\0" * (offset - 32 - len(raw_commands)))
    if symbol:
        data[400:416] = struct.pack("<IBBHQ", 1, 0x0f if exported else 0x01, 1 if exported else 0, 0, 0)
        data[416:416 + len(strings)] = strings
    cd = struct.pack(">9I4BI", 0xfade0c02, cdlen, 0x20001, 2, hoff, 44, 0, 1, offset, 32, 2, 0, 9, 0)
    cd += identifier + hashlib.sha256(data).digest()
    start = 12 + count * 8
    indexes = struct.pack(">II", 0, start)
    if xml:
        indexes += struct.pack(">II", 5, start + len(cd))
    return bytes(data) + struct.pack(">III", 0xfade0cc0, siglen, count) + indexes + cd + xml


class PackagingTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="st-packaging-fixture-")
        self.root = Path(self.tmp.name)
        self.project = self.root / "project"
        self.project.mkdir()
        for name in ("Makefile", "control", "apelin-project.json"):
            shutil.copy2(p.PROJECT / name, self.project / name)
        for name in ("Packaging", "Resources"):
            shutil.copytree(p.PROJECT / name, self.project / name)
        (self.project / "Tools").mkdir()
        for name in ("STBuildGuard.h", "STPrefsSDK.h"):
            shutil.copy2(p.PROJECT / "Tools" / name, self.project / "Tools" / name)
        self.stage = self.root / "stage"
        self.stage.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def bad(self, function, *args, **kwargs):
        with self.assertRaises(ValueError):
            function(*args, **kwargs)

    def fixture_files(self):
        p.write_stage(self.stage, self.project)
        files = p.stage_files(self.stage)
        for name in ("Info.plist", "Root.plist", *p.ICONS):
            files[p.BUNDLE + name] = ((self.project / "Resources" / name).read_bytes(), 0o644)
        files[p.BUNDLE + "SwapTunePrefs"] = (fake_image("prefs"), 0o755)
        files["usr/bin/swaptune"] = (fake_image(), 0o755)
        files["DEBIAN/control"] = ((self.project / "control").read_bytes(), 0o644)
        return files

    def test_source_declarations(self):
        self.assertEqual(p.source(self.project)["status"], "PASS")

    def test_wrong_sdk_and_arch_declarations(self):
        path = self.project / "Makefile"
        original = path.read_text()
        for old, new in (("iphone:clang:15.5:15.5", "iphone:clang:18.5:15.5"),
                         ("ARCHS := arm64e", "ARCHS := arm64")):
            with self.subTest(new=new):
                path.write_text(original.replace(old, new))
                self.bad(p.source, self.project)
        path.write_text(original)

    def test_compiler_and_archive_version_mismatch_rejected(self):
        make = self.project / "Makefile"
        before = make.read_text()
        changed = before.replace(p.VERSION, "0.6.12")
        self.assertNotEqual(before, changed)
        make.write_text(changed)
        self.bad(p.source, self.project)
        make.write_text(before)
        archive = self.project / "apelin-project.json"
        import json
        record = json.loads(archive.read_text())
        record["proposedVersion"] = "0.6.12"
        archive.write_text(json.dumps(record))
        self.bad(p.source, self.project)

    def test_missing_arc_guard(self):
        path = self.project / "Makefile"
        path.write_text(path.read_text().replace("-fobjc-arc", ""))
        self.bad(p.source, self.project)

    def test_active_apelin_rejected(self):
        (self.project / "apelin-project.json").write_text('{"active": true, "environment": {}}')
        self.bad(p.source, self.project)

    def test_icon_crc_and_size(self):
        data = bytearray((self.project / "Resources/icon.png").read_bytes())
        data[30] ^= 1
        self.bad(p.png, data)
        (self.project / "Resources/icon.png").write_bytes(p.rgba_png(1, 1, b"\0\0\0\0"))
        self.bad(p.source, self.project)

    def test_rgba_pixels_unchanged_on_roundtrip(self):
        for name, size in p.ICONS.items():
            w, h, color, pixels = p.png((self.project / "Resources" / name).read_bytes())
            self.assertEqual((w, h, color), (size, size, 6))
            self.assertEqual(p.png(p.rgba_png(w, h, pixels))[3], pixels)

    def test_stage_paths_modes_and_prefix_resolution(self):
        p.write_stage(self.stage, self.project)
        files = p.stage_files(self.stage)
        self.assertEqual(set(files), {p.DAEMON, p.ENTRY, "DEBIAN/postinst", "DEBIAN/prerm"})
        self.assertEqual(files["DEBIAN/postinst"][1], 0o755)
        self.assertEqual(files[p.DAEMON][1], 0o644)
        self.assertNotIn(b"@PREFIX@", files[p.DAEMON][0])

    def test_rootless_or_foreign_prefix_rejected(self):
        for scheme, prefix in (("rootless", "/var/jb"), ("rootful", ""), ("roothide", "/var/jb")):
            with self.subTest(scheme=scheme):
                self.bad(p.write_stage, self.stage, self.project, scheme, prefix)
        self.assertEqual(list(self.stage.iterdir()), [])

    def test_unknown_prefix_token_rejected(self):
        self.bad(p.render, b"@ROOTFS@/var/log/swaptune.log")

    def test_staging_parent_symlink_rejected(self):
        outside = self.root / "outside"
        outside.mkdir()
        (self.stage / "Library").symlink_to(outside, target_is_directory=True)
        self.bad(p.write_stage, self.stage, self.project)
        self.assertEqual(list(outside.iterdir()), [])

    def test_all_launchd_autostart_triggers_rejected(self):
        d = p.daemon(p.render((self.project / ("Packaging/" + p.LABEL + ".plist.in")).read_bytes()))
        variants = ({"KeepAlive": True}, {"KeepAlive": {"SuccessfulExit": False}},
                    {"RunAtLoad": True}, {"Disabled": False}, {"StartInterval": 60},
                    {"WatchPaths": ["/tmp"]}, {"Sockets": {}},
                    {"StandardOutPath": "/rootfs/var/log/swaptune.log"},
                    {"ProgramArguments": ["/var/jb/usr/bin/swaptune", "watch"]},
                    {"ProgramArguments": ["/usr/bin/swaptune", "budget", "renew", "--confirm-budget-reset"]})
        for change in variants:
            with self.subTest(change=change):
                self.bad(p.daemon, plistlib.dumps(dict(d, **change)))

    def test_maintainer_activation_and_writes_rejected(self):
        data = p.render((self.project / "Packaging/postinst.in").read_bytes())
        for command in ("launchctl bootstrap system X", "launchctl kickstart X", "launchctl load -w X",
                        "swaptune apply", "swaptune watch", "swaptune budget renew --confirm-budget-reset", "sysctl -w kern.memorystatus_freeze_budget_multiplier=100", "sysctl -w vm.test=1", "mkdir /var/mobile/Library/Preferences"):
            with self.subTest(command=command):
                self.bad(p.maintainer, data + command.encode() + b"\n", "postinst")

    def test_generated_maintainers_only_stop_via_stub(self):
        # Only our generated copies run, with PATH containing a fixture stub.
        # Original maintainer scripts and native launchctl are NEVER executed.
        p.write_stage(self.stage, self.project)
        stubdir = self.root / "stub-bin"
        stubdir.mkdir()
        stub = stubdir / "launchctl"
        stub.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$ST_TEST_LOG"\nexit 9\n')
        stub.chmod(0o755)
        log = self.root / "calls.txt"
        cases = {"postinst": ("configure", "abort-upgrade", "abort-remove", "abort-deconfigure"),
                 "prerm": ("remove", "upgrade", "deconfigure", "failed-upgrade")}
        for phase, allowed in cases.items():
            for argument in (*allowed, "ignored", ""):
                with self.subTest(phase=phase, argument=argument):
                    log.unlink(missing_ok=True)
                    path = self.stage / "DEBIAN" / phase
                    subprocess.run(["/bin/sh", "-n", str(path)], check=True, timeout=5)
                    run = subprocess.run(["/bin/sh", str(path), argument], timeout=5,
                                         env={"PATH": str(stubdir), "ST_TEST_LOG": str(log)}, capture_output=True)
                    self.assertEqual(run.returncode, 0)
                    calls = log.read_text().splitlines() if log.exists() else []
                    self.assertEqual(calls, ["bootout system/" + p.LABEL, "bootout user/501/" + p.LABEL]
                                     if argument in allowed else [])

    def test_synthetic_complete_layout_and_signed_metadata(self):
        result = p.verify_files(self.fixture_files(), self.project)
        self.assertEqual(result["status"], "PASS")
        self.assertEqual(result["tool"]["signature"]["code_directories"][0]["code_pages"], 1)
        self.assertEqual(result["prefs"]["sdk"], "15.5.0")

    def test_extra_payload_rejected(self):
        files = self.fixture_files()
        files["usr/bin/root-helper"] = (b"NOT AN EXECUTABLE", 0o755)
        self.bad(p.verify_files, files, self.project)

    def test_maintainer_mode_rejected(self):
        files = self.fixture_files()
        files["DEBIAN/postinst"] = (files["DEBIAN/postinst"][0], 0o644)
        self.bad(p.verify_files, files, self.project)

    def test_package_architecture_and_version_rejected(self):
        data = (self.project / "control").read_bytes()
        for old, new in ((b"iphoneos-arm64e", b"iphoneos-arm64"), (p.VERSION.encode(), b"0.6.6")):
            with self.subTest(new=new):
                mutant=data.replace(old,new)
                self.assertNotEqual(mutant,data,"negative fixture must actually mutate input")
                self.bad(p.control,mutant)

    def test_preferences_bundle_identity_rejected(self):
        files = self.fixture_files()
        data = p.plist(files[p.BUNDLE + "Info.plist"][0])
        data["CFBundleExecutable"] = "OtherPrefs"
        files[p.BUNDLE + "Info.plist"] = (plistlib.dumps(data), 0o644)
        self.bad(p.verify_files, files, self.project)

    def test_actual_image_sdk_and_minimum_rejected(self):
        for kwargs in ({"sdk": 0x120500}, {"minimum": 0x0f0000}):
            with self.subTest(kwargs=kwargs):
                self.bad(p.validate_image, fake_image(**kwargs), "tool", self.project)

    def test_arm64_and_fat_dual_output_rejected(self):
        arm64e, arm64 = fake_image(), fake_image(subtype=0)
        self.bad(p.validate_image, arm64, "tool", self.project)
        offset = 64
        header = struct.pack(">II", 0xcafebabe, 2)
        header += struct.pack(">5I", 0x100000c, 0x80000002, offset, len(arm64e), 0)
        header += struct.pack(">5I", 0x100000c, 0, offset + len(arm64e), len(arm64), 0)
        fat = header + b"\0" * (offset - len(header)) + arm64e + arm64
        self.assertEqual([d["arch"] for d in p.images(fat)], ["arm64e", "arm64"])
        self.bad(p.validate_image, fat, "tool", self.project)

    def test_direct_libjailbreak_load_or_symbol_rejected(self):
        for load in ("/var/jb/basebin/libjailbreak.dylib", "/usr/lib/libjailbreak.dylib",
                     "@loader_path/.jbroot/usr/lib/libjailbreak.dylib"):
            with self.subTest(load=load):
                self.bad(p.validate_image, fake_image(load=load), "tool", self.project)
        self.bad(p.validate_image, fake_image(symbol="_kread64"), "tool", self.project)

    def test_verified_roothide_library_target_allowed(self):
        target = "@loader_path/.jbroot/usr/lib/libroothide.dylib"
        self.assertIn(target, p.validate_image(fake_image(load=target), "tool", self.project)["load_targets"])

    def test_nslog_and_public_own_symbol_rejected(self):
        self.bad(p.validate_image, fake_image(symbol="_NSLog"), "tool", self.project)
        self.bad(p.validate_image, fake_image(symbol="_STPublic", exported=True), "tool", self.project)

    def test_code_page_tampering_rejected(self):
        data = bytearray(fake_image())
        data[350] ^= 1
        self.bad(p.images, data)

    def test_short_codelimit_with_valid_hash_rejected(self):
        # Data only: recompute a valid hash for just the header, leaving the
        # remainder before LC_CODE_SIGNATURE unauthenticated. Must still fail.
        for product in ("tool", "prefs"):
            data = bytearray(fake_image(product))
            signature_offset = 512
            cd = signature_offset + struct.unpack_from(">I", data, signature_offset + 16)[0]
            hash_offset = struct.unpack_from(">I", data, cd + 16)[0]
            struct.pack_into(">I", data, cd + 32, 32)
            data[cd + hash_offset:cd + hash_offset + 32] = hashlib.sha256(data[:32]).digest()
            with self.subTest(product=product):
                with self.assertRaisesRegex(ValueError, "complete pre-signature region"):
                    p.validate_image(bytes(data), product, self.project)

    def test_special_permission_bits_rejected(self):
        for path, mode in (("usr/bin/swaptune", 0o4755),
                           (p.BUNDLE + "SwapTunePrefs", 0o2755),
                           ("DEBIAN/postinst", 0o1755)):
            files = self.fixture_files()
            files[path] = (files[path][0], mode)
            with self.subTest(path=path):
                self.bad(p.verify_files, files, self.project)

    def test_tool_entitlements_mismatch_rejected(self):
        self.bad(p.validate_image, fake_image(entitlements={}), "tool", self.project)
        expected = p.plist((self.project / "Packaging/Tool.entitlements").read_bytes())
        self.assertIs(expected.pop("com.apple.private.write-kr-experiment-factors"), True)
        self.bad(p.validate_image, fake_image(entitlements=expected), "tool", self.project)

    def test_local_runner_preflight_refused(self):
        if os.sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true":
            return  # positive prepared-runner preflight is the future CI's job
        self.bad(p.environment, self.project)

    def test_ci_helper_refuses_without_running_make(self):
        run = subprocess.run(["/bin/sh", str(p.PROJECT / "Tools/st_ci_build.sh")], timeout=5,
                             env={"GITHUB_ACTIONS": "", "PATH": str(self.root / "missing-bin")}, capture_output=True)
        self.assertEqual(run.returncode, 2)
        self.assertIn(b"Refusing local/iSH build", run.stderr)


class PortableReceiptTests(unittest.TestCase):
    def test_failure_keeps_earlier_and_failing_receipts(self):
        import contextlib,io,json,sys
        from unittest.mock import patch
        import test_local as host
        def sequence():
            host.run([sys.executable,'-c','print("EARLIER_OK")'])
            host.run([sys.executable,'-c','import sys; print("FAILED_OUT"); print("FAILED_ERR",file=sys.stderr); sys.exit(7)'])
        with tempfile.TemporaryDirectory() as temp:
            output=Path(temp)/'partial.json';console=io.StringIO()
            with patch.object(host,'execute',side_effect=sequence),contextlib.redirect_stdout(console):
                with self.assertRaises(AssertionError):host.main(['--output',str(output)])
            result=json.loads(output.read_text())
            self.assertEqual(result['status'],'PORTABLE_FAILED')
            self.assertEqual([r['exit'] for r in result['command_receipts']],[0,7])
            self.assertIn('EARLIER_OK',console.getvalue());self.assertIn('FAILED_ERR',console.getvalue())
            self.assertIn('FAILED_OUT',result['command_receipts'][-1]['stdout'])

    def test_timeout_keeps_partial_streams(self):
        import contextlib,io,json
        from unittest.mock import patch
        import test_local as host
        error=subprocess.TimeoutExpired(['fixture'],120,output=b'PARTIAL_OUT',stderr=b'PARTIAL_ERR')
        with tempfile.TemporaryDirectory() as temp:
            output=Path(temp)/'partial.json'
            with patch.object(host,'execute',side_effect=lambda:host.run(['fixture'])),patch.object(host.subprocess,'run',side_effect=error),contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaises(subprocess.TimeoutExpired):host.main(['--output',str(output)])
            result=json.loads(output.read_text());row=result['command_receipts'][0]
            self.assertEqual(result['status'],'PORTABLE_FAILED');self.assertTrue(row['timed_out'])
            self.assertIsNone(row['exit']);self.assertEqual(row['stderr'],'PARTIAL_ERR')

    def test_bad_variant_success_is_not_accepted(self):
        import contextlib,io,sys
        import test_local as host
        host.COMMAND_RECEIPTS.clear()
        with contextlib.redirect_stdout(io.StringIO()),self.assertRaisesRegex(AssertionError,'bad variant escaped'):
            host.run([sys.executable,'-c','print("UNEXPECTED_SUCCESS")'],expected=1)
        self.assertEqual(host.COMMAND_RECEIPTS[-1]['exit'],0)

    def test_expected_refusal_still_records_output(self):
        import contextlib,io,sys
        import test_local as host
        with contextlib.redirect_stdout(io.StringIO()):
            row=host.run([sys.executable,'-c','import sys; print("EXPECTED_REFUSAL"); sys.exit(1)'],expected=1)
        self.assertEqual(row['exit'],1);self.assertIn('EXPECTED_REFUSAL',row['stdout'])


if __name__ == "__main__":
    unittest.main(verbosity=2)
