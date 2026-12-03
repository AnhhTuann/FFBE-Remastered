"""Tests for tools/inventory/verify_checkout.py (V2.01E).

Synthetic fixtures only: a temporary worktree plus a hand-built ``git
ls-tree -r`` style listing. No real FFBE data is used.
Run with: python3 -m unittest tests.inventory.test_verify_checkout -v
"""

from __future__ import annotations

import os
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = os.path.join(ROOT, "tools")
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

from inventory.verify_checkout import (  # noqa: E402
    git_blob_sha1,
    git_blob_sha1_bytes,
    parse_git_tree,
    verify_tree,
    emit_sha256,
)


def tree_line(mode: str, otype: str, sha: str, path: str) -> str:
    return f"{mode} {otype} {sha}\t{path}\n"


def blob_sha_for(content: bytes) -> str:
    return git_blob_sha1_bytes(content)


class VerifyCheckoutTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _write(self, rel: str, content: bytes) -> None:
        path = os.path.join(self.work, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(content)

    def _tree_file(self, rel: str, content: bytes) -> str:
        return tree_line("100644", "blob", blob_sha_for(content), rel)

    def _expected(self, lines: list[str]) -> dict:
        tree_path = os.path.join(self.work, "tree.txt")
        with open(tree_path, "w") as handle:
            handle.writelines(lines)
        return parse_git_tree(tree_path)

    def test_all_files_match(self) -> None:
        self._write("a/b.txt", b"hello")
        self._write("c.png", b"\x89PNGfake")
        expected = self._expected([
            self._tree_file("a/b.txt", b"hello"),
            self._tree_file("c.png", b"\x89PNGfake"),
        ])
        report = verify_tree(self.work, expected)
        # tree.txt itself is an extra file in the worktree
        self.assertFalse(report["integrity_ok"])
        self.assertEqual(report["counts"]["extra"], 1)
        self.assertEqual(report["counts"]["missing"], 0)
        self.assertEqual(report["counts"]["mismatch"], 0)
        self.assertEqual(report["verified_ok"], 2)

    def test_missing_file_detected(self) -> None:
        self._write("present.txt", b"x")
        expected = self._expected([
            self._tree_file("present.txt", b"x"),
            self._tree_file("absent.txt", b"y"),
        ])
        report = verify_tree(self.work, expected)
        self.assertFalse(report["integrity_ok"])
        self.assertIn("absent.txt", report["missing"])

    def test_zero_byte_file_is_mismatch(self) -> None:
        self._write("data.csv", b"")
        expected = self._expected([self._tree_file("data.csv", b"a,b\n1,2\n")])
        report = verify_tree(self.work, expected)
        self.assertFalse(report["integrity_ok"])
        self.assertIn("data.csv", report["mismatch"])

    def test_corrupt_content_is_mismatch(self) -> None:
        self._write("sprite.png", b"corrupted-bytes")
        expected = self._expected([self._tree_file("sprite.png", b"original-bytes")])
        report = verify_tree(self.work, expected)
        self.assertIn("sprite.png", report["mismatch"])

    def test_legitimately_empty_upstream_file_ok(self) -> None:
        self._write("empty.dat", b"")
        expected = self._expected([self._tree_file("empty.dat", b"")])
        report = verify_tree(self.work, expected)
        self.assertEqual(report["counts"]["mismatch"], 0)
        self.assertEqual(report["verified_ok"], 1)

    def test_recursive_inventory_covers_nested_dirs(self) -> None:
        self._write("deep/nested/dir/file1.csv", b"1")
        self._write("deep/nested/dir/file2.csv", b"2")
        self._write("top.txt", b"t")
        expected = self._expected([
            self._tree_file("deep/nested/dir/file1.csv", b"1"),
            self._tree_file("deep/nested/dir/file2.csv", b"2"),
            self._tree_file("top.txt", b"t"),
        ])
        report = verify_tree(self.work, expected)
        self.assertEqual(report["checked_files"], 3)
        self.assertEqual(report["verified_ok"], 3)

    def test_idempotent_rerun_same_result(self) -> None:
        self._write("f.bin", b"data")
        expected = self._expected([self._tree_file("f.bin", b"data")])
        first = verify_tree(self.work, expected)
        second = verify_tree(self.work, expected)
        self.assertEqual(first["counts"], second["counts"])
        self.assertEqual(first["integrity_ok"], second["integrity_ok"])

    def test_symlink_entry_verified(self) -> None:
        target = os.path.join(self.work, "real.txt")
        with open(target, "wb") as handle:
            handle.write(b"real")
        link = os.path.join(self.work, "link.txt")
        os.symlink("real.txt", link)
        sha = git_blob_sha1_bytes(b"real.txt")
        expected = self._expected([
            tree_line("120000", "blob", sha, "link.txt"),
            self._tree_file("real.txt", b"real"),
        ])
        report = verify_tree(self.work, expected)
        self.assertEqual(report["counts"]["symlink_bad"], 0)

    def test_sha256_out_filters_by_mtime(self) -> None:
        self._write("old.bin", b"old")
        self._write("new.bin", b"new")
        out = os.path.join(self.temp.name, "sums.json")
        payload = emit_sha256(self.work, out, newer_than=0)
        self.assertEqual(payload["file_count"], 2)
        payload2 = emit_sha256(
            self.work, out, only_paths={"new.bin"}
        )
        self.assertEqual(payload2["file_count"], 1)
        self.assertIn("new.bin", payload2["checksums"])

    def test_malformed_tree_line_fails_closed(self) -> None:
        tree_path = os.path.join(self.work, "bad.txt")
        with open(tree_path, "w") as handle:
            handle.write("not a valid line\n")
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)

    def test_empty_tree_inventory_fails_closed(self) -> None:
        tree_path = os.path.join(self.work, "empty.txt")
        with open(tree_path, "w") as handle:
            handle.write("\n")
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)

    def test_duplicate_path_fails_closed(self) -> None:
        tree_path = os.path.join(self.work, "dup.txt")
        line = tree_line("100644", "blob", "a" * 40, "same.txt")
        with open(tree_path, "w") as handle:
            handle.write(line + line)
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)

    def test_unsafe_paths_fail_closed(self) -> None:
        for bad in ("../escape.txt", "/abs.txt", "a/../../b.txt", "a//b.txt"):
            tree_path = os.path.join(self.work, "unsafe.txt")
            with open(tree_path, "w") as handle:
                handle.write(tree_line("100644", "blob", "a" * 40, bad))
            with self.assertRaises(ValueError, msg=bad):
                parse_git_tree(tree_path)

    def test_unsupported_type_and_mode_fail_closed(self) -> None:
        tree_path = os.path.join(self.work, "weird.txt")
        with open(tree_path, "w") as handle:
            handle.write("100644 tag " + "a" * 40 + "\tx.txt\n")
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)
        with open(tree_path, "w") as handle:
            handle.write("999999 blob " + "a" * 40 + "\tx.txt\n")
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)

    def test_invalid_sha_fails_closed(self) -> None:
        tree_path = os.path.join(self.work, "badsha.txt")
        with open(tree_path, "w") as handle:
            handle.write("100644 blob notasha\tx.txt\n")
        with self.assertRaises(ValueError):
            parse_git_tree(tree_path)

    def test_unreadable_file_fails_closed(self) -> None:
        self._write("locked.bin", b"data")
        expected = self._expected([self._tree_file("locked.bin", b"data")])
        os.chmod(os.path.join(self.work, "locked.bin"), 0)
        try:
            report = verify_tree(self.work, expected)
        finally:
            os.chmod(os.path.join(self.work, "locked.bin"), 0o644)
        self.assertFalse(report["integrity_ok"])
        self.assertEqual(report["counts"]["unreadable"], 1)


if __name__ == "__main__":
    unittest.main()
