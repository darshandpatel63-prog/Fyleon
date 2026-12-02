# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import transfer_model as t
from transfer_model import TransferError


def kind(fn, *a, **k):
    try:
        fn(*a, **k)
    except TransferError as e:
        return (e.kind, e.detail)
    return None


class NameTests(unittest.TestCase):
    def test_good_names(self):
        for n in ("report.pdf", "photo (1).jpg", "\u0aa6\u0ab8\u0acd\u0aa4\u0abe\u0ab5\u0ac7\u0a9c.txt", "a.b.c", ".hidden", "CONSOLE.txt"):
            self.assertEqual(t.sanitize_name(n), n)

    def test_bad_names(self):
        cases = {
            "": "Empty", ".": "DotName", "..": "DotName", "a/b": "Separator", "a\\b": "Separator",
            "a\x00b": "BadChar", "a\nb": "BadChar", "a\x7fb": "BadChar", "evil\u202egpj.exe": "BadChar",
            "a:b": "BadChar", "file.txt:stream": "BadChar", "a|b": "BadChar", "a?b": "BadChar",
            "name.": "TrailingDotOrSpace", "name ": "TrailingDotOrSpace",
            "CON": "Reserved", "con.txt": "Reserved", "Nul.tar.gz": "Reserved", "COM1": "Reserved",
            "LPT9.log": "Reserved", "CON .txt": "Reserved",
            "x" * 256: "TooLong",
        }
        for name, expected in cases.items():
            self.assertEqual(kind(t.sanitize_name, name), (expected, None), repr(name))
        self.assertEqual(kind(t.sanitize_name, "\u0aa6" * 86), ("TooLong", None))  # 3 bytes each = 258
        self.assertIsNone(kind(t.sanitize_name, "x" * 255))

    def test_risk(self):
        self.assertEqual(t.file_risk("setup.EXE"), "Executable")
        self.assertEqual(t.file_risk("invoice.pdf.exe"), "Executable")
        self.assertEqual(t.file_risk("notes.txt"), "Normal")
        self.assertEqual(t.file_risk("noext"), "Normal")
        self.assertEqual(t.file_risk("pack.zip"), "Archive")
        self.assertEqual(t.file_risk("run.sh"), "Executable")
        self.assertEqual(t.file_risk("app.apk"), "Executable")


class PathTests(unittest.TestCase):
    def test_paths(self):
        self.assertEqual(t.sanitize_path("a/b/c.txt"), ["a", "b", "c.txt"])
        for p, e in (("/etc/passwd", "Absolute"), ("\\x", "Absolute"), ("../x", "DotName"), ("a/../b", "DotName"),
                     ("a//b", "Empty"), ("C:/x", "BadChar"), ("a/./b", "DotName"), ("a/b/", "Empty")):
            self.assertEqual(kind(t.sanitize_path, p), (e, None), p)
        self.assertEqual(kind(t.sanitize_path, "/".join(["d"] * 17)), ("TooDeep", None))
        self.assertIsNone(kind(t.sanitize_path, "/".join(["d"] * 16)))
        self.assertEqual(kind(t.sanitize_path, "/".join(["x" * 200] * 6)), ("PathTooLong", None))


class ManifestTests(unittest.TestCase):
    def test_limits_and_conflicts(self):
        ok = [(["a", "x.txt"], 10), (["a", "y.txt"], 20), (["b.txt"], 5)]
        self.assertIsNone(kind(t.validate_manifest, ok, 10, 1000, 100))
        self.assertEqual(kind(t.validate_manifest, ok, 2, 1000, 100), ("TooManyFiles", None))
        self.assertEqual(kind(t.validate_manifest, ok, 10, 30, 100), ("TotalTooLarge", None))
        self.assertEqual(kind(t.validate_manifest, ok, 10, 1000, 15), ("FileTooLarge", 1))
        dup = [(["A.txt"], 1), (["a.TXT"], 1)]
        self.assertEqual(kind(t.validate_manifest, dup, 10, 100, 100), ("DuplicatePath", 1))
        clash = [(["a"], 1), (["a", "b.txt"], 1)]
        self.assertEqual(kind(t.validate_manifest, clash, 10, 100, 100), ("PrefixConflict", 1))
        self.assertIsNone(kind(t.validate_manifest, [], 10, 100, 100))


class ChunkTests(unittest.TestCase):
    def test_chunk_math(self):
        self.assertEqual(t.chunk_count(0, 1024), 0)
        self.assertEqual(t.chunk_count(1, 1024), 1)
        self.assertEqual(t.chunk_count(1024, 1024), 1)
        self.assertEqual(t.chunk_count(1025, 1024), 2)
        self.assertEqual(kind(t.chunk_count, 5, 0), ("BadChunkSize", None))

    def test_map_resume_and_serialisation(self):
        m = t.ChunkMap(10)
        self.assertTrue(m.mark(0))
        self.assertFalse(m.mark(0))
        for i in (1, 2, 3, 5, 9):
            m.mark(i)
        self.assertEqual(m.missing(), [4, 6, 7, 8])
        self.assertEqual(kind(m.mark, 10), ("OutOfRange", None))
        data = m.to_bytes()
        self.assertEqual(len(data), 2)
        self.assertEqual(t.ChunkMap.from_bytes(10, data).missing(), [4, 6, 7, 8])
        self.assertEqual(kind(t.ChunkMap.from_bytes, 10, b"\x00"), ("BadLength", None))
        self.assertEqual(kind(t.ChunkMap.from_bytes, 10, b"\x00\xff"), ("StrayBits", None))
        self.assertTrue(t.ChunkMap(0).is_complete())

    def test_finish_requires_all_chunks_and_matching_hash(self):
        m = t.ChunkMap(3)
        for i in (0, 1):
            m.mark(i)
        self.assertEqual(kind(t.finish, m, b"h", b"h"), ("NotComplete", None))
        m.mark(2)
        self.assertEqual(kind(t.finish, m, b"h", b"x"), ("HashMismatch", None))
        self.assertIsNone(kind(t.finish, m, b"h", b"h"))
        self.assertEqual(t.partial_name("a.zip"), "a.zip.rldpart")


class LimitTests(unittest.TestCase):
    def test_ratio_and_space(self):
        self.assertIsNone(kind(t.check_ratio, 100, 1000, 10))
        self.assertEqual(kind(t.check_ratio, 100, 1001, 10), ("RatioTooHigh", None))
        self.assertEqual(kind(t.check_ratio, 0, 5, 10), ("RatioTooHigh", None))
        self.assertIsNone(kind(t.check_ratio, 0, 0, 10))
        mb = 1024 * 1024
        self.assertIsNone(kind(t.check_space, 200 * mb, 100 * mb))
        self.assertEqual(kind(t.check_space, 150 * mb, 100 * mb), ("NoSpace", None))


if __name__ == "__main__":
    unittest.main(verbosity=2)
