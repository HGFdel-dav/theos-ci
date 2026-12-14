#!/usr/bin/env python3
"""Test dSYM path discovery without Xcode or fabricated Mach-O binaries."""
from pathlib import Path
import sys,tempfile,unittest
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from inspect_build import matching_dsyms

class DsymDiscoveryTests(unittest.TestCase):
    def test_preferences_dsym_in_shared_theos_obj_tree_is_found(self):
        with tempfile.TemporaryDirectory(prefix='dsym-shared-root-') as td:
            root=Path(td);binary='LocalSystemKeyboardUnifierPrefs'; ident='A1B2-C3D4'
            shared_obj=root/'plugin'/'.theos'/'obj'
            dsym=(shared_obj/'arm64e'/f'{binary}.bundle'/f'{binary}.unsigned.dSYM')
            dsym.mkdir(parents=True);(dsym/'fixture.uuid').write_text(ident)
            wrong=(root/'plugin'/binary/'.theos'/'obj')
            wrong.mkdir(parents=True)
            got=matching_dsyms([shared_obj,wrong],binary,ident,lambda p:(p/'fixture.uuid').read_text())
            self.assertEqual(got,[dsym])

    def test_uuid_mismatch_is_not_accepted(self):
        with tempfile.TemporaryDirectory(prefix='dsym-uuid-mismatch-') as td:
            root=Path(td);binary='LocalSystemKeyboardUnifierPrefs'
            dsym=root/f'{binary}.dSYM';dsym.mkdir();(dsym/'fixture.uuid').write_text('wrong')
            got=matching_dsyms(root,binary,'expected',lambda p:(p/'fixture.uuid').read_text())
            self.assertEqual(got,[])

    def test_unrelated_image_name_is_not_accepted(self):
        with tempfile.TemporaryDirectory(prefix='dsym-name-mismatch-') as td:
            root=Path(td);dsym=root/'AnotherPrefs.dSYM';dsym.mkdir()
            got=matching_dsyms(root,'LocalSystemKeyboardUnifierPrefs','same',lambda p:'same')
            self.assertEqual(got,[])

    def test_preferences_subproject_fallback_root_is_supported(self):
        with tempfile.TemporaryDirectory(prefix='dsym-subproject-fallback-') as td:
            root=Path(td);binary='LocalSystemKeyboardUnifierPrefs';ident='fallback-id'
            shared_obj=root/'plugin'/'.theos'/'obj'
            fallback=root/'plugin'/binary/'.theos'/'obj'
            dsym=fallback/'arm64e'/f'{binary}.bundle'/f'{binary}.dSYM'
            dsym.mkdir(parents=True);(dsym/'fixture.uuid').write_text(ident)
            got=matching_dsyms([shared_obj,fallback],binary,ident,lambda p:(p/'fixture.uuid').read_text())
            self.assertEqual(got,[dsym])

    def test_duplicate_uuid_matches_remain_ambiguous(self):
        with tempfile.TemporaryDirectory(prefix='dsym-duplicate-') as td:
            root=Path(td);binary='LocalSystemKeyboardUnifierPrefs'
            shared=root/'plugin'/'.theos'/'obj'
            fallback=root/'plugin'/binary/'.theos'/'obj'
            paths=[shared/f'arm64e/{binary}.dSYM',fallback/f'arm64e/{binary}.unsigned.dSYM']
            for p in paths:p.mkdir(parents=True)
            got=matching_dsyms([shared,fallback],binary,'same',lambda p:'same')
            self.assertEqual(set(got),set(paths));self.assertEqual(len(got),2)

    def test_missing_object_root_returns_no_matches(self):
        with tempfile.TemporaryDirectory(prefix='dsym-missing-root-') as td:
            got=matching_dsyms(Path(td)/'not-created','LocalSystemKeyboardUnifierPrefs','same')
            self.assertEqual(got,[])

if __name__=='__main__':unittest.main(verbosity=2)
