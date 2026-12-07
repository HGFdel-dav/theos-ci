#!/usr/bin/env python3
"""Fixture-local macro arity gate; clang -E only, never object code or Apple types.
Imports/production extracts are intentionally omitted. Tracked test*.inc files
are expanded with their original fixture macros. This does NOT replace the
unchanged real Apple Foundation/SDK/native checks later in the complete build.
"""
from pathlib import Path
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parent
INCLUDE = re.compile(r'^\s*#\s*(?:include|import)\s+[<"]([^>"\n]+)[>"]\s*(?://[^\n]*)?\n?$')
DIRECTIVE = re.compile(r'^\s*#\s*(?:include|import)\b')
OLD = 'T([j[@"priorSnapshot"] isEqual:old]&&[j[@"boot"] isEqual:@{@"seconds":@123,@"microseconds":@4,@"sessionUUID":bootNow}],"prior-boot-evidence-archived");'
FIXED = 'T(([j[@"priorSnapshot"] isEqual:old]&&[j[@"boot"] isEqual:@{@"seconds":@123,@"microseconds":@4,@"sessionUUID":bootNow}]),"prior-boot-evidence-archived");'


def prepare(path, seen=(), overrides=None):
    """Keep macro/case text unchanged, omit external imports with line mapping."""
    path = Path(path)
    if path.name in seen:
        raise AssertionError('cyclic test include: ' + path.name)
    text = (overrides or {}).get(path.name, path.read_text())
    output = ['#line 1 ' + json.dumps(path.name) + '\n']
    for number, line in enumerate(text.splitlines(keepends=True), 1):
        if not DIRECTIVE.match(line):
            output.append(line)
            continue
        match = INCLUDE.fullmatch(line)
        if not match:
            raise AssertionError('unsupported fixture import: %s:%s' % (path.name, number))
        name = match[1]
        if name.startswith('test') and name.endswith('.inc'):
            if Path(name).name != name:
                raise AssertionError('nonlocal test include')
            output.append(prepare(path.parent / name, seen + (path.name,), overrides))
            output.append('#line %s %s\n' % (number + 1, json.dumps(path.name)))
        else:
            output.append('\n')
    return ''.join(output)


def preprocess(text):
    clang = shutil.which('clang')
    if not clang:
        raise AssertionError('clang preprocessor required; no silent skip')
    # -E means preprocessing ONLY. No target/sysroot, objects, link or execution.
    return subprocess.run([clang, '-E', '-P', '-x', 'objective-c', '-nostdinc',
                           '-undef', '-Werror', '-'], input=text, text=True,
                          capture_output=True, timeout=15)


class FixtureMacroTests(unittest.TestCase):
    def expect(self, text, valid, label):
        result = preprocess(text)
        self.assertEqual(result.returncode == 0, valid, (label, result.returncode, result.stderr))
        if not valid:
            self.assertIn('too many arguments provided to function-like macro invocation', result.stderr)
        return result

    def test_all_tracked_objc_fixtures(self):
        fixtures = sorted(TOOLS.glob('test*.m'))
        self.assertEqual(len(fixtures), 12, 'review newly added/removed native fixtures')
        self.assertIn(TOOLS / 'test_prefs_recovery_native.m', fixtures)
        self.assertIn(TOOLS / 'test_diagnostics_native.m', fixtures)
        self.assertIn(TOOLS / 'test_diagnostics_storage.m', fixtures)
        self.assertIn(TOOLS / 'test_compat0620_native.m', fixtures)
        self.assertIn(TOOLS / 'test_service_runtime_native.m', fixtures)
        self.assertIn(TOOLS / 'test_runtime_contracts.m', fixtures)
        for fixture in fixtures:
            with self.subTest(fixture=fixture.name):
                self.expect(prepare(fixture), True, fixture.name)

    def test_real_0616_regression_and_same_assertion(self):
        fixture = TOOLS / 'test_service_runtime_native.m'
        text = fixture.read_text()
        self.assertEqual(text.count(FIXED), 1)
        self.assertNotIn(OLD, text)
        before = text.replace(FIXED, OLD)
        result = self.expect(prepare(fixture, overrides={fixture.name: before}), False, 'exact old expression')
        expected_line=text[:text.index(FIXED)].count('\n')+1
        self.assertIn(f'test_service_runtime_native.m:{expected_line}:', result.stderr)
        self.assertIn('prior-boot-evidence-archived', result.stderr)
        # Parentheses only: condition and label themselves have not changed.
        self.assertEqual(FIXED.replace('T((', 'T(', 1).replace(']),"prior-', '],"prior-', 1), OLD)

    def test_dictionary_array_and_compound_literal(self):
        prefix = '#define T(c,label) do { if(!(c)) fail(label); } while(0)\n'
        for expression in ('[v isEqual:@{@"a":@1,@"b":@2}]', '[v isEqual:@[@1,@2]]', '(int[]){1,2}[0]'):
            with self.subTest(expression=expression):
                self.expect(prefix + 'T(' + expression + ',"literal");\n', False, expression)
                self.expect(prefix + 'T((' + expression + '),"literal");\n', True, expression)

    def test_nested_calls_strings_comments_and_empty_array(self):
        self.expect('#define T(c,label) c\nT(f(1,2),"comma,in,label");\n'
                    'T([v isEqual:@[]],"empty");\nT([v isEqual:@"a,b"],"string");\n'
                    'T(/* , ignored */ x,"comment");\n', True, 'ordinary valid macros')

    def test_local_include_is_actually_checked(self):
        with tempfile.TemporaryDirectory(prefix='st-fixture-macro-') as tmp:
            p = Path(tmp); main = p / 'test_main.m'; inc = p / 'test_cases.inc'
            main.write_text('#import <Foundation/Foundation.h>\n#define T(c,label) c\n#include "test_cases.inc"\n')
            inc.write_text('T([v isEqual:@{@"a":@1,@"b":@2}],"bad-included");\n')
            result = self.expect(prepare(main), False, 'included regression')
            self.assertIn('test_cases.inc:1:', result.stderr)
            inc.write_text('T(([v isEqual:@{@"a":@1,@"b":@2}]),"good-included");\n')
            self.expect(prepare(main), True, 'included fixed')

    def test_missing_or_cyclic_test_include_is_not_skipped(self):
        with tempfile.TemporaryDirectory(prefix='st-fixture-include-') as tmp:
            p = Path(tmp); main = p / 'test_main.m'
            main.write_text('#include "test_missing.inc"\n')
            with self.assertRaises(FileNotFoundError): prepare(main)
            main.write_text('#include "test_cycle.inc"\n')
            (p / 'test_cycle.inc').write_text('#include "test_cycle.inc"\n')
            with self.assertRaisesRegex(AssertionError, 'cyclic'): prepare(main)

    def test_unsupported_include_requires_review(self):
        with tempfile.TemporaryDirectory(prefix='st-fixture-import-') as tmp:
            p = Path(tmp) / 'test_main.m'; p.write_text('#include MACRO_PATH\n')
            with self.assertRaisesRegex(AssertionError, 'unsupported'): prepare(p)


if __name__ == '__main__':
    unittest.main(verbosity=2)
