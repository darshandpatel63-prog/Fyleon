# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import copy
import os
import unittest

import check


def real():
    return {loc: check.load(os.path.join(check.L10N, f"app_{loc}.arb")) for loc in ("en", "gu", "hi")}


class L10nTests(unittest.TestCase):
    def test_real_files_are_clean(self):
        self.assertEqual(check.check(real()), [])

    def test_detects_missing_key(self):
        f = real()
        del f["gu"]["btn_next"]
        self.assertTrue(any("missing key btn_next" in p for p in check.check(f)))

    def test_detects_placeholder_mismatch(self):
        f = real()
        f["hi"]["toast_disconnected"] = "डिवाइस डिस्कनेक्ट हुए"
        self.assertTrue(any("placeholders differ in toast_disconnected" in p for p in check.check(f)))

    def test_detects_wrong_script_and_empty(self):
        f = real()
        f["gu"]["btn_done"] = "Done"
        f["hi"]["btn_skip"] = "  "
        problems = check.check(f)
        self.assertTrue(any("btn_done has no gu script" in p for p in problems))
        self.assertTrue(any("empty text for btn_skip" in p for p in problems))

    def test_detects_extra_key(self):
        f = real()
        f["gu"]["surprise"] = "અજાણ્યું"
        self.assertTrue(any("extra key surprise" in p for p in check.check(f)))

    def test_placeholders_helper(self):
        self.assertEqual(check.placeholders("{a} and {b} {a}"), {"a", "b"})
        self.assertEqual(check.placeholders("none"), set())


if __name__ == "__main__":
    unittest.main(verbosity=2)
