"""Tests for the V2.01B.1 backup and disaster recovery tooling.

All fixtures are synthetic. No copyrighted game data or asset is used.
No external network access is required.
Run with: python3 -m unittest tests.backup.test_backup -v
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = os.path.join(ROOT, "tools")
import sys

if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

from backup.scanner import (  # noqa: E402
    scan_directory,
    classification_summary,
    eligible_files,
    restricted_files,
    classify_file,
    ClassificationResult,
)
from backup.snapshot import (  # noqa: E402
    create_snapshot,
    save_snapshot,
    load_snapshot,
    FileEntry,
    Snapshot,
)
from backup.journal import (  # noqa: E402
    load_journal,
    save_journal,
    record_operation,
    record_snapshot,
    get_latest_snapshot,
    summary as journal_summary,
)
from backup.uploader import BackupUploader  # noqa: E402
from backup.restore import BackupRestorer  # noqa: E402


def sha256_of_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_of_file(path: str) -> str:
    with open(path, "rb") as handle:
        return sha256_of_bytes(handle.read())


def make_synthetic_file(rel: str, content: bytes, work: str) -> str:
    path = os.path.join(work, rel)
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(content)
    return path


class ScannerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _write(self, rel: str, content: bytes) -> str:
        path = os.path.join(self.work, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(content)
        return path

    def test_classify_project_owned(self) -> None:
        self._write("tools/backup/cli.py", b"print('hi')")
        result = classify_file(
            os.path.join(self.work, "tools/backup/cli.py"),
            self.work,
        )
        self.assertEqual(result.classification, "PROJECT_OWNED")
        self.assertTrue(result.backup_eligible)

    def test_classify_safe_metadata(self) -> None:
        self._write("content-local/sources/registry.json", b'{}')
        result = classify_file(
            os.path.join(self.work, "content-local/sources/registry.json"),
            self.work,
        )
        self.assertEqual(result.classification, "SAFE_METADATA")
        self.assertTrue(result.backup_eligible)

    def test_classify_restricted_archive(self) -> None:
        self._write("content-local/archives/elvlin/39/data-001.zip", b"x" * 100)
        result = classify_file(
            os.path.join(self.work, "content-local/archives/elvlin/39/data-001.zip"),
            self.work,
        )
        self.assertEqual(result.classification, "RESTRICTED")
        self.assertFalse(result.backup_eligible)

    def test_classify_restricted_extracted(self) -> None:
        self._write("content-local/extracted/elvlin/39/data-001/file.txt", b"x")
        result = classify_file(
            os.path.join(self.work, "content-local/extracted/elvlin/39/data-001/file.txt"),
            self.work,
        )
        self.assertEqual(result.classification, "RESTRICTED")
        self.assertFalse(result.backup_eligible)

    def test_classify_unknown_rights(self) -> None:
        self._write("data/some-file.dat", b"x")
        result = classify_file(
            os.path.join(self.work, "data/some-file.dat"),
            self.work,
        )
        self.assertEqual(result.classification, "UNKNOWN_RIGHTS")
        self.assertFalse(result.backup_eligible)

    def test_scan_directory(self) -> None:
        self._write("tools/backup/cli.py", b"code")
        self._write("content-local/sources/registry.json", b'{}')
        self._write("content-local/archives/elvlin/39/data-001.zip", b"archive")
        entries = scan_directory(self.work)
        self.assertGreaterEqual(len(entries), 3)
        by_path = {e.relative_path: e for e in entries}
        self.assertEqual(by_path["tools/backup/cli.py"].classification, "PROJECT_OWNED")
        self.assertEqual(by_path["content-local/sources/registry.json"].classification, "SAFE_METADATA")
        self.assertEqual(by_path["content-local/archives/elvlin/39/data-001.zip"].classification, "RESTRICTED")

    def test_classify_dotgitignore(self) -> None:
        """Regression: .gitignore must not be classified as git internals."""
        self._write(".gitignore", b"content-local/\n")
        result = classify_file(
            os.path.join(self.work, ".gitignore"),
            self.work,
        )
        self.assertEqual(result.classification, "PROJECT_OWNED")
        self.assertTrue(result.backup_eligible)

    def test_classification_summary(self) -> None:
        self._write("tools/a.py", b"code")
        self._write("content-local/sources/registry.json", b'{}')
        self._write("content-local/archives/elvlin/39/a.zip", b"archive")
        entries = scan_directory(self.work)
        summary = classification_summary(entries)
        self.assertIn("PROJECT_OWNED", summary)
        self.assertIn("SAFE_METADATA", summary)
        self.assertIn("RESTRICTED", summary)
        self.assertEqual(summary["RESTRICTED"]["count"], 1)
        self.assertEqual(summary["RESTRICTED"]["eligible_bytes"], 0)


class SnapshotTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_save_and_load_snapshot(self) -> None:
        files = [
            FileEntry(
                relative_path="tools/backup/cli.py",
                size_bytes=100,
                sha256="a" * 64,
                classification="PROJECT_OWNED",
                backup_eligible=True,
            ),
        ]
        snapshot = Snapshot(
            snapshot_id="test-snapshot-1",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="elvlin",
            source_revision="39",
            manifest_sha256="m" * 64,
            files=files,
            backup_destination="https://github.com/AnhhTuann/FFBE-Remastered-Data",
            status="planned",
            authorization_status={"remote_backup": False},
            missing_or_blocked=[{"path": "content-local/archives/elvlin/39/a.zip", "reason": "restricted"}],
        )

        path = os.path.join(self.work, "snapshot.json")
        err = save_snapshot(snapshot, path)
        self.assertIsNone(err, err)

        loaded, err = load_snapshot(path)
        self.assertIsNone(err, err)
        self.assertIsNotNone(loaded)
        self.assertEqual(loaded.snapshot_id, "test-snapshot-1")
        self.assertEqual(loaded.source_provider, "elvlin")
        self.assertEqual(loaded.source_revision, "39")
        self.assertEqual(loaded.eligible_count(), 1)
        self.assertEqual(loaded.total_eligible_bytes(), 100)
        self.assertEqual(len(loaded.missing_or_blocked), 1)

    def test_load_missing_snapshot(self) -> None:
        loaded, err = load_snapshot("/nonexistent/snapshot.json")
        self.assertIsNone(loaded)
        self.assertIsNotNone(err)

    def test_eligible_files(self) -> None:
        files = [
            FileEntry("a.txt", 10, "a" * 64, "PROJECT_OWNED", True),
            FileEntry("b.zip", 100, "b" * 64, "RESTRICTED", False),
        ]
        snapshot = Snapshot(
            snapshot_id="s1",
            created_at="t",
            project_git_commit="c",
            source_provider="elvlin",
            source_revision="39",
            manifest_sha256="m",
            files=files,
            backup_destination="url",
            status="planned",
            authorization_status={},
            missing_or_blocked=[],
        )
        self.assertEqual(snapshot.eligible_count(), 1)
        self.assertEqual(snapshot.total_eligible_bytes(), 10)


class JournalTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_load_missing_journal(self) -> None:
        data, error = load_journal(os.path.join(self.work, "journal.json"))
        self.assertIsNone(error)
        self.assertEqual(data, {"snapshots": [], "operations": []})

    def test_save_and_load_journal(self) -> None:
        path = os.path.join(self.work, "journal.json")
        data = {"snapshots": [], "operations": []}
        err = save_journal(path, data)
        self.assertIsNone(err, err)
        loaded, err = load_journal(path)
        self.assertIsNone(err, err)
        self.assertEqual(loaded, data)

    def test_record_operation_and_snapshot(self) -> None:
        path = os.path.join(self.work, "journal.json")
        data, _ = load_journal(path)
        record_operation(data, "op-1", "snap-1", "backup", "pending", detail="starting")
        record_snapshot(data, "snap-1", "planned")
        err = save_journal(path, data)
        self.assertIsNone(err, err)

        loaded, _ = load_journal(path)
        self.assertEqual(len(loaded["operations"]), 1)
        self.assertEqual(loaded["operations"][0]["status"], "pending")
        self.assertEqual(len(loaded["snapshots"]), 1)
        self.assertEqual(get_latest_snapshot(loaded), "snap-1")

    def test_journal_summary(self) -> None:
        path = os.path.join(self.work, "journal.json")
        data, _ = load_journal(path)
        record_operation(data, "op-1", "s1", "backup", "uploaded")
        record_operation(data, "op-2", "s1", "verify", "verified")
        record_operation(data, "op-3", "s1", "backup", "failed")
        counts = journal_summary(data)
        self.assertEqual(counts["uploaded"], 1)
        self.assertEqual(counts["verified"], 1)
        self.assertEqual(counts["failed"], 1)


class DisasterRecoveryTests(unittest.TestCase):
    """Full backup -> verify -> restore cycle with synthetic fixtures.

    No network access. All git operations happen in temp directories.
    """

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.source_dir = os.path.join(self.work, "source")
        self.remote_dir = os.path.join(self.work, "remote-repo")   # bare backup remote
        self.backup_dir = os.path.join(self.work, "backup-repo")   # local working copy
        self.restore_dir = os.path.join(self.work, "restore-target")
        os.makedirs(self.source_dir)
        os.makedirs(self.remote_dir)
        os.makedirs(self.backup_dir)
        os.makedirs(self.restore_dir)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _git(self, args: list[str], cwd: str | None = None) -> subprocess.CompletedProcess:
        return subprocess.run(
            args,
            cwd=cwd or self.backup_dir,
            capture_output=True,
            text=True,
        )

    def _init_remote(self) -> None:
        """Create a bare remote repository."""
        subprocess.run(
            ["git", "init", "--bare", self.remote_dir],
            capture_output=True,
            text=True,
            check=True,
        )

    def _init_backup_repo(self) -> None:
        """Init local backup repo pointing at the bare remote."""
        self._git(["git", "init"])
        self._git(["git", "config", "user.name", "Test"])
        self._git(["git", "config", "user.email", "test@test.local"])
        self._git(["git", "remote", "add", "origin", self.remote_dir])

    def test_backup_verify_restore_text_files(self) -> None:
        """Synthetic text files: backup, verify, restore with SHA-256 match."""
        files = {
            "tools/synthetic_tool.py": b"print('synthetic tool')\n",
            "docs/synthetic_doc.md": b"# Synthetic Doc\n\nGenerated for DR test.\n",
            "content-local/sources/synthetic-registry.json": b'{"version":1}',
        }
        expected: dict[str, str] = {}
        for rel, content in files.items():
            make_synthetic_file(rel, content, self.source_dir)
            expected[rel] = sha256_of_bytes(content)

        self._init_remote()
        self._init_backup_repo()

        # Simulate backup: copy eligible files into backup repo and commit
        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        entries = []
        for rel, content in files.items():
            abs_path = os.path.join(self.source_dir, rel)
            entries.append(FileEntry(
                relative_path=rel,
                size_bytes=len(content),
                sha256=sha256_of_bytes(content),
                classification="PROJECT_OWNED",
                backup_eligible=True,
            ))
            uploader.stage_file(abs_path, rel)
        snapshot = Snapshot(
            snapshot_id="dr-test-1",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=entries,
            backup_destination=self.remote_dir,
            status="planned",
            authorization_status={"remote_backup": True},
            missing_or_blocked=[],
        )
        uploader.commit_snapshot(snapshot)
        self._git(["git", "push", "origin", "HEAD:main"])

        # Verify: all files present in backup repo with matching SHA-256
        restorer = BackupRestorer(self.remote_dir, self.backup_dir)
        for rel, exp_sha in expected.items():
            ok, err, actual_sha = restorer.restore_file(rel, self.restore_dir, exp_sha, overwrite=True)
            self.assertTrue(ok, f"Restore failed for {rel}: {err}")
            self.assertEqual(actual_sha, exp_sha, f"SHA-256 mismatch for {rel}")

        # All restored files exist and match
        for rel in files:
            restored_path = os.path.join(self.restore_dir, rel)
            self.assertTrue(os.path.isfile(restored_path), f"Missing restored file: {rel}")
            self.assertEqual(sha256_of_file(restored_path), expected[rel])

    def test_backup_verify_restore_binary_file(self) -> None:
        """Synthetic binary file (PNG): backup, verify, restore with SHA-256 match."""
        png_bytes = b"\x89PNG\r\n\x1a\n" + b"\x00" * 100 + b"IEND"
        rel = "game/assets/sprites/synthetic_pixel_atlas.png"
        expected_sha = sha256_of_bytes(png_bytes)
        make_synthetic_file(rel, png_bytes, self.source_dir)

        self._init_remote()
        self._init_backup_repo()

        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        entry = FileEntry(
            relative_path=rel,
            size_bytes=len(png_bytes),
            sha256=expected_sha,
            classification="PROJECT_OWNED",
            backup_eligible=True,
        )
        uploader.stage_file(os.path.join(self.source_dir, rel), rel)
        snapshot = Snapshot(
            snapshot_id="dr-test-2",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=[entry],
            backup_destination=self.remote_dir,
            status="planned",
            authorization_status={"remote_backup": True},
            missing_or_blocked=[],
        )
        uploader.commit_snapshot(snapshot)
        self._git(["git", "push", "origin", "HEAD:main"])

        restorer = BackupRestorer(self.remote_dir, self.backup_dir)
        ok, err, actual_sha = restorer.restore_file(rel, self.restore_dir, expected_sha, overwrite=True)
        self.assertTrue(ok, f"Restore failed: {err}")
        self.assertEqual(actual_sha, expected_sha, "SHA-256 mismatch for binary file")

        restored_path = os.path.join(self.restore_dir, rel)
        self.assertTrue(os.path.isfile(restored_path))
        self.assertEqual(sha256_of_file(restored_path), expected_sha)

    def test_restore_without_overwrite_preserves_existing(self) -> None:
        """Existing file with matching content is preserved without overwrite."""
        rel = "tools/synthetic_tool.py"
        content = b"print('original')\n"
        make_synthetic_file(rel, content, self.source_dir)
        expected_sha = sha256_of_bytes(content)

        self._init_remote()
        self._init_backup_repo()

        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        entry = FileEntry(
            relative_path=rel,
            size_bytes=len(content),
            sha256=expected_sha,
            classification="PROJECT_OWNED",
            backup_eligible=True,
        )
        uploader.stage_file(os.path.join(self.source_dir, rel), rel)
        snapshot = Snapshot(
            snapshot_id="dr-test-3",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=[entry],
            backup_destination=self.remote_dir,
            status="planned",
            authorization_status={"remote_backup": True},
            missing_or_blocked=[],
        )
        uploader.commit_snapshot(snapshot)
        self._git(["git", "push", "origin", "HEAD:main"])

        # Pre-existing file in restore target with same content
        make_synthetic_file(rel, content, self.restore_dir)

        restorer = BackupRestorer(self.remote_dir, self.backup_dir)
        ok, err, actual_sha = restorer.restore_file(rel, self.restore_dir, expected_sha, overwrite=False)
        self.assertTrue(ok, f"Restore should succeed for matching file: {err}")
        self.assertEqual(actual_sha, expected_sha)

    def test_restore_without_overwrite_rejects_different_content(self) -> None:
        """Existing file with different content is not overwritten."""
        rel = "tools/synthetic_tool.py"
        original = b"print('original')\n"
        different = b"print('different')\n"
        make_synthetic_file(rel, original, self.source_dir)
        expected_sha = sha256_of_bytes(original)

        self._init_remote()
        self._init_backup_repo()

        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        entry = FileEntry(
            relative_path=rel,
            size_bytes=len(original),
            sha256=expected_sha,
            classification="PROJECT_OWNED",
            backup_eligible=True,
        )
        uploader.stage_file(os.path.join(self.source_dir, rel), rel)
        snapshot = Snapshot(
            snapshot_id="dr-test-4",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=[entry],
            backup_destination=self.remote_dir,
            status="planned",
            authorization_status={"remote_backup": True},
            missing_or_blocked=[],
        )
        uploader.commit_snapshot(snapshot)
        self._git(["git", "push", "origin", "HEAD:main"])

        # Pre-existing file in restore target with different content
        make_synthetic_file(rel, different, self.restore_dir)

        restorer = BackupRestorer(self.remote_dir, self.backup_dir)
        ok, err, actual_sha = restorer.restore_file(rel, self.restore_dir, expected_sha, overwrite=False)
        self.assertFalse(ok, "Restore should fail when existing file differs")
        self.assertIsNotNone(err)
        self.assertNotEqual(actual_sha, expected_sha)


if __name__ == "__main__":
    unittest.main()
