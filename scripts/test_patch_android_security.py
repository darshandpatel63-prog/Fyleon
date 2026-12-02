#!/usr/bin/env python3
"""Self-test for patch_android_security.py:  python3 scripts/test_patch_android_security.py"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import patch_android_security as p  # noqa: E402

FLUTTER = """<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="tuviboo"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity android:name=".MainActivity"/>
    </application>
</manifest>
"""


class PatchTest(unittest.TestCase):
    def test_missing_attribute_is_added(self):
        out, action = p.patch(FLUTTER)
        self.assertEqual(action, "added")
        self.assertEqual(p.current_value(out), "false")
        self.assertIn('android:label="tuviboo"', out)  # nothing else lost
        self.assertIn('<activity android:name=".MainActivity"/>', out)

    def test_true_becomes_false(self):
        src = FLUTTER.replace("<application", '<application android:allowBackup="true"', 1)
        out, action = p.patch(src)
        self.assertEqual(action, "updated")
        self.assertEqual(p.current_value(out), "false")
        self.assertNotIn('allowBackup="true"', out)

    def test_false_is_left_alone_and_patch_is_idempotent(self):
        once, _ = p.patch(FLUTTER)
        twice, action = p.patch(once)
        self.assertEqual(action, "unchanged")
        self.assertEqual(once, twice)
        self.assertEqual(once.count("allowBackup"), 1)

    def test_single_line_application_tag(self):
        out, _ = p.patch('<manifest><application android:label="x"></application></manifest>')
        self.assertEqual(p.current_value(out), "false")

    def test_no_application_tag_is_an_error(self):
        with self.assertRaises(ValueError):
            p.patch("<manifest></manifest>")
        with self.assertRaises(ValueError):
            p.current_value("<manifest></manifest>")

    def test_main_patch_then_check(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "AndroidManifest.xml")
            open(path, "w", encoding="utf-8").write(FLUTTER)
            self.assertEqual(p.main(["--manifest", path, "--check"]), 1)
            self.assertEqual(p.main(["--manifest", path]), 0)
            self.assertEqual(p.main(["--manifest", path, "--check"]), 0)
            self.assertEqual(p.main(["--manifest", os.path.join(d, "missing.xml")]), 2)


if __name__ == "__main__":
    unittest.main()
