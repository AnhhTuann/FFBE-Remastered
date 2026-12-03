"""Backup uploader for remote storage.

Uploads eligible project-owned and safe-metadata files to the private backup
repository using Git. Does not use Git LFS or ordinary Git for multi-gigabyte
archives — those remain local only.

All transfers are SHA-256 verified. Uploads are idempotent: re-uploading an
already-verified file is a no-op.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from typing import Any, Dict, List, Optional, Tuple

from .snapshot import FileEntry, Snapshot


class UploadError(Exception):
    """Raised when a backup upload fails."""


def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


class BackupUploader:
    """Manages backup uploads to a private Git repository."""

    def __init__(
        self,
        repo_dir: str,
        backup_repo_url: str,
        backup_work_dir: str,
        remote_name: str = "origin",
        remote_branch: str = "main",
    ) -> None:
        self.repo_dir = repo_dir
        self.backup_repo_url = backup_repo_url
        self.backup_work_dir = backup_work_dir
        self.remote_name = remote_name
        self.remote_branch = remote_branch
        self._backup_git_dir = os.path.join(backup_work_dir, ".git")

    def _run(
        self,
        args: List[str],
        cwd: Optional[str] = None,
        check: bool = False,
        text: bool = True,
    ) -> Tuple[int, str, str]:
        """Run a command and return (returncode, stdout, stderr).

        When ``text`` is False, stdout/stderr are returned as raw bytes.
        """
        try:
            result = subprocess.run(
                args,
                cwd=cwd or self.backup_work_dir,
                capture_output=True,
                text=text,
                timeout=120,
            )
            if text:
                return result.returncode, result.stdout.strip(), result.stderr.strip()
            return result.returncode, result.stdout, result.stderr
        except (OSError, subprocess.TimeoutExpired) as exc:
            return 1, b"" if not text else "", f"{type(exc).__name__}: {exc}"

    def verify_repo_identity(self) -> Tuple[bool, Optional[str]]:
        """Verify the backup remote URL matches the expected repository.

        Returns (ok, error_message). Does not check privacy (Git over HTTPS
        cannot reveal repo visibility without the GitHub API); callers must
        confirm the repo is private via the GitHub UI or API before uploading.
        """
        rc, out, err = self._run(["git", "remote", "get-url", self.remote_name])
        if rc != 0:
            return False, f"no remote '{self.remote_name}' configured: {err}"
        if self.backup_repo_url not in out:
            return False, (
                f"remote URL mismatch: expected {self.backup_repo_url}, "
                f"got {out.strip()}"
            )
        return True, None

    def init_backup_repo(self) -> Tuple[bool, Optional[str]]:
        """Initialize the local backup Git repository and add the remote."""
        if os.path.isdir(self._backup_git_dir):
            # Remote already configured?
            rc, out, err = self._run(["git", "remote", "get-url", self.remote_name])
            if rc == 0 and self.backup_repo_url in out:
                return True, None
            # Update remote
            rc, _, err = self._run(
                ["git", "remote", "set-url", self.remote_name, self.backup_repo_url]
            )
            if rc != 0:
                return False, err
            return True, None

        try:
            os.makedirs(self.backup_work_dir, exist_ok=True)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, out, err = self._run(["git", "init"])
        if rc != 0:
            return False, err

        rc, _, err = self._run(
            ["git", "remote", "add", self.remote_name, self.backup_repo_url]
        )
        if rc != 0:
            return False, err

        return True, None

    def fetch_remote(self) -> Tuple[bool, Optional[str]]:
        """Fetch the latest refs from the remote without force operations.

        Safe on fresh machines: only fetches, never resets or force-pushes.
        """
        rc, _, err = self._run(["git", "fetch", self.remote_name])
        if rc != 0:
            return False, err
        return True, None

    def sync_with_remote(self) -> Tuple[bool, Optional[str]]:
        """Fetch remote and fast-forward local HEAD when behind.

        Never force-pushes or rewrites history: only ``git merge --ff-only``
        is used, so a diverged local backup repo fails safely instead of
        being reset.
        """
        ok, err = self.fetch_remote()
        if not ok:
            return False, err
        remote_ref = f"{self.remote_name}/{self.remote_branch}"
        rc, remote_sha, _ = self._run(["git", "rev-parse", "--verify", remote_ref])
        if rc != 0 or not remote_sha:
            return True, None  # remote has no commits yet; nothing to sync
        head = self.get_head_commit()
        if head is None:
            # Fresh local repo: adopt the remote branch tip directly. Safe
            # because no local commits exist to rewrite.
            rc, _, err = self._run(
                ["git", "checkout", "-B", self.remote_branch, remote_ref]
            )
            if rc != 0:
                return False, f"cannot adopt remote branch {remote_ref}: {err}"
            return True, None
        if head == remote_sha:
            return True, None
        rc, _, err = self._run(["git", "merge", "--ff-only", remote_ref])
        if rc != 0:
            # "Already up to date" also exits 0; non-ff divergence fails here
            return False, f"cannot fast-forward to {remote_ref}: {err}"
        return True, None

    def get_remote_head_commit(self) -> Optional[str]:
        """Return the commit SHA of the remote's default branch HEAD.

        Returns None if the remote has no commits yet.
        """
        ref = f"refs/remotes/{self.remote_name}/{self.remote_branch}"
        rc, out, _ = self._run(["git", "rev-parse", ref])
        if rc != 0:
            # Try origin/main fallback
            ref = f"refs/remotes/{self.remote_name}/main"
            rc, out, _ = self._run(["git", "rev-parse", ref])
            if rc != 0:
                return None
        return out.strip() if out.strip() else None

    def is_file_uploaded(self, relative_path: str, ref: str = "HEAD") -> bool:
        """Check whether a file exists in the backup repo at ``ref``."""
        rc, out, _ = self._run(
            ["git", "ls-tree", "-r", "--name-only", ref, relative_path]
        )
        return rc == 0 and relative_path in out.splitlines()

    def get_remote_sha256(self, relative_path: str, ref: str = "HEAD") -> Optional[str]:
        """Get the SHA-256 of a file in the backup repo at ``ref``."""
        rc, out, _ = self._run(
            ["git", "show", f"{ref}:{relative_path}"], text=False
        )
        if rc != 0:
            return None

        digest = hashlib.sha256()
        digest.update(out)
        return digest.hexdigest()

    def stage_file(
        self, local_path: str, relative_path: str
    ) -> Tuple[bool, Optional[str]]:
        """Copy a file into the backup work tree and stage it."""
        dest = os.path.join(self.backup_work_dir, relative_path)
        try:
            os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
            shutil.copy2(local_path, dest)
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, _, err = self._run(["git", "add", "-f", relative_path])
        if rc != 0:
            return False, err
        return True, None

    def commit_snapshot(
        self, snapshot: Snapshot, message: Optional[str] = None
    ) -> Tuple[bool, Optional[str]]:
        """Commit staged files to the backup repo."""
        if message is None:
            message = f"backup: snapshot {snapshot.snapshot_id[:8]} ({snapshot.created_at})"

        rc, out, err = self._run(["git", "-c", "user.name=FFBE Backup", "-c", "user.email=backup@ffbe.local", "commit", "-m", message])
        if rc != 0:
            # "nothing to commit" is not an error (git prints it to stdout)
            if "nothing to commit" in (out or "") or "nothing to commit" in (err or ""):
                return True, None
            return False, err or out
        return True, None

    def push(self) -> Tuple[bool, Optional[str]]:
        """Push committed changes to the remote backup repo.

        Never force pushes. Pushes to ``{remote_name}/{remote_branch}``.
        """
        rc, out, err = self._run(["git", "push", self.remote_name, f"HEAD:{self.remote_branch}"])
        if rc != 0:
            return False, err
        return True, None

    def get_head_commit(self) -> Optional[str]:
        """Return the local HEAD commit SHA, or None if no commits exist."""
        rc, out, _ = self._run(["git", "rev-parse", "HEAD"])
        if rc != 0:
            return None
        return out.strip() if out.strip() else None

    def upload_eligible(
        self,
        eligible_files: List[FileEntry],
        snapshot: Snapshot,
        max_retries: int = 3,
        check_ref: str = "HEAD",
    ) -> Tuple[bool, List[Dict[str, str]], int]:
        """Upload all eligible files to the backup repo.

        ``check_ref`` is the Git ref used for already-uploaded detection
        (local ``HEAD`` during upload; the fetched remote ref when verifying
        without staging).

        Returns ``(ok, failures, uploaded_bytes)``.
        """
        failures: List[Dict[str, str]] = []
        uploaded_bytes = 0
        skipped = 0

        for entry in eligible_files:
            local_path = os.path.join(self.repo_dir, entry.relative_path)

            if not os.path.isfile(local_path):
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "local file not found",
                    }
                )
                continue

            # Skip if already uploaded and unchanged
            if self.is_file_uploaded(entry.relative_path, ref=check_ref):
                remote_sha = self.get_remote_sha256(entry.relative_path, ref=check_ref)
                local_sha = entry.sha256
                if remote_sha == local_sha:
                    skipped += 1
                    continue
                # Local file changed since last upload — re-stage it

            # Stage the file
            ok, err = self.stage_file(local_path, entry.relative_path)
            if not ok:
                failures.append({"path": entry.relative_path, "reason": err or "stage failed"})
                continue

            uploaded_bytes += entry.size_bytes

        # Commit all staged files
        ok, err = self.commit_snapshot(snapshot)
        if not ok:
            failures.append({"path": "snapshot", "reason": err or "commit failed"})

        # Push to remote (never force push)
        ok, err = self.push()
        if not ok:
            failures.append({"path": "snapshot", "reason": err or "push failed"})

        # Record remote commit after successful push
        remote_commit = self.get_head_commit()
        if remote_commit:
            snapshot.remote_commit = remote_commit

        ok = len(failures) == 0
        return ok, failures, uploaded_bytes

    def upload_snapshot_manifest(self, snapshot: Snapshot) -> Tuple[bool, Optional[str]]:
        """Upload a sanitized snapshot manifest to the backup repo.

        The manifest contains only eligible files (no restricted content)
        and the remote commit SHA for snapshot discovery.
        """
        manifest_path = os.path.join(
            self.backup_work_dir,
            "snapshots",
            f"{snapshot.snapshot_id}.json",
        )
        try:
            os.makedirs(os.path.dirname(manifest_path), exist_ok=True)
            with open(manifest_path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(snapshot.to_sanitized_json())
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        # Stage and commit the manifest
        rc, _, err = self._run(["git", "add", "-f", f"snapshots/{snapshot.snapshot_id}.json"])
        if rc != 0:
            return False, err

        message = f"backup: snapshot manifest {snapshot.snapshot_id[:8]}"
        rc, out, err = self._run(["git", "-c", "user.name=FFBE Backup", "-c", "user.email=backup@ffbe.local", "commit", "-m", message])
        if rc != 0:
            if "nothing to commit" in (out or "") or "nothing to commit" in (err or ""):
                return True, None
            return False, err or out

        rc, _, err = self._run(["git", "push", self.remote_name, f"HEAD:{self.remote_branch}"])
        if rc != 0:
            return False, err

        # Update remote commit after manifest push
        remote_commit = self.get_head_commit()
        if remote_commit:
            snapshot.remote_commit = remote_commit

        return True, None

    def upload_recovery_index(self, snapshots: List[Snapshot]) -> Tuple[bool, Optional[str]]:
        """Upload a recovery index listing all snapshots for discovery.

        Enables snapshot discovery from the remote repo without any local
        journal or snapshot directory.
        """
        # Dedupe by snapshot_id: the journal may record the same snapshot
        # more than once (planned, uploaded, verified). Keep the entry with
        # the most advanced status so the index never lists duplicates.
        status_rank = {"failed": 0, "planned": 1, "uploaded": 2,
                       "verification_failed": 2, "verified": 3}
        by_id: Dict[str, Snapshot] = {}
        for snap in snapshots:
            existing = by_id.get(snap.snapshot_id)
            if existing is None or status_rank.get(snap.status, 0) >= status_rank.get(
                existing.status, 0
            ):
                by_id[snap.snapshot_id] = snap
        ordered = sorted(by_id.values(), key=lambda s: s.created_at)

        index_entries = []
        for snap in ordered:
            index_entries.append(
                {
                    "snapshot_id": snap.snapshot_id,
                    "created_at": snap.created_at,
                    "remote_commit": snap.remote_commit,
                    "project_git_commit": snap.project_git_commit,
                    "source_provider": snap.source_provider,
                    "source_revision": snap.source_revision,
                    "manifest_sha256": snap.manifest_sha256,
                    "backup_destination": snap.backup_destination,
                    "status": snap.status,
                    "eligible_count": snap.eligible_count(),
                    "total_eligible_bytes": snap.total_eligible_bytes(),
                }
            )

        index = {
            "created_at": ordered[-1].created_at if ordered else "",
            "snapshots": index_entries,
        }

        index_path = os.path.join(self.backup_work_dir, "recovery-index.json")
        try:
            with open(index_path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(json.dumps(index, indent=2, ensure_ascii=False, sort_keys=True))
        except OSError as exc:
            return False, f"{type(exc).__name__}: {exc}"

        rc, _, err = self._run(["git", "add", "-f", "recovery-index.json"])
        if rc != 0:
            return False, err

        message = "backup: recovery index update"
        rc, out, err = self._run(["git", "-c", "user.name=FFBE Backup", "-c", "user.email=backup@ffbe.local", "commit", "-m", message])
        if rc != 0:
            if "nothing to commit" in (out or "") or "nothing to commit" in (err or ""):
                return True, None
            return False, err or out

        rc, _, err = self._run(["git", "push", self.remote_name, f"HEAD:{self.remote_branch}"])
        if rc != 0:
            return False, err

        remote_commit = self.get_head_commit()
        if remote_commit:
            for snap in snapshots:
                if snap.remote_commit is None:
                    snap.remote_commit = remote_commit

        return True, None

    def verify_upload(
        self,
        eligible_files: List[FileEntry],
        ref: Optional[str] = None,
    ) -> Tuple[bool, List[Dict[str, str]]]:
        """Verify that all eligible files exist in the remote backup.

        Fetches from remote first, then verifies against the remote commit
        (not local HEAD). Never treats local Git HEAD as remote verification.

        ``ref`` may be a commit SHA (e.g. a snapshot's ``remote_commit``) to
        verify a point-in-time snapshot instead of the branch tip.
        """
        # Always fetch from remote before verifying
        fetch_ok, fetch_err = self.fetch_remote()
        if not fetch_ok:
            return False, [{"path": "remote", "reason": f"cannot fetch from remote: {fetch_err}"}]

        failures: List[Dict[str, str]] = []

        # Use the remote branch ref, not local HEAD
        remote_ref = ref or f"refs/remotes/{self.remote_name}/{self.remote_branch}"

        for entry in eligible_files:
            if not self.is_file_uploaded(entry.relative_path, ref=remote_ref):
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "not found in remote backup",
                    }
                )
                continue

            # Verify content matches by downloading from remote ref
            rc, out, _ = self._run(["git", "show", f"{remote_ref}:{entry.relative_path}"], text=False)
            if rc != 0:
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "cannot read from remote",
                    }
                )
                continue

            # Compare SHA-256 of remote content with local
            digest = hashlib.sha256()
            digest.update(out)
            remote_sha = digest.hexdigest()
            if remote_sha != entry.sha256:
                failures.append(
                    {
                        "path": entry.relative_path,
                        "reason": "SHA-256 mismatch with remote content",
                    }
                )

        return len(failures) == 0, failures

    def list_remote_snapshots(self) -> Tuple[bool, List[Dict[str, Any]], Optional[str]]:
        """List all snapshots discoverable from the remote backup repo.

        Fetches from remote and reads the recovery-index.json if present,
        falling back to scanning the snapshots/ directory.
        """
        fetch_ok, fetch_err = self.fetch_remote()
        if not fetch_ok:
            return False, [], f"cannot fetch from remote: {fetch_err}"

        # Try recovery index first
        rc, out, _ = self._run(["git", "show", f"{self.remote_name}/{self.remote_branch}:recovery-index.json"], text=False)
        if rc == 0:
            try:
                index = json.loads(out.decode("utf-8"))
                return True, index.get("snapshots", []), None
            except (json.JSONDecodeError, UnicodeDecodeError):
                pass

        # Fall back to scanning snapshots directory
        rc, out, _ = self._run(["git", "ls-tree", "-r", "--name-only", f"{self.remote_name}/{self.remote_branch}", "snapshots/"])
        if rc != 0:
            return False, [], f"cannot list remote snapshots: {out}"

        snapshots: List[Dict[str, Any]] = []
        for line in out.splitlines():
            if line.endswith(".json"):
                snap_id = os.path.basename(line)[:-5]
                snapshots.append({"snapshot_id": snap_id, "manifest_path": line})

        return True, snapshots, None

    def get_remote_snapshot_manifest(
        self, snapshot_id: str
    ) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
        """Fetch a sanitized snapshot manifest from the remote backup repo."""
        rc, out, _ = self._run(
            ["git", "show", f"{self.remote_name}/{self.remote_branch}:snapshots/{snapshot_id}.json"], text=False
        )
        if rc != 0:
            return None, f"snapshot {snapshot_id} not found in remote backup"
        try:
            return json.loads(out.decode("utf-8")), None
        except (json.JSONDecodeError, UnicodeDecodeError) as exc:
            return None, f"invalid snapshot manifest: {exc}"
