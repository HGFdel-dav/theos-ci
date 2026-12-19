#!/usr/bin/env python3
"""Synthetic host-only tests; placeholders are JSON, NEVER iOS/Mach-O code.

Run: python3 -B test_verify_deb.py
Only verify_deb.py beside this file is loaded. Every source/manifest/parser/DEB
fixture is private to TemporaryDirectory. Real dpkg-deb extracts synthetic tars.
See API-NOTE.md for the two fixture constants and legacy-adapter limitations.
"""
import contextlib
import copy
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import shutil
import sys
import tarfile
import tempfile
import types
import unittest
from unittest import mock

sys.dont_write_bytecode = True
SPEC = importlib.util.spec_from_file_location("dyyy29_gate_under_test", Path(__file__).with_name("verify_deb.py"))
gate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gate)
FILTER_BYTES = plistlib.dumps(gate.FILTER, sort_keys=True)
CONTROL = {"Package": "com.huami.dyyy", "Name": "DYYY", "Version": "41.1.38",
           "Architecture": "iphoneos-arm64", "Description": "Synthetic unit fixture only"}
PLACEHOLDER = b"DYYY29 TEST ONLY -- NOT MACH-O\n"
MACHO_ADAPTER = '''import json
def verify_dual(data):
    prefix = b"DYYY29 TEST ONLY -- NOT MACH-O\\n"
    if not data.startswith(prefix):
        raise ValueError("not a synthetic JSON placeholder")
    return json.loads(data[len(prefix):])
'''
PACKAGE_ADAPTER = '''import io
import tarfile
from pathlib import PurePosixPath
from macho_verify import verify_dual

def fields(raw):
    result = {}
    for line in raw.decode("utf-8").splitlines():
        if not line:
            continue
        key, value = line.split(":", 1)
        if key in result:
            raise ValueError("duplicate control field")
        result[key] = value.strip()
    return result

def tar_members(raw):
    result = {}
    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as archive:
        for item in archive:
            data = b"" if item.isdir() else archive.extractfile(item).read()
            result[str(PurePosixPath(item.name))] = dict(
                data=data, mode=item.mode, uid=item.uid, gid=item.gid,
                uname=item.uname, gname=item.gname, directory=item.isdir())
    return result
'''


def digest(data):
    return hashlib.sha256(data).hexdigest()


def fields_bytes(fields):
    return ("".join(f"{key}: {value}\n" for key, value in fields.items())).encode()


def entry(name, data=b"", **changes):
    result = dict(name=name, data=data, type=tarfile.REGTYPE, mode=0o644,
                  uid=0, gid=0, uname="root", gname="wheel", linkname="")
    result.update(changes)
    return result


def make_tar(entries, fmt=tarfile.USTAR_FORMAT):
    stream = io.BytesIO()
    with tarfile.open(fileobj=stream, mode="w", format=fmt) as archive:
        for spec in entries:
            item = tarfile.TarInfo(spec["name"])
            for key in ("type", "mode", "uid", "gid", "uname", "gname", "linkname"):
                setattr(item, key, spec[key])
            item.size = len(spec["data"])
            item.pax_headers = spec.get("pax_headers", {})
            archive.addfile(item, io.BytesIO(spec["data"]))
    return stream.getvalue()


def make_ar(members):
    raw = bytearray(b"!<arch>\n")
    for name, data in members:
        name = name.encode("ascii")
        assert len(name) <= 16
        header = (name.ljust(16) + b"0".ljust(12) + b"0".ljust(6) * 2
                  + b"100644".ljust(8) + str(len(data)).encode().ljust(10) + b"`\n")
        assert len(header) == 60
        raw.extend(header + data + (b"\n" if len(data) % 2 else b""))
    return bytes(raw)


def wrapper(version=b"2.0\n", control=b"", payload=b""):
    return [("debian-binary", version), ("control.tar", control), ("data.tar", payload)]


def image_for(scheme):
    install = ("@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib"
               if scheme == "roothide" else "@rpath/DYYY.dylib")
    return {"slices": [dict(arch=arch, uuid=uuid, install_name=install,
                            minimum_os="14.0.0", signature={"xml_entitlements": None},
                            load_targets=["/System/Library/Frameworks/Foundation.framework/Foundation",
                                          "/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib",
                                          "/usr/lib/libSystem.B.dylib"])
                       for arch, uuid in (("arm64", "11" * 16), ("arm64e", "22" * 16))]}


def placeholder(scheme, image=None):
    return PLACEHOLDER + json.dumps(image if image is not None else image_for(scheme), sort_keys=True).encode()


def reference_tar(raw):
    # Independent adapter only; production gate.tar_members still runs first.
    namespace = {"__name__": "synthetic_reference"}
    exec(PACKAGE_ADAPTER.replace("from macho_verify import verify_dual", ""), namespace)
    return namespace["tar_members"](raw)


class Fixture:
    def __init__(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dyyy29-unit-")
        self.root = Path(self.temp.name)
        self.repo = self.root / "SOURCE"
        self.source = self.repo / "debs/DYYY"
        self.source.mkdir(parents=True)
        self.manifest = self.root / "SYNTHETIC-SOURCE-INPUTS.json"
        self.doc = {"version": gate.VERSION, "files": {}}
        inputs = {"control": fields_bytes(CONTROL), "DYYY.plist": FILTER_BYTES}
        inputs.update({f"src/input-{i:03}.txt": f"synthetic input {i}\n".encode() for i in range(gate.SOURCE_COUNT - 2)})
        for name, raw in inputs.items():
            self.put(self.source / name, raw)
            self.bind(gate.SOURCE_PREFIX + name, raw)
        for name, text in (("macho_verify.py", MACHO_ADAPTER), ("verify_package.py", PACKAGE_ADAPTER)):
            raw = text.encode()
            self.put(self.repo / gate.LEGACY_DIR / name, raw)
            self.bind(gate.LEGACY_DIR + name, raw)
        self.save()
        self.deb = self.root / "fixture.deb"
        self.built = self.root / "DYYY.dylib"
        self.out = self.root / "OUT"

    @staticmethod
    def put(path, raw):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
        path.chmod(0o644)

    def bind(self, name, raw, mode=0o644):
        self.doc["files"][name] = {"sha256": digest(raw), "bytes": len(raw), "mode": mode}

    def save(self):
        self.manifest.write_text(json.dumps(self.doc, sort_keys=True), encoding="utf-8")

    @contextlib.contextmanager
    def active(self):
        # Never touch the real manifest or weaken count/owner/mode/path requirements.
        with mock.patch.object(gate, "MANIFEST_PATH", self.manifest), \
                mock.patch.object(gate, "FILTER_SHA256", digest(FILTER_BYTES)):
            yield

    def payload(self, scheme, image=None):
        stem = ("var/jb/" if scheme == "rootless" else "") + "Library/MobileSubstrate/DynamicLibraries/"
        names = {stem + "DYYY.dylib", stem + "DYYY.plist"}
        dirs = {str(parent) for name in names for parent in PurePosixPath(name).parents}
        return ([entry(name, type=tarfile.DIRTYPE, mode=0o755) for name in sorted(dirs)]
                + [entry(stem + "DYYY.dylib", placeholder(scheme, image), mode=0o755),
                   entry(stem + "DYYY.plist", FILTER_BYTES)])

    def package(self, scheme="rootless", controls=None, payload=None, meta=None, image=None, version=b"2.0\n"):
        fields = dict(CONTROL, Architecture="iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64",
                      **{"Installed-Size": "1"})
        if meta is not None:
            fields = meta
        if controls is None:
            controls = [entry(".", type=tarfile.DIRTYPE, mode=0o755), entry("control", fields_bytes(fields))]
        self.built.write_bytes(placeholder(scheme, image))
        self.deb.write_bytes(make_ar(wrapper(version, make_tar(controls),
                                             make_tar(self.payload(scheme, image) if payload is None else payload))))
        return self.deb

    def verify(self, scheme="rootless"):
        return gate.verify(self.deb, scheme, self.source, self.built)

    def argv(self, scheme="rootless"):
        return ["--deb", str(self.deb), "--scheme", scheme, "--source", str(self.source),
                "--built-dylib", str(self.built), "--output", str(self.out)]

    def snapshot(self):
        return {p.relative_to(self.root).as_posix(): (digest(p.read_bytes()), p.stat().st_mode & 0o7777)
                for p in self.root.rglob("*") if p.is_file()}


class FixtureCase(unittest.TestCase):
    def setUp(self):
        self.fx = Fixture()
        self.addCleanup(self.fx.temp.cleanup)
        self.enterContext(self.fx.active())

    def rejected(self, call, message):
        with self.assertRaisesRegex(ValueError, message):
            call()


class SafeNameTests(unittest.TestCase):
    def test_fixed_contract(self):
        self.assertEqual((gate.VERSION, gate.PACKAGE, gate.SOURCE_COUNT), ("41.1.38", "com.huami.dyyy", 89))
        self.assertEqual(gate.FILTER_SHA256, "87307ef833b4039be90b49f9198e8d2e93b417f6a5f315a8ac8d4689cc26c2b6")

    def test_normal_and_normalized_names(self):
        for raw, expected in (("a/b", "a/b"), ("./a//b/", "a/b"), ("a/./b", "a/b"),
                              (".", "."), ("./", "."), ("中文/文件", "中文/文件")):
            with self.subTest(raw=raw):
                self.assertEqual(gate.safe_name(raw), expected)

    def test_unsafe_names(self):
        names = ["", "/a", "//a", "..", "../a", "a/../b", "a/..", "a\\b", "C:\\a"]
        names += ["a" + chr(c) + "b" for c in list(range(32)) + [127]]
        for name in names:
            with self.subTest(name=repr(name)), self.assertRaisesRegex(ValueError, "unsafe tar path"):
                gate.safe_name(name)

    def test_duplicate_manifest_keys(self):
        with self.assertRaisesRegex(ValueError, "duplicate manifest key"):
            gate.unique_object([("x", 1), ("x", 2)])


class ArTests(unittest.TestCase):
    def test_supported_compression_names(self):
        for a in ("", ".gz", ".xz", ".bz2", ".lzma", ".zst"):
            for b in ("", ".gz", ".xz", ".bz2", ".lzma", ".zst"):
                members = [("debian-binary", b"2.0\n"), ("control.tar" + a, b"x"), ("data.tar" + b, b"yz")]
                with self.subTest(control=a, payload=b):
                    self.assertEqual(gate.ar_members(make_ar(members)), [p[0] for p in members])

    def test_optional_name_slash(self):
        self.assertEqual(gate.ar_members(make_ar([(name + "/", data) for name, data in wrapper()])),
                         [name for name, _ in wrapper()])

    def test_bad_headers(self):
        raw = make_ar(wrapper())
        cases = [b"", b"invalid\n", raw[:20], raw[:66] + b"xx" + raw[68:],
                 raw[:8] + b"\xff" + raw[9:], raw + b"X"]
        for value in cases:
            with self.subTest(size=len(value)), self.assertRaises(ValueError):
                gate.ar_members(value)

    def test_invalid_sizes(self):
        raw = make_ar(wrapper())
        for size in (b"-1", b"+4", b"1x", b"", b"1.0"):
            with self.subTest(size=size), self.assertRaisesRegex(ValueError, "invalid ar member size"):
                gate.ar_members(raw[:56] + size.ljust(10) + raw[66:])

    def test_truncated_payload_and_bad_padding(self):
        raw = make_ar(wrapper(payload=b"xyz"))
        for value in (raw[:-1], raw[:-1] + b"X", raw[:-3]):
            with self.subTest(size=len(value)), self.assertRaisesRegex(ValueError, "padding|truncated"):
                gate.ar_members(value)

    def test_embedded_debian_binary_version(self):
        for version in (b"2.1\n", b"2.0", b"2.0\n\x00", b"", b"1.0\n"):
            with self.subTest(version=version), self.assertRaisesRegex(ValueError, "members/version"):
                gate.ar_members(make_ar(wrapper(version=version)))

    def test_duplicate_extra_and_order(self):
        base = wrapper()
        for members in (base + [("extra", b"")], base[:2], [base[0], base[2], base[1]],
                        [base[1], base[0], base[2]], [base[0], base[1], base[1]],
                        [base[0], ("control.tar.zip", b""), base[2]],
                        [base[0], ("../control.tar", b""), base[2]]):
            with self.subTest(names=[m[0] for m in members]), self.assertRaises(ValueError):
                gate.ar_members(make_ar(members))


class TarTests(unittest.TestCase):
    def parse(self, entries, **kwargs):
        return gate.tar_members(make_tar(entries, **kwargs), types.SimpleNamespace(tar_members=reference_tar))

    def test_regular_directories_and_owner_names(self):
        result = self.parse([entry(".", type=tarfile.DIRTYPE, mode=0o755),
                             entry("a", b"hello", uname="mobile", gname="staff"),
                             entry("bin", b"placeholder", mode=0o755)])
        self.assertEqual(set(result), {".", "a", "bin"})
        self.assertEqual((result["a"]["uid"], result["a"]["gid"], result["a"]["data"]), (0, 0, b"hello"))

    def test_traversal_and_unsafe_paths(self):
        for name in ("../a", "a/../b", "/absolute", "a\\b", "a\nb"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "unsafe tar path"):
                self.parse([entry(name)])

    def test_normalized_duplicate_paths(self):
        for first, second in (("a", "./a"), ("a/b", "a//b"), ("a/b", "a/./b"), ("a", "a")):
            with self.subTest(names=(first, second)), self.assertRaisesRegex(ValueError, "duplicate tar path"):
                self.parse([entry(first), entry(second)])

    def test_links_devices_fifo_sparse(self):
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.CHRTYPE, tarfile.BLKTYPE,
                     tarfile.FIFOTYPE, tarfile.GNUTYPE_SPARSE):
            with self.subTest(kind=kind), self.assertRaisesRegex(ValueError, "link/device/sparse"):
                self.parse([entry("a", type=kind, linkname="target")])

    def test_numeric_owner_hard_rejection(self):
        for uid, gid in ((501, 0), (0, 501), (501, 501)):
            with self.subTest(uid=uid, gid=gid), self.assertRaisesRegex(ValueError, "numeric 0:0"):
                self.parse([entry("a", uid=uid, gid=gid)])

    def test_modes_and_directory_modes(self):
        for mode in (0, 0o600, 0o640, 0o777, 0o4755, 0o2755, 0o1755):
            with self.subTest(mode=oct(mode)), self.assertRaisesRegex(ValueError, "tar mode"):
                self.parse([entry("a", mode=mode)])
        with self.assertRaisesRegex(ValueError, "directory mode"):
            self.parse([entry("dir", type=tarfile.DIRTYPE)])

    def test_root_file_and_nonempty_directory(self):
        with self.assertRaisesRegex(ValueError, "root must be a directory"):
            self.parse([entry(".")])
        with self.assertRaisesRegex(ValueError, "member size"):
            self.parse([entry("dir", b"x", type=tarfile.DIRTYPE, mode=0o755)])

    def test_size_alignment_and_limit(self):
        legacy = types.SimpleNamespace(tar_members=reference_tar)
        with self.assertRaisesRegex(ValueError, "invalid tar size"):
            gate.tar_members(b"x" * 513, legacy)
        with mock.patch.object(gate, "MAX_TAR", 512), self.assertRaisesRegex(ValueError, "invalid tar size"):
            gate.tar_members(make_tar([]), legacy)

    def test_member_count_boundary(self):
        items = [entry(f"f{i}") for i in range(128)]
        self.assertEqual(len(self.parse(items)), 128)
        with self.assertRaisesRegex(ValueError, "too many tar members"):
            self.parse(items + [entry("overflow")])

    def test_nonzero_trailing_data(self):
        raw = make_tar([entry("a")]) + b"X" + b"\x00" * 511
        with self.assertRaisesRegex(ValueError, "nonzero data after tar end"):
            gate.tar_members(raw, types.SimpleNamespace(tar_members=reference_tar))

    def test_parser_disagreement(self):
        with self.assertRaisesRegex(ValueError, "path disagreement"):
            gate.tar_members(make_tar([entry("a")]), types.SimpleNamespace(tar_members=lambda raw: {}))

    def test_pax_effective_path_and_owner(self):
        for pax in ({"path": "../outside"}, {"uid": "501"}):
            with self.subTest(pax=pax), self.assertRaisesRegex(ValueError, "unsafe tar path|numeric 0:0"):
                self.parse([entry("a", pax_headers=pax)], fmt=tarfile.PAX_FORMAT)


class UuidTests(unittest.TestCase):
    U1 = "01234567-89AB-CDEF-0123-456789ABCDEF"
    U2 = "FEDCBA98-7654-3210-FEDC-BA9876543210"

    def lines(self, arch1="arm64", arch2="arm64e"):
        return f"UUID: {self.U1} ({arch1}) /tmp/DYYY\nUUID: {self.U2} ({arch2}) /tmp/path with spaces\n"

    def test_dual_uuid_case_and_whitespace(self):
        self.assertEqual(gate.uuid_pairs("\n  " + self.lines() + "\n"),
                         {("arm64", self.U1.replace("-", "").lower()),
                          ("arm64e", self.U2.replace("-", "").lower())})

    def test_same_uuid_across_distinct_architectures(self):
        text = self.lines().replace(self.U2, self.U1)
        self.assertEqual(len(gate.uuid_pairs(text)), 2)

    def test_count_and_duplicate_record(self):
        line = self.lines().splitlines()[0] + "\n"
        for text in ("", line, line * 2, self.lines() + line):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "exactly two unique"):
                gate.uuid_pairs(text)

    def test_malformed_and_foreign_architecture(self):
        for text in (self.lines("x86_64"), self.lines().replace("UUID:", "uuid:", 1),
                     self.lines().replace(self.U1, "not-a-uuid"),
                     self.lines().replace("/tmp/DYYY", ""), self.lines() + "warning\n"):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "unexpected dwarfdump"):
                gate.uuid_pairs(text)

    def test_parser_alone_does_not_enforce_one_record_per_arch(self):
        # Characterization, NOT an assertion that this constitutes a valid dual dSYM.
        # collect_dsym must compare the full set to verified dylib slices separately.
        self.assertEqual({arch for arch, _ in gate.uuid_pairs(self.lines("arm64", "arm64"))}, {"arm64"})


class OutputPathTests(FixtureCase):
    def test_absent_and_empty_are_not_created_or_changed(self):
        self.assertEqual(gate.output_path(self.fx.out, self.fx.source), self.fx.out.resolve())
        self.assertFalse(self.fx.out.exists())
        self.fx.out.mkdir()
        self.assertEqual(gate.output_path(self.fx.out, self.fx.source), self.fx.out.resolve())
        self.assertEqual(list(self.fx.out.iterdir()), [])

    def test_source_and_repository_descendants(self):
        for path in (self.fx.repo, self.fx.source, self.fx.repo / "OUT", self.fx.source / "OUT"):
            with self.subTest(path=path):
                self.rejected(lambda: gate.output_path(path, self.fx.source), "outside source repository")

    def test_existing_file_and_stale_pass(self):
        self.fx.out.write_bytes(b"not a directory")
        self.rejected(lambda: gate.output_path(self.fx.out, self.fx.source), "absent or empty")
        self.fx.out.unlink()
        self.fx.out.mkdir()
        (self.fx.out / "PACKAGE-VERIFY.json").write_text('{"status":"PASS"}')
        self.rejected(lambda: gate.output_path(self.fx.out, self.fx.source), "no stale PASS")

    def test_output_symlink_and_dangling_symlink(self):
        for target in (self.fx.repo, self.fx.root / "missing"):
            with self.subTest(target=target):
                self.fx.out.symlink_to(target)
                try:
                    self.rejected(lambda: gate.output_path(self.fx.out, self.fx.source), "not be a symlink")
                finally:
                    self.fx.out.unlink()

    def test_symlink_parent_cannot_hide_repository_path(self):
        link = self.fx.root / "alias"
        link.symlink_to(self.fx.repo, target_is_directory=True)
        self.rejected(lambda: gate.output_path(link / "OUT", self.fx.source), "outside source repository")

    def test_resolved_dotdot_and_nonprefix_sibling(self):
        self.rejected(lambda: gate.output_path(self.fx.out / "../SOURCE/OUT", self.fx.source), "outside source repository")
        sibling = self.fx.root / "SOURCE-copy/OUT"
        self.assertEqual(gate.output_path(sibling, self.fx.source), sibling.resolve())


class SourceTests(FixtureCase):
    def test_91_file_binding_and_readonly_import(self):
        before = self.fx.snapshot()
        old_flag = sys.dont_write_bytecode
        sentinel = types.ModuleType("existing_macho_verify")
        with mock.patch.dict(sys.modules, {"macho_verify": sentinel}):
            binding, legacy = gate.verify_source(self.fx.source)
            self.assertIs(sys.modules["macho_verify"], sentinel)
        self.assertEqual(sys.dont_write_bytecode, old_flag)
        self.assertEqual(binding["source_files"], 89)
        self.assertEqual(len(binding["source_sha256"]), 89)
        self.assertEqual(binding["source_manifest"]["sha256"], digest(self.fx.manifest.read_bytes()))
        self.assertEqual(set(binding["source_manifest"]["legacy_verifier_sha256"]), {"macho_verify.py", "verify_package.py"})
        self.assertEqual(legacy.fields(fields_bytes(CONTROL)), CONTROL)
        self.assertEqual(self.fx.snapshot(), before)
        self.assertFalse(list(self.fx.root.rglob("__pycache__")))

    def test_import_restores_previously_absent_module(self):
        previous = sys.modules.pop("macho_verify", None)
        try:
            gate.verify_source(self.fx.source)
            self.assertNotIn("macho_verify", sys.modules)
        finally:
            if previous is not None:
                sys.modules["macho_verify"] = previous

    def test_generated_dirs_are_excluded_only_at_source_top(self):
        for name in (".theos", "packages"):
            self.fx.put(self.fx.source / name / "not-an-input", b"generated")
        self.assertEqual(gate.verify_source(self.fx.source)[0]["source_files"], 89)
        self.fx.put(self.fx.source / "src/.theos/extra", b"not excluded")
        self.rejected(lambda: gate.verify_source(self.fx.source), "file set differs")

    def test_wrong_source_path_and_symlink(self):
        wrong = self.fx.root / "DYYY"
        wrong.mkdir()
        self.rejected(lambda: gate.verify_source(wrong), "SOURCE/debs/DYYY")
        alias = self.fx.root / "alias"
        alias.symlink_to(self.fx.source, target_is_directory=True)
        self.rejected(lambda: gate.verify_source(alias), "invalid source directory")
        self.rejected(lambda: gate.verify_source(self.fx.root / "missing"), "invalid source directory")

    def test_source_content_and_size_change(self):
        path = self.fx.source / "src/input-000.txt"
        raw = path.read_bytes()
        for changed in (b"X" + raw[1:], raw + b"extra"):
            with self.subTest(length=len(changed)):
                path.write_bytes(changed)
                self.rejected(lambda: gate.verify_source(self.fx.source), "source hash/size differs")

    def test_source_mode_change(self):
        (self.fx.source / "control").chmod(0o755)
        self.rejected(lambda: gate.verify_source(self.fx.source), "source mode differs")

    def test_missing_and_additional_source_file(self):
        path = self.fx.source / "src/input-000.txt"
        path.unlink()
        self.rejected(lambda: gate.verify_source(self.fx.source), "file set differs")
        self.fx.put(path, b"synthetic input 0\n")
        self.fx.put(self.fx.source / "unexpected", b"extra")
        self.rejected(lambda: gate.verify_source(self.fx.source), "file set differs")

    def test_source_file_link(self):
        path = self.fx.source / "src/input-000.txt"
        path.unlink()
        path.symlink_to(self.fx.source / "control")
        self.rejected(lambda: gate.verify_source(self.fx.source), "source non-regular file")

    def test_source_directory_link_including_generated_name(self):
        for name in ("linked", ".theos", "packages"):
            with self.subTest(name=name):
                path = self.fx.source / name
                path.symlink_to(self.fx.root, target_is_directory=True)
                try:
                    self.rejected(lambda: gate.verify_source(self.fx.source), "source directory link")
                finally:
                    path.unlink()

    def test_source_fifo(self):
        os.mkfifo(self.fx.source / "extra-fifo")
        self.rejected(lambda: gate.verify_source(self.fx.source), "source non-regular file")

    def test_manifest_version_and_count(self):
        self.fx.doc["version"] = "41.1.28"
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "wrong source manifest version")
        self.fx.doc["version"] = gate.VERSION
        key = gate.SOURCE_PREFIX + "src/input-000.txt"
        old = self.fx.doc["files"].pop(key)
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "exactly 89")
        self.fx.doc["files"][key] = old
        self.fx.doc["files"][gate.SOURCE_PREFIX + "extra"] = old
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "exactly 89")

    def test_manifest_duplicate_json_key(self):
        raw = self.fx.manifest.read_text()
        self.fx.manifest.write_text('{"version":"41.1.38",' + raw[1:])
        self.rejected(lambda: gate.verify_source(self.fx.source), "duplicate manifest key: version")

    def test_manifest_noncanonical_and_escaping_paths(self):
        key = gate.SOURCE_PREFIX + "src/input-000.txt"
        record = self.fx.doc["files"].pop(key)
        for name in ("./src/input-000.txt", "src//input-000.txt", "../outside", "/outside", "."):
            replacement = gate.SOURCE_PREFIX + name
            with self.subTest(name=name):
                self.fx.doc["files"][replacement] = record
                self.fx.save()
                self.rejected(lambda: gate.verify_source(self.fx.source), "unsafe .*path")
                del self.fx.doc["files"][replacement]

    def test_manifest_size_is_bound_even_when_hash_matches(self):
        self.fx.doc["files"][gate.SOURCE_PREFIX + "control"]["bytes"] += 1
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "source hash/size differs")

    def test_filter_anchor_not_just_manifest_hash(self):
        path = self.fx.source / "DYYY.plist"
        raw = plistlib.dumps({"Filter": {"Bundles": ["wrong.bundle"]}})
        path.write_bytes(raw)
        self.fx.bind(gate.SOURCE_PREFIX + "DYYY.plist", raw)
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "filter source differs")

    def test_legacy_parser_hash_and_required_entry(self):
        key = gate.LEGACY_DIR + "macho_verify.py"
        path = self.fx.repo / key
        raw = path.read_bytes()
        path.write_bytes(raw + b"\n# changed\n")
        self.rejected(lambda: gate.verify_source(self.fx.source), "legacy parser differs")
        path.write_bytes(raw)
        del self.fx.doc["files"][key]
        self.fx.save()
        self.rejected(lambda: gate.verify_source(self.fx.source), "legacy parser missing")

    def test_manifest_link_and_legacy_link(self):
        copy_path = self.fx.root / "copy.json"
        copy_path.write_bytes(self.fx.manifest.read_bytes())
        self.fx.manifest.unlink()
        self.fx.manifest.symlink_to(copy_path)
        self.rejected(lambda: gate.verify_source(self.fx.source), "not a regular input file")
        self.fx.manifest.unlink()
        self.fx.manifest.write_bytes(copy_path.read_bytes())
        path = self.fx.repo / gate.LEGACY_DIR / "macho_verify.py"
        path.unlink()
        path.symlink_to(copy_path)
        self.rejected(lambda: gate.verify_source(self.fx.source), "not a regular input file")


class VerifyTests(FixtureCase):
    def assert_good(self, scheme):
        self.fx.package(scheme)
        before = self.fx.snapshot()
        report, library, filtering = self.fx.verify(scheme)
        self.assertEqual((report["status"], report["scheme"], report["source_files"]), ("PASS", scheme, 89))
        self.assertEqual(report["verification_scope"], "HOST_STATIC_ONLY")
        self.assertFalse(report["runtime_verified"])
        self.assertFalse(report["product_files_modified"])
        self.assertEqual(len(report["payload_files"]), 2)
        self.assertEqual(report["control_files"], ["control"])
        self.assertEqual(report["maintainer_scripts"], [])
        self.assertTrue(all(report["maintainer_scripts_absent"].values()))
        self.assertEqual(report["numeric_owner_warning"], [])
        self.assertEqual(report["numeric_owner_state"], "VERIFIED_ALL_CONTROL_AND_PAYLOAD_0_0")
        self.assertEqual(report["dsym_state"], "NOT_REQUESTED_NOT_VERIFIED")
        self.assertEqual(library, self.fx.built.read_bytes())
        self.assertEqual(filtering, FILTER_BYTES)
        self.assertTrue(library.startswith(PLACEHOLDER))
        self.assertEqual(self.fx.snapshot(), before)

    def test_rootless_normal(self):
        self.assert_good("rootless")

    def test_roothide_normal(self):
        self.assert_good("roothide")

    def test_unknown_scheme(self):
        self.rejected(lambda: self.fx.verify("other"), "unknown scheme")

    def test_modified_source_rejected_before_external_tools(self):
        self.fx.package()
        (self.fx.source / "control").write_bytes(b"changed")
        with mock.patch.object(gate, "command", side_effect=AssertionError("must not run")):
            self.rejected(self.fx.verify, "source hash/size differs")

    def test_bad_embedded_debian_binary_precedes_decompression(self):
        self.fx.package(version=b"2.1\n")
        with mock.patch.object(gate, "command", side_effect=AssertionError("must not run")):
            self.rejected(self.fx.verify, "members/version")

    def test_control_and_payload_nonroot_owner(self):
        for scheme in ("rootless", "roothide"):
            for where in ("control", "payload"):
                for field in ("uid", "gid"):
                    with self.subTest(scheme=scheme, where=where, field=field):
                        controls = [entry("control", fields_bytes(dict(CONTROL, Architecture=(
                            "iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64"),
                            **{"Installed-Size": "1"})))]
                        payload = self.fx.payload(scheme)
                        (controls[0] if where == "control" else payload[-1])[field] = 501
                        self.fx.package(scheme, controls=controls, payload=payload)
                        self.rejected(lambda: self.fx.verify(scheme), "numeric 0:0")

    def test_control_and_file_modes(self):
        for which, mode, message in (("control", 0o755, "control mode"),
                                     ("DYYY.dylib", 0o644, "dylib/filter modes"),
                                     ("DYYY.plist", 0o755, "dylib/filter modes")):
            with self.subTest(which=which):
                self.fx.package()
                if which == "control":
                    meta = dict(CONTROL, **{"Installed-Size": "1"})
                    self.fx.package(controls=[entry("control", fields_bytes(meta), mode=mode)])
                else:
                    payload = self.fx.payload("rootless")
                    next(p for p in payload if p["name"].endswith(which))["mode"] = mode
                    self.fx.package(payload=payload)
                self.rejected(self.fx.verify, message)

    def test_wrong_package_version_and_architecture(self):
        for scheme in ("rootless", "roothide"):
            for key, value in (("Package", "com.invalid"), ("Version", "41.1.28"), ("Architecture", "iphoneos-arm")):
                with self.subTest(scheme=scheme, key=key):
                    meta = dict(CONTROL, Architecture="iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64",
                                **{"Installed-Size": "1"})
                    meta[key] = value
                    self.fx.package(scheme, meta=meta)
                    self.rejected(lambda: self.fx.verify(scheme), "wrong package/version/architecture")

    def test_rebound_source_control_version_still_rejected(self):
        raw = fields_bytes(dict(CONTROL, Version="41.1.28"))
        (self.fx.source / "control").write_bytes(raw)
        self.fx.bind(gate.SOURCE_PREFIX + "control", raw)
        self.fx.save()
        self.fx.package()
        self.rejected(self.fx.verify, "source version/package differs")

    def test_control_metadata_set_size_and_source_match(self):
        base = dict(CONTROL, **{"Installed-Size": "1"})
        cases = [(dict(base, Name="changed"), "source control differs")]
        for value in ("-1", "1 KiB", "1.0", ""):
            cases.append((dict(base, **{"Installed-Size": value}), "invalid Installed-Size"))
        missing = dict(CONTROL)
        cases.extend(((missing, "unexpected package metadata"),
                      (dict(base, Extra="x"), "unexpected package metadata")))
        for meta, message in cases:
            with self.subTest(meta=meta):
                self.fx.package(meta=meta)
                self.rejected(self.fx.verify, message)

    def test_every_maintainer_script_and_extra_control_directory(self):
        control = entry("control", fields_bytes(dict(CONTROL, **{"Installed-Size": "1"})))
        for name in ("preinst", "postinst", "prerm", "postrm", "config", "triggers", "md5sums"):
            with self.subTest(name=name):
                self.fx.package(controls=[control, entry(name, b"not executed", mode=0o755)])
                self.rejected(self.fx.verify, "unexpected maintainer script/metadata")
        self.fx.package(controls=[control, entry("extra", type=tarfile.DIRTYPE, mode=0o755)])
        self.rejected(self.fx.verify, "unexpected control directory")

    def test_payload_extra_missing_wrong_scheme(self):
        for scheme in ("rootless", "roothide"):
            base = self.fx.payload(scheme)
            cases = [base + [entry("extra", b"extra")], base[:-1],
                     self.fx.payload("roothide" if scheme == "rootless" else "rootless")]
            for payload in cases:
                with self.subTest(scheme=scheme, names=[p["name"] for p in payload]):
                    self.fx.package(scheme, payload=payload)
                    self.rejected(lambda: self.fx.verify(scheme), "unexpected package payload")

    def test_payload_missing_and_extra_directories(self):
        base = self.fx.payload("rootless")
        for payload in ([p for p in base if p["name"] != "."],
                        base + [entry("extra", type=tarfile.DIRTYPE, mode=0o755)]):
            with self.subTest(names=[p["name"] for p in payload]):
                self.fx.package(payload=payload)
                self.rejected(self.fx.verify, "unexpected/missing package directories")

    def test_payload_filter_semantics_and_equivalent_serialization(self):
        payload = self.fx.payload("rootless")
        payload[-1]["data"] = plistlib.dumps({"Filter": {"Bundles": ["wrong"]}})
        self.fx.package(payload=payload)
        self.rejected(self.fx.verify, "filter meaning")
        payload[-1]["data"] = plistlib.dumps(gate.FILTER, fmt=plistlib.FMT_BINARY)
        self.fx.package(payload=payload)
        self.assertEqual(self.fx.verify()[0]["status"], "PASS")

    def test_built_dylib_mismatch_symlink_and_limit(self):
        self.fx.package()
        self.fx.built.write_bytes(b"different placeholder")
        self.rejected(self.fx.verify, "built-dylib != DEB payload")
        self.fx.built.unlink()
        self.fx.built.symlink_to(self.fx.deb)
        self.rejected(self.fx.verify, "not a regular input file")
        self.fx.built.unlink()
        self.fx.package()
        with mock.patch.object(gate, "MAX_DEB", self.fx.deb.stat().st_size - 1):
            self.rejected(self.fx.verify, "input exceeds size limit")

    def test_image_policy_using_json_not_machine_code(self):
        for scheme in ("rootless", "roothide"):
            cases = [("install_name", "@rpath/wrong.dylib", "install name"),
                     ("minimum_os", "15.0.0", "deployment minimum"),
                     ("signature", {"xml_entitlements": {}}, "unexpected entitlements"),
                     ("load_targets", ["/var/jb/usr/lib/evil.dylib"], "dependency target")]
            for key, value, message in cases:
                with self.subTest(scheme=scheme, key=key):
                    image = image_for(scheme)
                    image["slices"][1][key] = value
                    self.fx.package(scheme, image=image)
                    self.rejected(lambda: self.fx.verify(scheme), message)


class CliOutputTests(FixtureCase):
    def invoke(self, extra=(), scheme="rootless"):
        stdout, stderr = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            rc = gate.main(self.fx.argv(scheme) + list(extra))
        return rc, stdout.getvalue(), stderr.getvalue()

    def test_required_cli_options_and_scheme_choice(self):
        options = self.fx.argv()
        for flag in ("--deb", "--scheme", "--source", "--built-dylib", "--output"):
            argv = list(options)
            at = argv.index(flag)
            del argv[at:at + 2]
            with self.subTest(flag=flag), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as raised:
                    gate.main(argv)
                self.assertEqual(raised.exception.code, 2)
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as raised:
            gate.main(self.fx.argv("invalid"))
        self.assertEqual(raised.exception.code, 2)

    def check_sums(self):
        lines = (self.fx.out / "SHA256SUMS").read_text().splitlines()
        names = set()
        for line in lines:
            checksum, name = line.split("  ", 1)
            self.assertEqual(digest((self.fx.out / name).read_bytes()), checksum)
            names.add(name)
        self.assertEqual(names, {p.name for p in self.fx.out.iterdir()} - {"SHA256SUMS"})
        self.assertTrue(all((p.stat().st_mode & 0o7777) == (0o755 if p.name == "DYYY.dylib" else 0o644)
                            for p in self.fx.out.iterdir()))
        return json.loads((self.fx.out / "PACKAGE-VERIFY.json").read_text())

    def test_cli_rootless_report_only(self):
        self.fx.package()
        before = self.fx.snapshot()
        rc, stdout, stderr = self.invoke()
        self.assertEqual((rc, stderr), (0, ""))
        self.assertIn("PACKAGE_STATIC_PASS rootless", stdout)
        self.assertEqual({p.name for p in self.fx.out.iterdir()}, {"PACKAGE-VERIFY.json", "SHA256SUMS"})
        self.assertEqual(self.check_sums()["collected_files"], [])
        self.assertEqual({k: v for k, v in self.fx.snapshot().items() if not k.startswith("OUT/")}, before)

    def test_cli_roothide_collect_exact_files(self):
        self.fx.package("roothide")
        rc, stdout, stderr = self.invoke(["--collect"], "roothide")
        self.assertEqual((rc, stderr), (0, ""))
        self.assertIn("PACKAGE_STATIC_PASS roothide", stdout)
        report = self.check_sums()
        self.assertEqual(set(report["collected_files"]), {"fixture.deb", "DYYY.dylib", "DYYY.plist"})
        self.assertEqual({p.name for p in self.fx.out.iterdir()},
                         {"fixture.deb", "DYYY.dylib", "DYYY.plist", "PACKAGE-VERIFY.json", "SHA256SUMS"})
        self.assertEqual((self.fx.out / "fixture.deb").read_bytes(), self.fx.deb.read_bytes())
        self.assertEqual((self.fx.out / "DYYY.dylib").read_bytes(), self.fx.built.read_bytes())
        self.assertEqual((self.fx.out / "DYYY.plist").read_bytes(), FILTER_BYTES)

    def test_cli_failure_does_not_publish_pass(self):
        self.fx.package(version=b"wrong\n")
        rc, stdout, stderr = self.invoke(["--collect"])
        self.assertEqual((rc, stdout), (1, ""))
        self.assertIn("PACKAGE_VERIFY_FAIL:", stderr)
        self.assertFalse(self.fx.out.exists())
        self.assertFalse(list(self.fx.root.glob(".dyyy29-output-*")))

    def test_stale_output_fails_before_verification(self):
        self.fx.out.mkdir()
        path = self.fx.out / "PACKAGE-VERIFY.json"
        path.write_bytes(b"previous result must not be replaced")
        with mock.patch.object(gate, "verify", side_effect=AssertionError("must not verify stale output")):
            rc, stdout, stderr = self.invoke()
        self.assertEqual((rc, stdout), (1, ""))
        self.assertIn("no stale PASS", stderr)
        self.assertEqual(path.read_bytes(), b"previous result must not be replaced")

    def test_optional_dsym_invalid_bundle_is_atomic_failure(self):
        self.fx.package()
        rc, stdout, stderr = self.invoke(["--collect", "--dsym", str(self.fx.root / "missing.dSYM")])
        self.assertEqual((rc, stdout), (1, ""))
        self.assertIn("invalid dSYM bundle", stderr)
        self.assertFalse(self.fx.out.exists())
        self.assertFalse(list(self.fx.root.glob(".dyyy29-output-*")))

    def test_changed_deb_rejected_during_collect(self):
        self.fx.package()
        result, library, filtering = self.fx.verify()
        self.fx.deb.write_bytes(self.fx.deb.read_bytes() + b"changed")
        self.rejected(lambda: gate.write_output(self.fx.out, self.fx.source, self.fx.deb,
                                                result, library, filtering, collect=True),
                      "DEB changed since verification")
        self.assertFalse(self.fx.out.exists())
        self.assertFalse(list(self.fx.root.glob(".dyyy29-output-*")))

    def test_reserved_deb_basename_rejected_during_collect(self):
        self.fx.package()
        result, library, filtering = self.fx.verify()
        collision = self.fx.root / "PACKAGE-VERIFY.json"
        collision.write_bytes(self.fx.deb.read_bytes())
        self.rejected(lambda: gate.write_output(self.fx.out, self.fx.source, collision,
                                                result, library, filtering, collect=True),
                      "unsafe/colliding DEB basename")
        self.assertFalse(self.fx.out.exists())


if __name__ == "__main__":
    if not shutil.which("dpkg-deb"):
        raise SystemExit("dpkg-deb is required for real extraction of synthetic DEBs; no silent skips")
    unittest.main(testRunner=unittest.TextTestRunner(stream=sys.stdout, verbosity=2))
