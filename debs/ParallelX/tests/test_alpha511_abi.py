"""Pinned alpha511 Objective-C metadata checks; not runtime/UIKit acceptance."""
import hashlib
import struct
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN = ROOT / "vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib"
EXPECTED_SHA = "743ab3f07cbb03f4797859eaae4e9d061aa9dabbe9b5b55e83490b812f6e5019"


class MachO:
    def __init__(self, path):
        self.data = Path(path).read_bytes()
        self.segments = []
        self.sections = {}
        self.ncmds, _ = struct.unpack_from("<II", self.data, 16)
        pos = 32
        for _ in range(self.ncmds):
            cmd, size = struct.unpack_from("<II", self.data, pos)
            if cmd == 0x19:
                name = self.data[pos + 8:pos + 24].split(b"\0", 1)[0].decode()
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4Q", self.data, pos + 24)
                self.segments.append((vmaddr, vmsize, fileoff, filesize))
                nsects = struct.unpack_from("<I", self.data, pos + 64)[0]
                for index in range(nsects):
                    off = pos + 72 + index * 80
                    sect = self.data[off:off + 16].split(b"\0", 1)[0].decode()
                    addr, length, file_offset = struct.unpack_from("<QQI", self.data, off + 32)
                    self.sections[(name, sect)] = (addr, length, file_offset)
            pos += size

    def offset(self, address):
        for vmaddr, _vmsize, fileoff, filesize in self.segments:
            if vmaddr <= address < vmaddr + filesize:
                return address - vmaddr + fileoff
        raise ValueError(f"non-file-backed address {address:#x}")

    def u32(self, address):
        return struct.unpack_from("<I", self.data, self.offset(address))[0]

    def ptr(self, address):
        return struct.unpack_from("<Q", self.data, self.offset(address))[0] & 0xFFFFFFFF

    def rel(self, address):
        displacement = struct.unpack_from("<i", self.data, self.offset(address))[0]
        return address + displacement

    def string(self, address):
        pos = self.offset(address)
        return self.data[pos:self.data.index(b"\0", pos)].decode("utf-8", errors="replace")

    def class_name(self, cls):
        ro = self.ptr(cls + 32) & ~7
        return self.string(self.ptr(ro + 24))

    def classes(self):
        address, size, _ = self.sections[("__DATA_CONST", "__objc_classlist")]
        return {self.class_name(self.ptr(pos)): self.ptr(pos)
                for pos in range(address, address + size, 8)}

    def methods(self, cls, class_methods=False):
        if class_methods:
            cls = self.ptr(cls)  # metaclass contains class methods
        ro = self.ptr(cls + 32) & ~7
        method_field = ro + 32
        # class_ro_t stores an authenticated pointer on arm64e. Strip it as a
        # data pointer in this static parser; method entries themselves are
        # still decoded relative to the method list.
        table = self.ptr(method_field)
        if not table:
            return {}
        flags, count = self.u32(table), self.u32(table + 4)
        if count > 500:
            raise ValueError("implausible method count")
        relative = bool(flags & 0x80000000)
        found = {}
        for index in range(count):
            entry = table + 8 + index * (12 if relative else 24)
            if relative:
                selref = self.rel(entry)
                selector = self.string(self.ptr(selref))
                types = self.string(self.rel(entry + 4))
            else:
                selector = self.string(self.ptr(entry))
                types = self.string(self.ptr(entry + 8))
            found[selector] = types
        return found


class Alpha511ABI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.image = MachO(MAIN)
        cls.classes = cls.image.classes()

    def test_original_image_is_exact_user_supplied_alpha511(self):
        self.assertEqual(hashlib.sha256(self.image.data).hexdigest(), EXPECTED_SHA)
        self.assertEqual(len(self.classes), 20)

    def test_external_open_remains_class_method_with_two_object_arguments(self):
        methods = self.image.methods(self.classes["PXPanelEntry"], class_methods=True)
        self.assertEqual(methods.get("externalOpenApplication:source:"), "v32@0:8@16@24")
        self.assertNotIn("externalOpenApplication:source:",
                         self.image.methods(self.classes["PXPanelEntry"]))
        self.assertNotIn("externalOpenApplication:", methods)

    def test_alpha511_launch_view_selector_replaces_launch_image_selector(self):
        methods = self.image.methods(self.classes["PXSceneBridge"])
        self.assertEqual(methods.get("launchViewForApplication:size:"), "@40@0:8@16{CGSize=dd}24")
        self.assertNotIn("launchImageForApplication:size:", methods)

    def test_native_open_and_source_size_signatures_are_unchanged(self):
        methods = self.image.methods(self.classes["PXSceneBridge"])
        self.assertEqual(methods.get("openApplication:inView:keyboardOverlay:completion:"),
                         "v48@0:8@16@24@32@?40")
        self.assertEqual(methods.get("setSourceSize:"), "v32@0:8{CGSize=dd}16")
        self.assertEqual(methods.get("hostedSourceSize"), "{CGSize=dd}16@0:8")

    def test_switcher_cleanup_and_configured_actions_keep_their_owners(self):
        panel = self.image.methods(self.classes["PXPanelEntry"], class_methods=True)
        scene = self.image.methods(self.classes["PXSceneBridge"])
        self.assertEqual(panel.get("switcherRemovedApplication:"), "v24@0:8@16")
        self.assertEqual(panel.get("closeSplitAfterExcludedURLFromSource:"), "v24@0:8@16")
        self.assertEqual(scene.get("performConfiguredAction:"), "B24@0:8@16")
        self.assertEqual(scene.get("performConfiguredAction:fromSearchFavorites:"), "B28@0:8@16B24")
        self.assertNotIn("switcherRemovedApplication:", scene)

    def test_window_drag_resize_and_dock_restore_methods_remain_present(self):
        panel = self.image.methods(self.classes["PXPanelEntry"])
        for selector in ("moveHost:", "resizeHost:", "dockTapped:", "bottomHeld:"):
            self.assertEqual(panel.get(selector), "v24@0:8@16", selector)
        self.assertEqual(panel.get("bottomDoubleTapped"), "v16@0:8")
        coordinators = [addr for name, addr in self.classes.items() if name.endswith("PXDockCoordinator")]
        self.assertEqual(len(coordinators), 1)
        self.assertEqual(self.image.methods(coordinators[0]).get("restoreDockTapped:"), "v24@0:8@16")

    def test_both_diagnostic_writers_match_the_package(self):
        import re
        version = (ROOT / 'control').read_text().split('Version: ')[1].splitlines()[0]
        self.assertEqual(version, '0.1.0~alpha511+clone0.133')
        for filename in ('PXWindowMemoryStore.m', 'PXCloneLaunch.m'):
            writer = (ROOT / 'Common' / filename).read_text()
            self.assertEqual(re.findall(r'@"build"\s*:\s*@"(clone[0-9.]+)"', writer),
                             [version.split('+')[-1]], filename)

    def test_alpha511_input_observer_abi_and_new_warm_back_selector(self):
        scene=self.image.methods(self.classes["PXSceneBridge"])
        self.assertEqual(scene.get("setHostedInteractionEnabled:"), "v20@0:8B16")
        self.assertEqual(scene.get("foregroundScene:"), "B24@0:8@16")
        self.assertEqual(scene.get("scene:didUpdateClientSettingsWithDiff:oldClientSettings:transitionContext:"),
                         "v48@0:8@16@24@32@40")
        panel=self.image.methods(self.classes["PXSceneBridge"], class_methods=True)
        self.assertEqual(panel.get("warmBackForBundleID:"), "v24@0:8@16")
        self.assertEqual(panel.get("performBackForBundleID:completion:"), "v32@0:8@16@?24")
        self.assertNotIn("performBackForBundleID:completion:", self.image.methods(self.classes["PXSceneBridge"]))


        source = "\n".join(p.read_text() for p in
                          [ROOT / "Tweak.xm", *(ROOT / "Common").glob("*.m")])
        self.assertIn('externalOpenApplication:source:', source)
        self.assertNotIn("launchImageForApplication:size:", source)
        self.assertNotIn("launchViewForApplication:size:", source)
        self.assertIn('NSSelectorFromString(@"hostedSourceSize")', source)


if __name__ == "__main__":
    unittest.main(verbosity=2)
