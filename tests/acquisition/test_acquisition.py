"""Automated tests for the V2.01A source acquisition pipeline.

All fixtures are synthetic. No copyrighted game data or asset is used.
No network access is required.
Run with: python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import tempfile
import unittest
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = os.path.join(ROOT, "tools")
import sys

if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

from acquisition.manifest import (  # noqa: E402
    load_manifest,
    parse_manifest,
    validate_entry,
    total_download_size,
    total_unpacked_size,
    find_entry,
)
from acquisition.registry import (  # noqa: E402
    load_registry,
    save_registry,
    register_provider,
    RegistryError,
)
from acquisition.journal import (  # noqa: E402
    load_journal,
    save_journal,
    get_status,
    set_status,
    is_done,
    summary,
    PENDING,
    DOWNLOADED,
    VERIFIED,
    EXTRACTED,
    FAILED,
)
from acquisition.duplicate import (  # noqa: E402
    DuplicateIndex,
    load_index_from_journal,
)
from acquisition.downloader import (  # noqa: E402
    free_disk_bytes,
    resume_download,
    DownloadError,
)
from acquisition.extractor import (  # noqa: E402
    extract_zip,
    ExtractionError,
)
from acquisition.plan import (  # noqa: E402
    build_plan,
    PlanError,
)


def sha256_of_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(65536)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


class ManifestTests(unittest.TestCase):
    def test_valid_manifest_parsing(self) -> None:
        data = {
            "schema": 1,
            "revision": 39,
            "packs": [
                {
                    "id": "data-001",
                    "url": "https://example.com/data-001.zip",
                    "size": 100,
                    "sha256": "a" * 64,
                    "unpackedSize": 200,
                },
                {
                    "id": "data-002",
                    "url": "https://example.com/data-002.zip",
                    "size": 200,
                    "sha256": "b" * 64,
                },
            ],
        }
        entries, errors = parse_manifest(data)
        self.assertEqual(errors, [])
        self.assertEqual(len(entries), 2)
        self.assertEqual(entries[0]["id"], "data-001")
        self.assertEqual(entries[0]["size"], 100)
        self.assertEqual(entries[0]["unpacked_size"], 200)
        self.assertEqual(entries[1]["unpacked_size"], None)

    def test_missing_fields(self) -> None:
        data = {
            "schema": 1,
            "revision": 1,
            "packs": [{"id": "x", "url": "https://example.com/x.zip"}],
        }
        entries, errors = parse_manifest(data)
        self.assertEqual(entries, [])
        self.assertTrue(any("missing fields" in e for e in errors))

    def test_duplicate_ids(self) -> None:
        data = {
            "schema": 1,
            "revision": 1,
            "packs": [
                {"id": "x", "url": "https://example.com/x.zip", "size": 1, "sha256": "a" * 64},
                {"id": "x", "url": "https://example.com/x2.zip", "size": 1, "sha256": "b" * 64},
            ],
        }
        entries, errors = parse_manifest(data)
        self.assertEqual(len(entries), 1)
        self.assertTrue(any("duplicate id" in e for e in errors))

    def test_invalid_sha256(self) -> None:
        data = {
            "schema": 1,
            "revision": 1,
            "packs": [
                {"id": "x", "url": "https://example.com/x.zip", "size": 1, "sha256": "not-hex"}
            ],
        }
        entries, errors = parse_manifest(data)
        self.assertEqual(entries, [])
        self.assertTrue(any("sha256" in e for e in errors))

    def test_top_level_not_object(self) -> None:
        entries, errors = parse_manifest(["not", "an", "object"])
        self.assertEqual(entries, [])
        self.assertTrue(any("top level" in e for e in errors))

    def test_load_manifest_missing_file(self) -> None:
        data, error = load_manifest("/nonexistent/path.json")
        self.assertIsNone(data)
        self.assertIsNotNone(error)

    def test_total_sizes(self) -> None:
        entries = [
            {"id": "a", "size": 10, "sha256": "a" * 64, "unpacked_size": 20},
            {"id": "b", "size": 30, "sha256": "b" * 64, "unpacked_size": 40},
        ]
        self.assertEqual(total_download_size(entries), 40)
        self.assertEqual(total_unpacked_size(entries), 60)

    def test_find_entry(self) -> None:
        entries = [
            {"id": "a", "size": 1, "sha256": "a" * 64},
            {"id": "b", "size": 2, "sha256": "b" * 64},
        ]
        self.assertIsNotNone(find_entry(entries, "b"))
        self.assertIsNone(find_entry(entries, "zzz"))


class RegistryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.path = os.path.join(self.work, "registry.json")

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_load_missing_registry(self) -> None:
        data, error = load_registry(self.path)
        self.assertIsNone(error)
        self.assertEqual(data, {"providers": {}})

    def test_save_and_load_registry(self) -> None:
        data = {"providers": {"elvlin": {"license": "none"}}}
        err = save_registry(self.path, data)
        self.assertIsNone(err)
        loaded, err = load_registry(self.path)
        self.assertIsNone(err)
        self.assertEqual(loaded, data)

    def test_register_provider_from_real_manifest(self) -> None:
        registry = {"providers": {}}
        # Create a synthetic manifest in the temp dir so the test does not
        # depend on the gitignored local manifest (runnable on fresh clone).
        manifest_path = os.path.join(self.work, "synthetic_manifest.json")
        synthetic = {
            "schema": 1,
            "revision": "39",
            "provider": "elvlin",
            "region": "GL",
            "packs": [
                {
                    "id": "data-001",
                    "url": "https://example.com/data-001.zip",
                    "size": 100,
                    "sha256": "a" * 64,
                    "unpackedSize": 200,
                },
                {
                    "id": "data-002",
                    "url": "https://example.com/data-002.zip",
                    "size": 200,
                    "sha256": "b" * 64,
                },
            ],
        }
        with open(manifest_path, "w", encoding="utf-8") as handle:
            json.dump(synthetic, handle)

        registry, err = register_provider(
            registry,
            "elvlin",
            "39",
            manifest_path,
            "GL",
            "none",
            "review",
        )
        self.assertIsNone(err, err)
        prov = registry["providers"]["elvlin"]
        self.assertEqual(prov["license"], "none")
        self.assertEqual(prov["redistribution_restrictions"], "review")
        rev = prov["revisions"]["39"]
        self.assertEqual(rev["region"], "GL")
        self.assertEqual(rev["entry_count"], 2)
        self.assertGreater(rev["total_download_size_bytes"], 0)
        self.assertEqual(rev["status"], "verified_available")

    def test_register_provider_bad_manifest(self) -> None:
        registry = {"providers": {}}
        registry, err = register_provider(
            registry,
            "bad",
            "1",
            "/nonexistent/manifest.json",
            "GL",
            "none",
            "review",
        )
        self.assertIsNotNone(err)
        self.assertEqual(registry, {"providers": {}})


class JournalTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.temp.name, "journal.json")

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_load_missing_journal(self) -> None:
        data, error = load_journal(self.path)
        self.assertIsNone(error)
        self.assertEqual(data, {"entries": []})

    def test_get_and_set_status(self) -> None:
        journal, _ = load_journal(self.path)
        self.assertEqual(get_status(journal, "p", "1", "e1", "download"), PENDING)
        set_status(journal, "p", "1", "e1", "download", DOWNLOADED, sha256="a" * 64)
        self.assertEqual(get_status(journal, "p", "1", "e1", "download"), DOWNLOADED)
        self.assertTrue(is_done(journal, "p", "1", "e1", "download"))

    def test_is_done_false_when_pending(self) -> None:
        journal, _ = load_journal(self.path)
        self.assertFalse(is_done(journal, "p", "1", "e1", "download"))

    def test_summary_counts(self) -> None:
        journal, _ = load_journal(self.path)
        set_status(journal, "p", "1", "e1", "download", DOWNLOADED)
        set_status(journal, "p", "1", "e2", "download", FAILED)
        set_status(journal, "p", "1", "e1", "extract", EXTRACTED)
        counts = summary(journal)
        self.assertEqual(counts[DOWNLOADED], 1)
        self.assertEqual(counts[FAILED], 1)
        self.assertEqual(counts[EXTRACTED], 1)

    def test_save_and_load_journal(self) -> None:
        journal, _ = load_journal(self.path)
        set_status(journal, "p", "1", "e1", "download", VERIFIED)
        err = save_journal(self.path, journal)
        self.assertIsNone(err)
        loaded, _ = load_journal(self.path)
        self.assertEqual(
            get_status(loaded, "p", "1", "e1", "download"), VERIFIED
        )


class DuplicateTests(unittest.TestCase):
    def test_first_seen_wins(self) -> None:
        index = DuplicateIndex()
        self.assertIsNone(index.add("a", "1", "e1", "sha-aaa"))
        self.assertIsNone(index.add("b", "1", "e1", "sha-bbb"))
        # Same digest under a different key -> duplicate detected.
        existing = index.add("c", "1", "e1", "sha-aaa")
        self.assertEqual(existing, "a:1:e1")
        self.assertEqual(index.lookup("sha-aaa"), "a:1:e1")

    def test_load_index_from_journal(self) -> None:
        entries = [
            {"provider": "a", "revision": "1", "entry_id": "e1", "sha256": "sha-aaa"},
            {"provider": "b", "revision": "1", "entry_id": "e2", "sha256": "sha-bbb"},
        ]
        index = load_index_from_journal(entries)
        self.assertEqual(index.lookup("sha-aaa"), "a:1:e1")
        self.assertEqual(index.lookup("sha-bbb"), "b:1:e2")
        self.assertIsNone(index.lookup("sha-missing"))


class DownloaderTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _write_file(self, rel: str, content: bytes) -> str:
        path = os.path.join(self.work, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(content)
        return path

    def test_free_disk_positive(self) -> None:
        self.assertGreater(free_disk_bytes(self.work), 0)

    def test_idempotent_skip_when_complete_and_verified(self) -> None:
        content = b"hello world"
        path = self._write_file("archive.zip", content)
        ok, err, _ = resume_download(
            "file://" + path,
            path,
            sha256_of_file(path),
            len(content),
        )
        self.assertTrue(ok, err)

    def test_insufficient_disk_space(self) -> None:
        content = b"hello world"
        path = self._write_file("archive.zip", content)
        ok, err, _ = resume_download(
            "file://" + path,
            os.path.join(self.work, "dest.zip"),
            sha256_of_file(path),
            len(content),
            min_free_bytes=10**12,  # 1 TB, more than available
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertIn("insufficient disk space", err)

    def test_sha256_mismatch(self) -> None:
        content = b"hello world"
        path = self._write_file("archive.zip", content)
        ok, err, _ = resume_download(
            "file://" + path,
            os.path.join(self.work, "dest.zip"),
            "0" * 64,  # wrong digest
            len(content),
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertIn("SHA-256 mismatch", err)

    def test_nonexistent_source_url(self) -> None:
        ok, err, _ = resume_download(
            "file:///nonexistent/file.zip",
            os.path.join(self.work, "dest.zip"),
            "a" * 64,
            1,
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)


class ExtractorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _make_safe_zip(self, path: str) -> None:
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("sub/file.txt", b"safe content")
            archive.writestr("top.txt", b"top content")

    def _make_traversal_zip(self, path: str) -> None:
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("../../etc/passwd", b"traversal")
            archive.writestr("safe.txt", b"safe")

    def test_extract_safe_zip(self) -> None:
        archive = os.path.join(self.work, "safe.zip")
        dest = os.path.join(self.work, "out")
        self._make_safe_zip(archive)
        ok, err, _ = extract_zip(archive, dest)
        self.assertTrue(ok, err)
        self.assertTrue(os.path.isfile(os.path.join(dest, "sub", "file.txt")))
        self.assertTrue(os.path.isfile(os.path.join(dest, "top.txt")))

    def test_extract_traversal_zip_rejected(self) -> None:
        archive = os.path.join(self.work, "evil.zip")
        dest = os.path.join(self.work, "out")
        self._make_traversal_zip(archive)
        ok, err, _ = extract_zip(archive, dest)
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertTrue("unsafe" in err.lower())
        # Nothing outside dest should have been written.
        self.assertFalse(os.path.exists(os.path.join(dest, "..", "..", "etc", "passwd")))

    def test_extract_not_a_zip(self) -> None:
        not_zip = os.path.join(self.work, "not.zip")
        with open(not_zip, "wb") as handle:
            handle.write(b"not a zip file")
        ok, err, _ = extract_zip(not_zip, os.path.join(self.work, "out"))
        self.assertFalse(ok)
        self.assertIsNotNone(err)


class PlanTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.manifest_path = os.path.join(self.work, "manifest.json")
        synthetic = {
            "schema": 1,
            "revision": "1",
            "provider": "test",
            "region": "GL",
            "packs": [
                {
                    "id": "pack-a",
                    "url": "https://example.com/a.zip",
                    "size": 1000,
                    "sha256": "a" * 64,
                    "unpackedSize": 2000,
                },
                {
                    "id": "pack-b",
                    "url": "https://example.com/b.zip",
                    "size": 2000,
                    "sha256": "b" * 64,
                    "unpackedSize": 3000,
                },
            ],
        }
        with open(self.manifest_path, "w", encoding="utf-8") as handle:
            json.dump(synthetic, handle)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_build_plan_from_synthetic_manifest(self) -> None:
        plan, err = build_plan(
            self.manifest_path,
            self.work,
            "test",
            "1",
        )
        self.assertIsNone(err, err)
        self.assertEqual(plan["provider"], "test")
        self.assertEqual(plan["revision"], "1")
        self.assertEqual(plan["entry_count"], 2)
        self.assertEqual(plan["total_download_size_bytes"], 3000)
        self.assertGreater(plan["total_required_bytes"], 0)
        self.assertIsInstance(plan["fits_on_disk"], bool)
        self.assertEqual(len(plan["entries"]), 2)
        for entry in plan["entries"]:
            self.assertIn("archive_path", entry)
            self.assertIn("extract_dir", entry)
            self.assertIn("sha256", entry)

    def test_build_plan_missing_manifest(self) -> None:
        plan, err = build_plan("/nonexistent/manifest.json", "/tmp", "x", "1")
        self.assertIsNone(plan)
        self.assertIsNotNone(err)


if __name__ == "__main__":
    unittest.main()
