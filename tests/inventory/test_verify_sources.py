"""Tests for tools/inventory/verify_sources.py (V2.02 integrity hardening)."""

from __future__ import annotations

import hashlib
import json
import os
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "tools", "inventory"))
import verify_sources  # noqa: E402


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class LoadManifestTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.root = self.temp.name
        self._orig_sources = verify_sources.SOURCES
        verify_sources.SOURCES = self.root
        self.manifest_dir = os.path.join(self.root, "prov", "rev1")
        os.makedirs(self.manifest_dir)

    def tearDown(self) -> None:
        verify_sources.SOURCES = self._orig_sources
        self.temp.cleanup()

    def _write(self, data) -> None:
        with open(os.path.join(self.manifest_dir, "latest.json"), "w") as h:
            json.dump(data, h)

    def _pack(self, **kw):
        p = {"id": "p1", "size": 3, "sha256": "a" * 64}
        p.update(kw)
        return p

    def test_valid_manifest_loads(self) -> None:
        self._write({"packs": [self._pack()]})
        data = verify_sources.load_manifest("prov", "rev1")
        self.assertEqual(len(data["packs"]), 1)

    def test_empty_packs_fails(self) -> None:
        self._write({"packs": []})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")

    def test_missing_packs_key_fails(self) -> None:
        self._write({"revision": "x"})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")

    def test_missing_sha256_fails(self) -> None:
        p = self._pack()
        del p["sha256"]
        self._write({"packs": [p]})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")

    def test_invalid_sha256_hex_fails(self) -> None:
        self._write({"packs": [self._pack(sha256="nothex")]})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")

    def test_missing_size_fails(self) -> None:
        p = self._pack()
        del p["size"]
        self._write({"packs": [p]})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")

    def test_duplicate_pack_id_fails(self) -> None:
        self._write({"packs": [self._pack(), self._pack()]})
        with self.assertRaises(ValueError):
            verify_sources.load_manifest("prov", "rev1")


class VerifyPackExtractionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.zpath = os.path.join(self.work, "pack.zip")
        self.ext = os.path.join(self.work, "ext")
        os.makedirs(self.ext)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _make_zip(self, members: dict[str, bytes]) -> None:
        with zipfile.ZipFile(self.zpath, "w") as zf:
            for name, data in members.items():
                zf.writestr(name, data)

    def _extract(self, members: dict[str, bytes]) -> None:
        for name, data in members.items():
            fp = os.path.join(self.ext, name)
            os.makedirs(os.path.dirname(fp), exist_ok=True)
            with open(fp, "wb") as h:
                h.write(data)

    def test_clean_extraction_ok(self) -> None:
        members = {"a.txt": b"hello", "sub/b.bin": b"\x00\x01" * 10}
        self._make_zip(members)
        self._extract(members)
        res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertTrue(res["integrity_ok"], res)
        self.assertEqual(res["hashed_members"], 2)
        self.assertEqual(res["unique_content_hashes"], 2)

    def test_same_size_content_corruption_detected(self) -> None:
        members = {"a.txt": b"hello"}
        self._make_zip(members)
        self._extract({"a.txt": b"jello"})  # same size, different bytes
        res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertFalse(res["integrity_ok"])
        self.assertEqual(res["content_mismatches"], 1)

    def test_missing_member_detected(self) -> None:
        self._make_zip({"a.txt": b"x", "b.txt": b"y"})
        self._extract({"a.txt": b"x"})
        res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertFalse(res["integrity_ok"])
        self.assertEqual(res["missing_members"], 1)

    def test_extra_file_detected(self) -> None:
        self._make_zip({"a.txt": b"x"})
        self._extract({"a.txt": b"x", "rogue.txt": b"z"})
        res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertFalse(res["integrity_ok"])
        self.assertEqual(res["extra_files"], 1)

    def test_duplicate_member_names_counted(self) -> None:
        with zipfile.ZipFile(self.zpath, "w") as zf:
            zf.writestr("dup.txt", b"one")
            zf.writestr("dup.txt", b"two")
        self._extract({"dup.txt": b"two"})
        res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertEqual(res["duplicate_member_paths"], {"dup.txt": 2})
        self.assertEqual(res["logical_entries"], 2)
        self.assertEqual(res["unique_member_names"], 1)

    def test_unreadable_extracted_file_fails(self) -> None:
        members = {"locked.txt": b"secret"}
        self._make_zip(members)
        self._extract(members)
        fp = os.path.join(self.ext, "locked.txt")
        os.chmod(fp, 0)
        try:
            res = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        finally:
            os.chmod(fp, 0o644)
        self.assertFalse(res["integrity_ok"])
        self.assertGreaterEqual(
            res["unreadable_disk_files"] + res["unreadable_members"], 1
        )

    def test_size_only_mode_skips_content_compare(self) -> None:
        members = {"a.txt": b"hello"}
        self._make_zip(members)
        self._extract({"a.txt": b"jello"})
        res = verify_sources.verify_pack_extraction(
            self.zpath, self.ext, check_content=False
        )
        # Size matches so size-only mode cannot detect the corruption;
        # content check is the mode that catches it.
        self.assertTrue(res["integrity_ok"])
        res2 = verify_sources.verify_pack_extraction(self.zpath, self.ext)
        self.assertFalse(res2["integrity_ok"])


class ResolveDedupTests(unittest.TestCase):
    def _rep(self, provider, packs):
        return {
            "provider": provider,
            "packs": packs,
            "missing": [p["id"] for p in packs if p["status"] == "missing"],
            "corrupt": [],
            "verified": sum(1 for p in packs if p["status"] == "verified"),
            "integrity_ok": all(p["status"] == "verified" for p in packs),
        }

    def test_missing_resolved_via_other_provider_digest(self) -> None:
        sha = "b" * 64
        gl = self._rep("gl", [{"id": "x", "status": "verified",
                               "actual_sha256": sha}])
        jp = self._rep("jp", [{"id": "y", "status": "missing",
                               "expected_sha256": sha}])
        verify_sources.resolve_dedup([gl, jp])
        self.assertEqual(jp["packs"][0]["status"], "deduplicated")
        self.assertEqual(jp["packs"][0]["dedup_owner"], "gl:x")
        self.assertTrue(jp["integrity_ok"])

    def test_missing_without_owner_stays_missing(self) -> None:
        jp = self._rep("jp", [{"id": "y", "status": "missing",
                               "expected_sha256": "c" * 64}])
        verify_sources.resolve_dedup([jp])
        self.assertEqual(jp["packs"][0]["status"], "missing")
        self.assertFalse(jp["integrity_ok"])

    def test_same_provider_duplicate_not_deduped(self) -> None:
        sha = "d" * 64
        rep = self._rep("gl", [
            {"id": "a", "status": "verified", "actual_sha256": sha},
            {"id": "b", "status": "missing", "expected_sha256": sha},
        ])
        verify_sources.resolve_dedup([rep])
        self.assertEqual(rep["packs"][1]["status"], "missing")


class DrTreeInventoryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self._orig = verify_sources.DR_TREE_FILE

    def tearDown(self) -> None:
        verify_sources.DR_TREE_FILE = self._orig
        self.temp.cleanup()

    def test_falls_back_to_persisted_tree_file(self) -> None:
        tree = os.path.join(self.work, "tree.txt")
        with open(tree, "w") as h:
            h.write("100644 blob " + "a" * 40 + "\tx.txt\n")
        verify_sources.DR_TREE_FILE = tree
        text, source = verify_sources.dr_tree_inventory(None)
        self.assertIn("x.txt", text)
        self.assertTrue(source.startswith("persisted:"))

    def test_no_repo_and_no_file_raises(self) -> None:
        verify_sources.DR_TREE_FILE = os.path.join(self.work, "absent.txt")
        with self.assertRaises(RuntimeError):
            verify_sources.dr_tree_inventory(None)

    def test_bad_repo_falls_back_to_persisted(self) -> None:
        tree = os.path.join(self.work, "tree.txt")
        with open(tree, "w") as h:
            h.write("100644 blob " + "b" * 40 + "\ty.txt\n")
        verify_sources.DR_TREE_FILE = tree
        missing = os.path.join(self.work, "no-such-repo")
        text, source = verify_sources.dr_tree_inventory(missing)
        self.assertIn("y.txt", text)
        self.assertTrue(source.startswith("persisted:"))


if __name__ == "__main__":
    unittest.main()
