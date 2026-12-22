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


class SecurityTests(unittest.TestCase):
    """Security: exclude credentials, caches, temp files, backup work dir."""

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

    def test_exclude_env_file_in_tools(self) -> None:
        """*.env inside tools/ must not be classified as project-owned."""
        self._write("tools/config.env", b"SECRET=abc123")
        result = classify_file(
            os.path.join(self.work, "tools/config.env"), self.work
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)

    def test_exclude_pem_file_in_tests(self) -> None:
        """*.pem inside tests/ must not be backed up."""
        self._write("tests/secret.pem", b"-----BEGIN PRIVATE KEY-----")
        result = classify_file(
            os.path.join(self.work, "tests/secret.pem"), self.work
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)

    def test_exclude_pycache(self) -> None:
        """__pycache__ files must be excluded."""
        self._write("tools/__pycache__/module.cpython-314.pyc", b"compiled")
        result = classify_file(
            os.path.join(self.work, "tools/__pycache__/module.cpython-314.pyc"),
            self.work,
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)

    def test_exclude_backup_work_dir(self) -> None:
        """.backup-work/ must be excluded from backup."""
        self._write(".backup-work/some-file.txt", b"backup temp")
        result = classify_file(
            os.path.join(self.work, ".backup-work/some-file.txt"), self.work
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)

    def test_exclude_tmp_file_in_docs(self) -> None:
        """*.tmp inside docs/ must be excluded."""
        self._write("docs/temp.tmp", b"temporary data")
        result = classify_file(
            os.path.join(self.work, "docs/temp.tmp"), self.work
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)

    def test_exclude_log_file(self) -> None:
        """*.log files must be excluded."""
        self._write("app.log", b"log data")
        result = classify_file(
            os.path.join(self.work, "app.log"), self.work
        )
        self.assertEqual(result.classification, "EXCLUDED")
        self.assertFalse(result.backup_eligible)


class PathTraversalTests(unittest.TestCase):
    """Restore must reject path traversal and symlink attacks."""

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.target = os.path.join(self.work, "target")
        os.makedirs(self.target)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_reject_path_traversal(self) -> None:
        """Restore must reject paths containing '..'."""
        restorer = BackupRestorer("https://example.com/backup.git", self.work)
        ok, err, _ = restorer.restore_file(
            "../../etc/passwd", self.target, "a" * 64, overwrite=True
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertIn("traversal", err.lower())

    def test_reject_absolute_path(self) -> None:
        """Restore must reject absolute paths."""
        restorer = BackupRestorer("https://example.com/backup.git", self.work)
        ok, err, _ = restorer.restore_file(
            "/etc/passwd", self.target, "a" * 64, overwrite=True
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertIn("absolute", err.lower())

    def test_reject_symlink_dest(self) -> None:
        """Restore must not overwrite existing symlinks."""
        restorer = BackupRestorer("https://example.com/backup.git", self.work)
        symlink_path = os.path.join(self.target, "evil_link")
        os.symlink("/etc/passwd", symlink_path)
        ok, err, _ = restorer.restore_file(
            "evil_link", self.target, "a" * 64, overwrite=False
        )
        self.assertFalse(ok)
        self.assertIsNotNone(err)
        self.assertIn("symlink", err.lower())


class SnapshotSanitizationTests(unittest.TestCase):
    """Snapshot manifest must exclude restricted/unknown-rights files."""

    def test_sanitized_excludes_restricted(self) -> None:
        """to_sanitized_dict must only include eligible files."""
        from backup.snapshot import Snapshot, FileEntry

        files = [
            FileEntry("tools/good.py", 10, "a" * 64, "PROJECT_OWNED", True),
            FileEntry("content-local/archives/elvlin/39/data.zip", 100, "b" * 64, "RESTRICTED", False),
            FileEntry("data/secret.dat", 50, "c" * 64, "UNKNOWN_RIGHTS", False),
        ]
        snapshot = Snapshot(
            snapshot_id="sanitized-test",
            created_at="2026-12-02T00:00:00Z",
            project_git_commit="abc123",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=files,
            backup_destination="url",
            status="planned",
            authorization_status={"remote_backup": True},
            missing_or_blocked=[
                {"path": "content-local/archives/elvlin/39/data.zip", "reason": "restricted"}
            ],
        )

        sanitized = snapshot.to_sanitized_dict()
        self.assertEqual(sanitized["eligible_count"], 1)
        self.assertEqual(len(sanitized["files"]), 1)
        self.assertEqual(sanitized["files"][0]["relative_path"], "tools/good.py")
        self.assertEqual(len(sanitized["missing_or_blocked"]), 1)


class FreshMachineRecoveryTests(unittest.TestCase):
    """Fresh-machine disaster recovery using a local mock remote.

    Simulates: no backup work dir, no journal, no snapshots. Only the remote
    backup repo is available.
    """

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.source_dir = os.path.join(self.work, "source")
        self.remote_dir = os.path.join(self.work, "remote-repo")
        self.backup_dir = os.path.join(self.work, "backup-repo")
        self.restore_dir = os.path.join(self.work, "restore-target")
        os.makedirs(self.source_dir)
        os.makedirs(self.remote_dir)
        os.makedirs(self.backup_dir)
        os.makedirs(self.restore_dir)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _git(self, args: list[str], cwd: str | None = None) -> subprocess.CompletedProcess:
        return subprocess.run(args, cwd=cwd or self.backup_dir, capture_output=True, text=True)

    def _init_remote(self) -> None:
        subprocess.run(["git", "init", "--bare", self.remote_dir], capture_output=True, text=True, check=True)

    def _init_backup_repo(self) -> None:
        self._git(["git", "init"])
        self._git(["git", "config", "user.name", "Test"])
        self._git(["git", "config", "user.email", "test@test.local"])
        self._git(["git", "remote", "add", "origin", self.remote_dir])

    def test_fresh_machine_recovery_full_cycle(self) -> None:
        """Full backup -> push -> fresh-machine restore -> verify SHA-256."""
        files = {
            "tools/synthetic_tool.py": b"print('synthetic tool')\n",
            "docs/synthetic_doc.md": b"# Synthetic Doc\n",
            "content-local/sources/registry.json": b'{"version":1}',
            "game/assets/sprites/synthetic_pixel_atlas.png": b"\x89PNG\r\n\x1a\nfake",
        }
        expected: dict[str, str] = {}
        for rel, content in files.items():
            make_synthetic_file(rel, content, self.source_dir)
            expected[rel] = sha256_of_bytes(content)

        self._init_remote()
        self._init_backup_repo()

        # --- Backup phase ---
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
            snapshot_id="fresh-test-1",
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
        remote_commit = uploader.get_head_commit()
        self.assertIsNotNone(remote_commit)
        snapshot.remote_commit = remote_commit

        # Upload sanitized manifest
        ok, err = uploader.upload_snapshot_manifest(snapshot)
        self.assertTrue(ok, f"Manifest upload failed: {err}")

        # --- Fresh-machine recovery phase (simulate new machine) ---
        # Remove backup work dir to simulate fresh machine
        import shutil as _shutil
        _shutil.rmtree(self.backup_dir)
        os.makedirs(self.backup_dir)

        restorer = BackupRestorer(self.remote_dir, self.backup_dir)
        ok, err = restorer.init_backup_repo()
        self.assertTrue(ok, f"Fresh-machine repo init failed: {err}")

        # Fetch snapshot manifest from remote
        uploader2 = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        manifest, merr = uploader2.get_remote_snapshot_manifest("fresh-test-1")
        self.assertIsNone(merr, f"Manifest fetch failed: {merr}")
        self.assertEqual(manifest["snapshot_id"], "fresh-test-1")

        # Reconstruct Snapshot from manifest
        manifest_files = []
        for fdata in manifest.get("files", []):
            manifest_files.append(FileEntry(
                relative_path=fdata["relative_path"],
                size_bytes=fdata["size_bytes"],
                sha256=fdata["sha256"],
                classification=fdata.get("classification", "PROJECT_OWNED"),
                backup_eligible=fdata.get("backup_eligible", True),
                reason=fdata.get("reason"),
            ))
        recovered_snapshot = Snapshot(
            snapshot_id=manifest["snapshot_id"],
            created_at=manifest["created_at"],
            project_git_commit=manifest.get("project_git_commit", ""),
            source_provider=manifest.get("source_provider", "synthetic"),
            source_revision=manifest.get("source_revision", "1"),
            manifest_sha256=manifest.get("manifest_sha256", ""),
            files=manifest_files,
            backup_destination=manifest.get("backup_destination", self.remote_dir),
            status=manifest.get("status", "planned"),
            authorization_status=manifest.get("authorization_status", {}),
            missing_or_blocked=manifest.get("missing_or_blocked", []),
            remote_commit=manifest.get("remote_commit"),
        )

        # Restore from remote commit
        commit_ref = recovered_snapshot.remote_commit
        ok, failures, restored_bytes = restorer.restore_snapshot(
            recovered_snapshot, self.restore_dir, overwrite=True, commit_ref=commit_ref
        )
        self.assertTrue(ok, f"Fresh-machine restore failed: {failures}")

        # Verify SHA-256 of every restored file
        for rel, exp_sha in expected.items():
            restored_path = os.path.join(self.restore_dir, rel)
            self.assertTrue(os.path.isfile(restored_path), f"Missing: {rel}")
            actual_sha = sha256_of_file(restored_path)
            self.assertEqual(actual_sha, exp_sha, f"SHA-256 mismatch: {rel}")


class ProviderManifestEligibilityTests(unittest.TestCase):
    """V2.01E: all five provider recovery manifests are backup-eligible."""

    PROVIDER_MANIFESTS = (
        "content-local/sources/elvlin/39/latest.json",
        "content-local/sources/aenigmatic-gl/9572737/latest.json",
        "content-local/sources/aenigmatic-jp/ea7d9fa/latest.json",
        "content-local/sources/danugore/ce7d98a/latest.json",
        "content-local/sources/danugore/ce7d98a/gl_latest.json",
        "content-local/sources/danugore/ce7d98a/jp_latest.json",
        "content-local/sources/daddyraegen/manifest.json",
        "content-local/sources/daddyraegen/f82d603-integrity.json",
        "content-local/sources/registry.json",
        "content-local/sources/journal.json",
    )

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _classify(self, rel: str) -> ClassificationResult:
        path = os.path.join(self.work, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(b"{}")
        return classify_file(path, self.work)

    def test_all_provider_manifests_eligible(self) -> None:
        for rel in self.PROVIDER_MANIFESTS:
            result = self._classify(rel)
            self.assertEqual(
                result.classification, "SAFE_METADATA", f"{rel}: {result.classification}"
            )
            self.assertTrue(result.backup_eligible, rel)

    def test_snapshot_manifests_not_payload_eligible(self) -> None:
        # V2.01F: local snapshot manifests are excluded from the backup
        # payload to prevent recursive snapshot-of-snapshot growth. Remote
        # sanitized manifests are written by the uploader instead.
        snap = self._classify("content-local/sources/snapshots/abc.json")
        self.assertFalse(snap.backup_eligible)
        nested = self._classify("content-local/sources/snapshots/sub/abc.json")
        self.assertFalse(nested.backup_eligible)
        non_json = self._classify("content-local/sources/snapshots/abc.txt")
        self.assertFalse(non_json.backup_eligible)

    def test_safe_metadata_content_validation(self) -> None:
        # Non-JSON content on an allowlisted path must not be eligible.
        path = os.path.join(
            self.work, "content-local/sources/registry.json"
        )
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(b"this is not json")
        entries = scan_directory(self.work)
        entry = next(e for e in entries if e.relative_path.endswith("registry.json"))
        self.assertFalse(entry.backup_eligible)
        self.assertIn("validation failed", entry.reason or "")

    def test_safe_metadata_rejects_secret_fields(self) -> None:
        path = os.path.join(
            self.work, "content-local/sources/journal.json"
        )
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as handle:
            json.dump({"entries": [{"password": "hunter2"}]}, handle)
        entries = scan_directory(self.work)
        entry = next(e for e in entries if e.relative_path.endswith("journal.json"))
        self.assertFalse(entry.backup_eligible)

    def test_safe_metadata_accepts_valid_manifest(self) -> None:
        path = os.path.join(
            self.work, "content-local/sources/registry.json"
        )
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as handle:
            json.dump({"providers": {"x": {"license": "MIT"}}}, handle)
        entries = scan_directory(self.work)
        entry = next(e for e in entries if e.relative_path.endswith("registry.json"))
        self.assertTrue(entry.backup_eligible)

    def test_unlisted_sources_files_not_eligible(self) -> None:
        for rel in (
            "content-local/sources/unknown-provider/latest.json",
            "content-local/sources/daddyraegen/other-file.json",
            "content-local/sources/backup-dump.sql",
        ):
            result = self._classify(rel)
            self.assertFalse(result.backup_eligible, rel)

    def test_live_backup_journal_not_eligible(self) -> None:
        # backup-journal.json mutates during every backup run, so it can
        # never be consistently snapshotted; it must stay local-only.
        result = self._classify("content-local/sources/backup-journal.json")
        self.assertFalse(result.backup_eligible)

    def test_third_party_payload_still_restricted(self) -> None:
        result = self._classify("content-local/archives/daddyraegen/f82d603/data.json")
        self.assertEqual(result.classification, "RESTRICTED")
        self.assertFalse(result.backup_eligible)


class RecoveryIndexConsistencyTests(unittest.TestCase):
    """V2.01E: recovery index dedupes snapshot IDs and keeps best status."""

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.source_dir = os.path.join(self.work, "source")
        self.remote_dir = os.path.join(self.work, "remote-repo")
        self.backup_dir = os.path.join(self.work, "backup-repo")
        os.makedirs(self.source_dir)
        os.makedirs(self.remote_dir)
        os.makedirs(self.backup_dir)
        subprocess.run(["git", "init", "--bare", self.remote_dir], check=True, capture_output=True)
        subprocess.run(["git", "init"], cwd=self.backup_dir, check=True, capture_output=True)
        for args in (
            ["git", "config", "user.name", "Test"],
            ["git", "config", "user.email", "test@test.local"],
            ["git", "remote", "add", "origin", self.remote_dir],
        ):
            subprocess.run(args, cwd=self.backup_dir, check=True, capture_output=True)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _snapshot(self, sid: str, status: str, created: str) -> Snapshot:
        return Snapshot(
            snapshot_id=sid,
            created_at=created,
            project_git_commit="abc",
            source_provider="synthetic",
            source_revision="1",
            manifest_sha256="m" * 64,
            files=[],
            backup_destination=self.remote_dir,
            status=status,
            authorization_status={},
            missing_or_blocked=[],
        )

    def test_index_dedupes_and_prefers_verified(self) -> None:
        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        snaps = [
            self._snapshot("snap-1", "planned", "2026-01-01T00:00:00Z"),
            self._snapshot("snap-1", "uploaded", "2026-01-01T00:00:00Z"),
            self._snapshot("snap-1", "verified", "2026-01-01T00:00:00Z"),
            self._snapshot("snap-2", "verified", "2026-01-02T00:00:00Z"),
        ]
        ok, err = uploader.upload_recovery_index(snaps)
        self.assertTrue(ok, err)
        index_path = os.path.join(self.backup_dir, "recovery-index.json")
        with open(index_path) as handle:
            index = json.load(handle)
        ids = [s["snapshot_id"] for s in index["snapshots"]]
        self.assertEqual(sorted(ids), ["snap-1", "snap-2"])
        statuses = {s["snapshot_id"]: s["status"] for s in index["snapshots"]}
        self.assertEqual(statuses["snap-1"], "verified")
        # Idempotent rerun produces the same deduplicated index
        ok, err = uploader.upload_recovery_index(snaps)
        self.assertTrue(ok, err)
        with open(index_path) as handle:
            index2 = json.load(handle)
        self.assertEqual(
            [s["snapshot_id"] for s in index2["snapshots"]],
            [s["snapshot_id"] for s in index["snapshots"]],
        )

    def test_index_streams_independent_summaries(self) -> None:
        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)

        def journal():
            # Reuse one mutable object. The index must capture each summary
            # before advancing to the next manifest.
            snap = self._snapshot("later", "verified", "2026-01-02")
            yield snap
            snap.snapshot_id = "earlier"
            snap.created_at = "2026-01-01"
            yield snap

        ok, err = uploader.upload_recovery_index(journal())
        self.assertTrue(ok, err)
        path = os.path.join(self.backup_dir, "recovery-index.json")
        self.assertFalse(uploader.upload_recovery_index(iter(()))[0])
        with open(path) as handle:
            index = json.load(handle)
        self.assertEqual(index["created_at"], "2026-01-02")
        self.assertEqual([s["snapshot_id"] for s in index["snapshots"]], ["earlier", "later"])
        for entry in index["snapshots"]:
            self.assertNotIn("files", entry)
            self.assertNotIn("missing_or_blocked", entry)
            self.assertEqual(entry["eligible_count"], 0)

    def test_commit_snapshot_tolerates_nothing_to_commit(self) -> None:
        # V2.01F: git prints "nothing to commit" to stdout; an idempotent
        # rerun with zero staged changes must not fail the backup.
        uploader = BackupUploader(self.source_dir, self.remote_dir, self.backup_dir)
        snap = self._snapshot("snap-empty", "planned", "2026-01-01T00:00:00Z")
        ok, err = uploader.commit_snapshot(snap)
        self.assertTrue(ok, err)


class SyncWithRemoteTests(unittest.TestCase):
    """V2.01E: backup work repo fast-forwards to remote before upload."""

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.work = self.temp.name
        self.remote_dir = os.path.join(self.work, "remote.git")
        self.backup_dir = os.path.join(self.work, "backup")
        self.other_dir = os.path.join(self.work, "other")
        subprocess.run(["git", "init", "--bare", self.remote_dir], check=True, capture_output=True)
        subprocess.run(["git", "clone", self.remote_dir, self.backup_dir], check=True, capture_output=True)
        subprocess.run(["git", "clone", self.remote_dir, self.other_dir], check=True, capture_output=True)
        for d in (self.backup_dir, self.other_dir):
            subprocess.run(["git", "config", "user.name", "T"], cwd=d, check=True)
            subprocess.run(["git", "config", "user.email", "t@t"], cwd=d, check=True)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _commit_file(self, directory: str, name: str, content: bytes) -> None:
        path = os.path.join(directory, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(content)
        subprocess.run(["git", "add", "-f", name], cwd=directory, check=True)
        subprocess.run(["git", "commit", "-m", name], cwd=directory, check=True, capture_output=True)
        subprocess.run(["git", "push", "origin", "HEAD:main"], cwd=directory, check=True, capture_output=True)

    def test_sync_fast_forwards_behind_repo(self) -> None:
        # Remote starts empty; first commit lands via `other`
        self._commit_file(self.other_dir, "a.txt", b"a")
        uploader = BackupUploader(self.work, self.remote_dir, self.backup_dir)
        ok, err = uploader.sync_with_remote()
        self.assertTrue(ok, err)
        self.assertTrue(os.path.isfile(os.path.join(self.backup_dir, "a.txt")))
        # In-sync state is a no-op success
        ok, err = uploader.sync_with_remote()
        self.assertTrue(ok, err)
        # Remote advances again; backup repo fast-forwards
        self._commit_file(self.other_dir, "b.txt", b"b")
        ok, err = uploader.sync_with_remote()
        self.assertTrue(ok, err)
        self.assertTrue(os.path.isfile(os.path.join(self.backup_dir, "b.txt")))


if __name__ == "__main__":
    unittest.main()
