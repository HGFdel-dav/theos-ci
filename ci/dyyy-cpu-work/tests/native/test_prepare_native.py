#!/usr/bin/env python3
"""Python-only extraction/identity tests, NOT native behavior tests."""
import ast
import sys
import unittest
from unittest.mock import patch
sys.dont_write_bytecode = True
import prepare_native as prep


class PreparationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = prep.SOURCE.read_bytes().decode("utf-8")
        cls.methods = prep.extract(cls.text)

    def test_five_real_methods_and_one_receiver_only(self):
        self.assertEqual(set(self.methods), set(prep.SELECTORS))
        raw, adapted = prep.adapt(self.methods)
        self.assertEqual(adapted.replace(prep.NEW, prep.OLD, 1), raw)
        self.assertEqual(raw.count(prep.OLD), 1)
        self.assertEqual(adapted.count(prep.NEW), 1)

    def test_literals_and_comments_do_not_end_body(self):
        signature = "- (BOOL)dyyyShouldRunPeriodicCheck {"
        text = self.text.replace(signature, signature +
            '\n    /* } { */ NSString *sentinel = @"} \\\" {"; // }\n', 1)
        methods = prep.extract(text)
        self.assertIn("sentinel", methods["dyyyShouldRunPeriodicCheck"]["text"])
        self.assertIn("return self.window", methods["dyyyShouldRunPeriodicCheck"]["text"])
        self.assertEqual(methods["stopTimers"], self.methods["stopTimers"] | {
            "line_start": methods["stopTimers"]["line_start"],
            "line_end": methods["stopTimers"]["line_end"]})

    def test_missing_method_rejected(self):
        text = self.text.replace("- (void)stopPeriodicCheck {",
                                 "- (void)renamedStop {", 1)
        with self.assertRaises(ValueError):
            prep.extract(text)

    def test_duplicate_method_rejected(self):
        last = self.text.rfind("@end")
        text = self.text[:last] + self.methods["startPeriodicCheck"]["text"] + "\n@end"
        with self.assertRaises(ValueError):
            prep.extract(text)

    def test_duplicate_class_rejected(self):
        with self.assertRaises(ValueError):
            prep.extract(self.text + "\n@implementation HideUIButton\n@end\n")

    def test_factory_absent_rejected(self):
        methods = prep.extract(self.text.replace(prep.OLD, "[OtherFactory make:", 1))
        with self.assertRaises(ValueError):
            prep.adapt(methods)

    def test_extra_factory_even_in_comment_rejected(self):
        methods = prep.extract(self.text.replace("- (void)stopTimers {",
            "- (void)stopTimers {\n// " + prep.OLD + "\n", 1))
        with self.assertRaises(ValueError):
            prep.adapt(methods)

    def test_pre_adapted_source_rejected(self):
        with self.assertRaises(ValueError):
            prep.adapt(prep.extract(self.text.replace(prep.OLD, prep.NEW, 1)))

    def test_unterminated_lexemes_rejected(self):
        for text in ('/* no end', '"no end', "'no end"):
            with self.assertRaises(ValueError):
                prep.mask(text)

    def test_generated_methods_round_trip(self):
        generated, manifest = prep.assemble()
        recovered = prep.extract(generated.decode())
        for selector in prep.SELECTORS:
            self.assertEqual(recovered[selector]["text"],
                self.methods[selector]["text"].replace(prep.OLD, prep.NEW))
        self.assertEqual(len(manifest["labels"]), 23)
        self.assertEqual(sum(label.startswith("BOOL_") for label in manifest["labels"]), 8)
        self.assertFalse(manifest["native_executed"])
        self.assertEqual(manifest["native_passed"], 0)

    def test_generated_drift_rejected_without_writing(self):
        real_read = prep.Path.read_bytes
        for filename in ("PeriodicCheckFixture.m", "PREPARED.json"):
            target = prep.OUT / filename
            def read(path):
                data = real_read(path)
                return data + b" " if path == target else data
            with patch.object(prep.Path, "read_bytes", read):
                with self.assertRaises(ValueError):
                    prep.verify()

    def test_python_files_parse_without_compiling_objc(self):
        for path in prep.HERE.glob("*.py"):
            ast.parse(path.read_bytes(), filename=str(path))


if __name__ == "__main__":
    unittest.main(verbosity=2)
