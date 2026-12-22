"""Backup and disaster recovery CLI.

Entry point for the V2.01B.2 backup system:

    python3 tools/backup/cli.py plan
    python3 tools/backup/cli.py backup
    python3 tools/backup/cli.py status
    python3 tools/backup/cli.py verify
    python3 tools/backup/cli.py restore
    python3 tools/backup/cli.py restore-plan
    python3 tools/backup/cli.py snapshots
    python3 tools/backup/cli.py remote-snapshots
    python3 tools/backup/cli.py fresh-machine-recovery
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from typing import Any, Dict, Iterator, List, Optional

# Ensure tools is importable
_TOOLS_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if _TOOLS_ROOT not in sys.path:
    sys.path.insert(0, _TOOLS_ROOT)

from backup.scanner import (  # noqa: E402
    scan_directory,
    classification_summary,
    eligible_files,
    restricted_files,
)
from backup.snapshot import (  # noqa: E402
    create_snapshot,
    save_snapshot,
    load_snapshot,
    Snapshot,
    FileEntry,
)
from backup.journal import (  # noqa: E402
    load_journal,
    save_journal,
    record_operation,
    record_snapshot,
    get_latest_snapshot,
    summary as journal_summary,
    PENDING,
    UPLOADED,
    VERIFIED,
    FAILED,
)
from backup.uploader import BackupUploader  # noqa: E402
from backup.restore import BackupRestorer  # noqa: E402

DEFAULT_REPO_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_BACKUP_REPO_URL = "https://github.com/AnhhTuann/FFBE-Remastered-Data"
DEFAULT_BACKUP_WORK_DIR = os.path.join(DEFAULT_REPO_DIR, ".backup-work")
DEFAULT_JOURNAL_PATH = os.path.join(DEFAULT_REPO_DIR, "content-local", "sources", "backup-journal.json")
DEFAULT_SNAPSHOTS_DIR = os.path.join(DEFAULT_REPO_DIR, "content-local", "sources", "snapshots")
DEFAULT_MANIFEST_PATH = os.path.join(DEFAULT_REPO_DIR, "content-local", "sources", "elvlin", "39", "latest.json")


def _fmt_size(num: int) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if num < 1024:
            return f"{num:.2f} {unit}"
        num /= 1024
    return f"{num:.2f} PB"


def _default_authorization() -> Dict[str, bool]:
    return {
        "local_acquisition": True,
        "local_inspection": True,
        "local_backup": True,
        "remote_backup": False,  # Not yet authorized for third-party content
        "runtime_usage": False,
        "redistribution": False,
    }


def _git_commit(repo_dir: str) -> str:
    import subprocess

    try:
        result = subprocess.run(
            ["git", "-C", repo_dir, "rev-parse", "HEAD"],
            capture_output=True, text=True, timeout=10,
        )
        if result.returncode == 0:
            return result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return ""


def cmd_plan(args: argparse.Namespace) -> int:
    """Dry-run: show what would be backed up without uploading anything."""
    repo_dir = args.repo_dir
    manifest_path = args.manifest

    authorization = _default_authorization()

    entries = scan_directory(repo_dir, authorization=authorization)
    summary = classification_summary(entries)
    elig = eligible_files(entries)
    restr = restricted_files(entries)

    print("=== BACKUP PLAN (dry-run, no upload) ===")
    print(f"Repository: {repo_dir}")
    print(f"Backup destination: {args.backup_repo_url}")
    print()
    print("=== Classification summary ===")
    for cls, info in sorted(summary.items()):
        print(f"  {cls}: {info['count']} files, {_fmt_size(info['bytes'])} total, {_fmt_size(info['eligible_bytes'])} eligible")
    print()
    print(f"Total files scanned: {len(entries)}")
    print(f"Backup-eligible files: {len(elig)}")
    print(f"Total eligible bytes: {_fmt_size(sum(e.size_bytes for e in elig))}")
    print(f"Restricted/blocked files: {len(restr)}")
    print()
    print("=== Eligible files ===")
    for entry in elig:
        print(f"  {entry.relative_path} ({_fmt_size(entry.size_bytes)}) [{entry.classification}]")
    print()
    print("=== Restricted/blocked files (not backed up) ===")
    for entry in restr[:20]:
        print(f"  {entry.relative_path} ({_fmt_size(entry.size_bytes)}) [{entry.classification}] — {entry.reason}")
    if len(restr) > 20:
        print(f"  ... and {len(restr) - 20} more")
    print()

    # Show snapshot that would be created
    manifest_sha = ""
    if os.path.isfile(manifest_path):
        import hashlib

        digest = hashlib.sha256()
        with open(manifest_path, "rb") as handle:
            while True:
                chunk = handle.read(1024 * 1024)
                if not chunk:
                    break
                digest.update(chunk)
        manifest_sha = digest.hexdigest()

    print("=== Snapshot metadata ===")
    print(f"  Source provider: elvlin")
    print(f"  Source revision: 39")
    print(f"  Manifest SHA-256: {manifest_sha}")
    print(f"  Remote backup: {'NOT AUTHORIZED' if not authorization['remote_backup'] else 'authorized'}")
    print()
    print("NOTE: Third-party Elvlin archives are NOT backed up remotely "
          "(no remote_backup permission). They can be re-acquired from the "
          "pinned source (https://github.com/Elvlin/exvius-offline).")
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    """Show backup journal status."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    print("=== BACKUP JOURNAL STATUS ===")
    print(f"Journal: {args.journal}")
    print()
    counts = journal_summary(journal)
    if counts:
        print("Operations by status:")
        for status, count in sorted(counts.items()):
            print(f"  {status}: {count}")
    else:
        print("No operations recorded.")

    snapshots = journal.get("snapshots", [])
    print(f"\nSnapshots: {len(snapshots)}")
    for snap in snapshots[-5:]:
        print(f"  {snap.get('snapshot_id', '?')[:8]} — {snap.get('status', '?')}")

    latest = get_latest_snapshot(journal)
    if latest:
        print(f"\nLatest snapshot: {latest[:8]}")
    else:
        print("\nNo snapshots recorded.")
    return 0


def cmd_backup(args: argparse.Namespace) -> int:
    """Perform a backup: scan, snapshot, upload, verify, persist manifest remotely."""
    repo_dir = args.repo_dir
    manifest_path = args.manifest

    # Verify backup repo identity before uploading
    uploader = BackupUploader(repo_dir, args.backup_repo_url, args.backup_work_dir)
    ok, err = uploader.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1

    ok, err = uploader.verify_repo_identity()
    if not ok:
        print(f"ERROR: backup repo identity verification failed: {err}")
        print("Confirm the remote repository is private and the URL is correct.")
        return 1

    # Sync local backup work tree with remote before incremental upload
    ok, err = uploader.sync_with_remote()
    if not ok:
        print(f"ERROR: cannot sync backup repo with remote: {err}")
        return 1

    # Load or create journal
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    # Authorization
    authorization = _default_authorization()

    # Scan directory
    print("Scanning directory for backup eligibility...")
    entries = scan_directory(repo_dir, authorization=authorization)
    elig = eligible_files(entries)
    restr = restricted_files(entries)

    # Build missing_or_blocked list
    missing_or_blocked = [
        {"path": e.relative_path, "reason": e.reason or "not eligible"}
        for e in restr
    ]

    # Create snapshot
    import uuid
    from datetime import datetime, timezone

    snapshot_id = str(uuid.uuid4())
    created_at = datetime.now(timezone.utc).isoformat()

    manifest_sha = ""
    if os.path.isfile(manifest_path):
        import hashlib

        digest = hashlib.sha256()
        with open(manifest_path, "rb") as handle:
            while True:
                chunk = handle.read(1024 * 1024)
                if not chunk:
                    break
                digest.update(chunk)
        manifest_sha = digest.hexdigest()

    snapshot = create_snapshot(
        repo_dir=repo_dir,
        manifest_path=manifest_path,
        backup_destination=args.backup_repo_url,
        authorization_status=authorization,
        missing_or_blocked=missing_or_blocked,
        scanned_files=entries,
        snapshot_id=snapshot_id,
    )

    # Save snapshot locally
    os.makedirs(args.snapshots_dir, exist_ok=True)
    snapshot_path = os.path.join(args.snapshots_dir, f"{snapshot_id}.json")
    err = save_snapshot(snapshot, snapshot_path)
    if err is not None:
        print(f"ERROR: cannot save snapshot: {err}")
        return 1

    record_snapshot(journal, snapshot_id, "planned")
    save_journal(args.journal, journal)
    print(f"Snapshot created: {snapshot_id[:8]} ({len(elig)} eligible files, {_fmt_size(sum(e.size_bytes for e in elig))})")

    # Record backup operation
    op_id = str(uuid.uuid4())
    record_operation(
        journal, op_id, snapshot_id, "backup", PENDING,
        detail=f"{len(elig)} eligible files",
    )
    save_journal(args.journal, journal)

    # Upload eligible files
    print(f"\nUploading {len(elig)} eligible files to {args.backup_repo_url}...")

    upload_ok, failures, uploaded_bytes = uploader.upload_eligible(elig, snapshot, max_retries=args.max_retries)

    if upload_ok:
        record_operation(journal, op_id, snapshot_id, "backup", UPLOADED, detail=f"{uploaded_bytes} bytes uploaded")
    else:
        record_operation(journal, op_id, snapshot_id, "backup", FAILED, detail=f"{len(failures)} failures")
    save_journal(args.journal, journal)

    # Update snapshot status and remote commit
    snapshot.status = "uploaded" if upload_ok else "failed"
    save_snapshot(snapshot, snapshot_path)

    if not upload_ok:
        print(f"\nBackup FAILED: {len(failures)} failures")
        for f in failures[:10]:
            print(f"  {f['path']}: {f['reason']}")
        return 1

    print(f"\nBackup uploaded: {_fmt_size(uploaded_bytes)} bytes")
    if snapshot.remote_commit:
        print(f"  Remote commit: {snapshot.remote_commit}")

    # Verify upload FIRST (fetch from remote, SHA-256 against remote ref)
    # so the published manifest and recovery index carry the final status.
    print("\nVerifying upload against remote...")
    verify_ok, verify_failures = uploader.verify_upload(elig)

    op_id2 = str(uuid.uuid4())
    if verify_ok:
        record_operation(journal, op_id2, snapshot_id, "verify", VERIFIED, detail="all files verified")
        snapshot.status = "verified"
        save_snapshot(snapshot, snapshot_path)
        record_snapshot(journal, snapshot_id, "verified")
        print("Verification: all files verified OK")
    else:
        record_operation(journal, op_id2, snapshot_id, "verify", FAILED, detail=f"{len(verify_failures)} failures")
        snapshot.status = "verification_failed"
        save_snapshot(snapshot, snapshot_path)
        print(f"Verification FAILED: {len(verify_failures)} failures")
        for f in verify_failures[:10]:
            print(f"  {f['path']}: {f['reason']}")

    save_journal(args.journal, journal)

    # Upload sanitized snapshot manifest to remote for persistence
    print("\nUploading sanitized snapshot manifest to remote...")
    ok, err = uploader.upload_snapshot_manifest(snapshot)
    if not ok:
        print(f"WARNING: could not upload snapshot manifest: {err}")
    else:
        print(f"  Snapshot manifest uploaded (remote commit: {snapshot.remote_commit})")

    # Upload recovery index for snapshot discovery
    print("\nUploading recovery index...")
    # A full local manifest includes the blocked-file inventory. Stream the
    # journal so recovery index memory doesn't grow with the entire inventory.
    def journal_snapshots() -> Iterator[Snapshot]:
        seen_snapshot_ids = set()
        for snap_entry in journal.get("snapshots", []):
            sid = snap_entry.get("snapshot_id")
            if not sid or sid in seen_snapshot_ids:
                continue
            seen_snapshot_ids.add(sid)
            spath = os.path.join(args.snapshots_dir, f"{sid}.json")
            snap, _ = load_snapshot(spath)
            if snap is not None:
                yield snap

    ok, err = uploader.upload_recovery_index(journal_snapshots())
    if not ok:
        print(f"WARNING: could not upload recovery index: {err}")
    else:
        print("  Recovery index uploaded")

    if not verify_ok:
        return 1

    print(f"\n=== BACKUP COMPLETE ===")
    print(f"Snapshot: {snapshot_id[:8]}")
    print(f"Remote commit: {snapshot.remote_commit}")
    print(f"Files: {len(elig)} eligible, {len(restr)} restricted/blocked")
    print(f"Total eligible bytes (snapshot): {_fmt_size(snapshot.total_eligible_bytes())}")
    print(f"Incremental bytes uploaded this run: {_fmt_size(uploaded_bytes)}")
    print(f"Status: verified")
    print(f"\nRestricted files NOT backed up (re-acquire from source if needed):")
    for entry in restr[:10]:
        print(f"  {entry.relative_path} ({_fmt_size(entry.size_bytes)}) — {entry.reason}")
    if len(restr) > 10:
        print(f"  ... and {len(restr) - 10} more")

    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    """Verify backup integrity against the remote repository.

    Fetches from remote first, then verifies against the remote commit.
    Does not treat local Git HEAD as remote verification.
    """
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    # Select snapshot: explicit --snapshot or latest in journal
    snapshots = journal.get("snapshots", [])
    latest = args.snapshot
    if latest:
        match = [
            s for s in snapshots
            if s.get("snapshot_id") == latest
            or str(s.get("snapshot_id", "")).startswith(latest)
        ]
        if not match:
            print(f"Snapshot {latest} not found in journal.")
            return 1
        latest = match[-1]["snapshot_id"]
    else:
        latest = get_latest_snapshot(journal)
    if not latest:
        print("No snapshots found in journal.")
        return 1

    snapshot_path = os.path.join(args.snapshots_dir, f"{latest}.json")
    snapshot, error = load_snapshot(snapshot_path)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    print(f"Verifying snapshot {snapshot.snapshot_id[:8]}...")

    # Initialize uploader and fetch from remote
    uploader = BackupUploader(args.repo_dir, args.backup_repo_url, args.backup_work_dir)
    ok, err = uploader.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1

    # Fetch from remote before verifying
    print("Fetching from remote backup repository...")
    ok, err = uploader.fetch_remote()
    if not ok:
        print(f"ERROR: cannot fetch from remote: {err}")
        return 1

    # Verify repo identity
    ok, err = uploader.verify_repo_identity()
    if not ok:
        print(f"ERROR: backup repo identity verification failed: {err}")
        return 1

    # Verify against remote commit, not local HEAD
    remote_commit = uploader.get_remote_head_commit()
    if remote_commit:
        print(f"  Remote HEAD commit: {remote_commit}")
        if snapshot.remote_commit and snapshot.remote_commit != remote_commit:
            print(f"  WARNING: snapshot remote commit ({snapshot.remote_commit[:8]}) "
                  f"differs from remote HEAD ({remote_commit[:8]})")

    # Local-vs-current rescan only makes sense for the latest snapshot: an
    # older snapshot is a point-in-time inventory, so current files are
    # expected to differ. Explicit --snapshot verifies remote content only.
    is_latest = args.snapshot is None

    # Rescan and compare
    mismatches = 0
    missing_locally = 0
    missing_in_snapshot = 0

    if is_latest:
        authorization = _default_authorization()
        entries = scan_directory(args.repo_dir, authorization=authorization)
        elig = eligible_files(entries)

        # Build lookup by relative path
        local_by_path = {e.relative_path: e for e in elig}
        snapshot_by_path = {e.relative_path: e for e in snapshot.eligible_files()}

        for path, entry in snapshot_by_path.items():
            if path not in local_by_path:
                missing_locally += 1
                print(f"  MISSING locally: {path}")
                continue
            local_entry = local_by_path[path]
            if local_entry.sha256 != entry.sha256:
                mismatches += 1
                print(f"  MISMATCH: {path} (snapshot {entry.sha256[:16]}... vs local {local_entry.sha256[:16]}...)")

        for path in local_by_path:
            if path not in snapshot_by_path:
                missing_in_snapshot += 1
                print(f"  NOT in snapshot: {path}")

        print(f"\nVerification results:")
        print(f"  Files in snapshot: {len(snapshot_by_path)}")
        print(f"  Files locally: {len(local_by_path)}")
        print(f"  Mismatches: {mismatches}")
        print(f"  Missing locally: {missing_locally}")
        print(f"  Not in snapshot: {missing_in_snapshot}")

        if mismatches == 0 and missing_locally == 0:
            print("Local comparison: ALL OK")
        else:
            print("Local comparison: ISSUES FOUND")
            return 1
    else:
        print(f"\nPoint-in-time snapshot {snapshot.snapshot_id[:8]}: "
              f"skipping local rescan comparison ({snapshot.eligible_count()} files in snapshot)")

    # Remote content verification: SHA-256 of every eligible file against
    # the fetched remote ref — the snapshot's own remote_commit for
    # point-in-time snapshots, otherwise the remote branch tip.
    verify_ref = snapshot.remote_commit if (args.snapshot and snapshot.remote_commit) else None
    if verify_ref:
        print(f"Verifying remote content at snapshot commit {verify_ref[:8]}...")
    else:
        print("\nVerifying remote content (SHA-256 against remote ref)...")
    remote_ok, remote_failures = uploader.verify_upload(snapshot.eligible_files(), ref=verify_ref)
    verified_bytes = sum(e.size_bytes for e in snapshot.eligible_files())
    if remote_ok:
        print(f"Remote verification: ALL OK ({snapshot.eligible_count()} files, "
              f"{_fmt_size(verified_bytes)} verified)")
        return 0
    print(f"Remote verification FAILED: {len(remote_failures)} failures")
    for f in remote_failures[:10]:
        print(f"  {f['path']}: {f['reason']}")
    return 1


def cmd_restore(args: argparse.Namespace) -> int:
    """Restore files from backup to a target directory.

    Restores from the selected remote snapshot commit, not local HEAD.
    Supports restoring into a completely clean directory.
    """
    target_dir = args.target_dir
    overwrite = args.overwrite
    snapshot_id = args.snapshot

    os.makedirs(target_dir, exist_ok=True)

    restorer = BackupRestorer(args.backup_repo_url, args.backup_work_dir)

    ok, err = restorer.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1

    # Fetch from remote before restoring
    ok, err = restorer._run(["git", "fetch", restorer.remote_name])
    if not ok:
        print(f"ERROR: cannot fetch from remote: {err}")
        return 1

    # Find the snapshot to restore
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    snapshots = journal.get("snapshots", [])

    # If a specific snapshot ID is requested, find it
    selected_snap_entry = None
    if snapshot_id:
        for snap in snapshots:
            if snap.get("snapshot_id") == snapshot_id or snap.get("snapshot_id", "").startswith(snapshot_id):
                selected_snap_entry = snap
                break
        if selected_snap_entry is None:
            print(f"ERROR: snapshot {snapshot_id} not found in journal.")
            print("Available snapshots:")
            for snap in snapshots:
                print(f"  {snap.get('snapshot_id', '?')[:8]} — {snap.get('status', '?')}")
            return 1
    else:
        # Use latest verified snapshot
        verified_snapshots = [s for s in snapshots if s.get("status") == "verified"]
        if not verified_snapshots:
            print("No verified snapshots found. Nothing to restore.")
            return 1
        selected_snap_entry = verified_snapshots[-1]

    selected_snapshot_id = selected_snap_entry["snapshot_id"]
    snapshot_path = os.path.join(args.snapshots_dir, f"{selected_snapshot_id}.json")
    snapshot, error = load_snapshot(snapshot_path)

    # If local snapshot not found, try fetching manifest from remote
    if snapshot is None:
        print(f"Local snapshot not found, fetching manifest from remote...")
        ok, snaps = uploader.list_remote_snapshots() if (uploader := BackupUploader(args.repo_dir, args.backup_repo_url, args.backup_work_dir)) else (False, [])
        # Try to get the manifest directly
        restorer2 = BackupRestorer(args.backup_repo_url, args.backup_work_dir)
        manifest, merr = restorer2._run(["git", "show", f"origin/main:snapshots/{selected_snapshot_id}.json"], text=False)
        if merr and "not found" in str(merr):
            print(f"ERROR: snapshot {selected_snapshot_id} not found in remote backup either.")
            return 1
        # We can't fully reconstruct without the manifest; report
        print(f"ERROR: cannot load snapshot {selected_snapshot_id} locally or remotely.")
        return 1

    print(f"Restoring snapshot {snapshot.snapshot_id[:8]} to {target_dir}...")
    print(f"  Remote commit: {snapshot.remote_commit}")
    print(f"  Overwrite existing: {overwrite}")
    print(f"  Eligible files: {snapshot.eligible_count()}")

    # Determine commit ref: use remote commit if available, otherwise remote ref
    commit_ref = snapshot.remote_commit if snapshot.remote_commit else None

    ok, failures, restored_bytes = restorer.restore_snapshot(
        snapshot, target_dir, overwrite=overwrite, commit_ref=commit_ref
    )

    # Report missing and restricted separately
    all_entries = scan_directory(args.repo_dir, authorization=_default_authorization())
    missing, restricted = restorer.get_missing_and_restricted(snapshot, all_entries)

    if ok:
        print(f"\nRestore complete: {_fmt_size(restored_bytes)} bytes restored, {snapshot.eligible_count()} files")
    else:
        print(f"\nRestore FAILED: {len(failures)} failures")
        for f in failures[:10]:
            print(f"  {f['path']}: {f['reason']}")

    if missing:
        print(f"\nMissing files (eligible but not in snapshot): {len(missing)}")
        for m in missing[:10]:
            print(f"  {m['path']} — {m['reason']}")
        if len(missing) > 10:
            print(f"  ... and {len(missing) - 10} more")

    if restricted:
        print(f"\nRestricted files (not backed up): {len(restricted)}")
        for r in restricted[:10]:
            print(f"  {r['path']} — {r['reason']}")
        if len(restricted) > 10:
            print(f"  ... and {len(restricted) - 10} more")

    return 0 if ok else 1


def cmd_restore_plan(args: argparse.Namespace) -> int:
    """Show what would be restored without actually restoring."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    snapshots = journal.get("snapshots", [])
    verified = [s for s in snapshots if s.get("status") == "verified"]
    if not verified:
        print("No verified snapshots found.")
        return 1

    latest = verified[-1]
    snapshot_id = latest["snapshot_id"]
    snapshot_path = os.path.join(args.snapshots_dir, f"{snapshot_id}.json")
    snapshot, error = load_snapshot(snapshot_path)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    print(f"=== RESTORE PLAN for snapshot {snapshot.snapshot_id[:8]} ===")
    print(f"Created: {snapshot.created_at}")
    print(f"Remote commit: {snapshot.remote_commit}")
    print(f"Git commit: {snapshot.project_git_commit}")
    print(f"Source: {snapshot.source_provider}/{snapshot.source_revision}")
    print(f"Manifest SHA-256: {snapshot.manifest_sha256}")
    print(f"Eligible files: {snapshot.eligible_count()}")
    print(f"Total eligible bytes: {_fmt_size(snapshot.total_eligible_bytes())}")
    print(f"Backup destination: {snapshot.backup_destination}")
    print()
    print("Files to restore:")
    for entry in snapshot.eligible_files():
        print(f"  {entry.relative_path} ({_fmt_size(entry.size_bytes)})")
    print()
    print("Missing or blocked files (not in backup):")
    for item in snapshot.missing_or_blocked[:20]:
        print(f"  {item['path']} — {item['reason']}")
    if len(snapshot.missing_or_blocked) > 20:
        print(f"  ... and {len(snapshot.missing_or_blocked) - 20} more")
    print()
    print("Recovery steps:")
    print("  1. Clone FFBE-Remastered from rebuild/v2")
    print("  2. python3 tools/backup/cli.py restore --target-dir <target>")
    print("  3. Re-acquire restricted archives from https://github.com/Elvlin/exvius-offline")
    print("  4. python3 tools/acquisition/cli.py verify --provider elvlin --revision 39")
    return 0


def cmd_snapshots(args: argparse.Namespace) -> int:
    """List all backup snapshots from local journal."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    snapshots = journal.get("snapshots", [])
    if not snapshots:
        print("No snapshots found.")
        return 0

    print("=== BACKUP SNAPSHOTS (local journal) ===")
    for snap in snapshots:
        sid = snap.get("snapshot_id", "?")
        status = snap.get("status", "?")
        print(f"  {sid[:8]} — {status}")
    return 0


def cmd_remote_snapshots(args: argparse.Namespace) -> int:
    """List all snapshots discoverable from the remote backup repo.

    Enables snapshot discovery without any local journal or snapshot directory.
    """
    uploader = BackupUploader(args.repo_dir, args.backup_repo_url, args.backup_work_dir)

    ok, err = uploader.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1

    ok, err = uploader.verify_repo_identity()
    if not ok:
        print(f"ERROR: backup repo identity verification failed: {err}")
        return 1

    ok, snaps, err = uploader.list_remote_snapshots()
    if not ok:
        print(f"ERROR: cannot list remote snapshots: {err}")
        return 1

    if not snaps:
        print("No snapshots found in remote backup.")
        return 0

    print("=== REMOTE BACKUP SNAPSHOTS ===")
    for snap in snaps:
        sid = snap.get("snapshot_id", "?")
        rc = snap.get("remote_commit", "?")
        ec = snap.get("eligible_count", "?")
        tb = snap.get("total_eligible_bytes", 0)
        print(f"  {sid[:8]} — remote_commit={rc[:8] if rc != '?' else '?'} "
              f"files={ec} bytes={_fmt_size(tb) if isinstance(tb, int) else tb}")
    return 0


def cmd_fresh_machine_recovery(args: argparse.Namespace) -> int:
    """Simulate fresh-machine disaster recovery.

    No existing backup work directory, no local journal, no local snapshot
    metadata. Fetches the verified remote snapshot and restores all eligible
    files to a clean target directory.
    """
    target_dir = args.target_dir
    snapshot_id = args.snapshot

    os.makedirs(target_dir, exist_ok=True)

    # Use a clean backup work directory (simulating fresh machine)
    backup_work_dir = args.backup_work_dir
    if os.path.exists(backup_work_dir):
        print(f"WARNING: backup work directory {backup_work_dir} already exists.")
        print("For a true fresh-machine test, remove it first.")
        return 1

    restorer = BackupRestorer(args.backup_repo_url, backup_work_dir)

    print("=== FRESH-MACHINE DISASTER RECOVERY ===")
    print(f"Target directory: {target_dir}")
    print(f"Backup work directory: {backup_work_dir}")
    print(f"Backup repository: {args.backup_repo_url}")
    print()

    # Step 1: Init backup repo (fresh, no local state)
    print("Step 1: Initialize backup repository from remote...")
    ok, err = restorer.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1
    print("  OK: backup repository initialized")

    # Step 2: List remote snapshots
    print("\nStep 2: Discover snapshots from remote...")
    uploader = BackupUploader(args.repo_dir, args.backup_repo_url, backup_work_dir)
    ok, snaps, err = uploader.list_remote_snapshots()
    if not ok:
        print(f"ERROR: cannot list remote snapshots: {err}")
        return 1

    if not snaps:
        print("ERROR: no snapshots found in remote backup.")
        return 1

    # Select snapshot
    selected = None
    if snapshot_id:
        for snap in snaps:
            if snap.get("snapshot_id") == snapshot_id or snap.get("snapshot_id", "").startswith(snapshot_id):
                selected = snap
                break
        if selected is None:
            print(f"ERROR: snapshot {snapshot_id} not found in remote.")
            print("Available snapshots:")
            for snap in snaps:
                print(f"  {snap.get('snapshot_id', '?')[:8]}")
            return 1
    else:
        selected = snaps[-1]

    sid = selected.get("snapshot_id", "?")
    print(f"  Selected snapshot: {sid[:8]}")

    # Step 3: Fetch snapshot manifest from remote
    print(f"\nStep 3: Fetch snapshot manifest for {sid[:8]}...")
    manifest, err = uploader.get_remote_snapshot_manifest(sid)
    if err is not None:
        print(f"ERROR: cannot fetch snapshot manifest: {err}")
        return 1
    print(f"  OK: manifest fetched ({manifest.get('eligible_count', '?')} files, "
          f"{_fmt_size(manifest.get('total_eligible_bytes', 0))} bytes)")

    # Step 4: Reconstruct Snapshot from manifest
    # The sanitized manifest has eligible_files but not full FileEntry objects
    # We need to rebuild from the manifest data
    files = []
    for fdata in manifest.get("files", []):
        files.append(FileEntry(
            relative_path=fdata["relative_path"],
            size_bytes=fdata["size_bytes"],
            sha256=fdata["sha256"],
            classification=fdata.get("classification", "PROJECT_OWNED"),
            backup_eligible=fdata.get("backup_eligible", True),
            reason=fdata.get("reason"),
        ))

    snapshot = Snapshot(
        snapshot_id=manifest["snapshot_id"],
        created_at=manifest["created_at"],
        project_git_commit=manifest.get("project_git_commit", ""),
        source_provider=manifest.get("source_provider", "elvlin"),
        source_revision=manifest.get("source_revision", "39"),
        manifest_sha256=manifest.get("manifest_sha256", ""),
        files=files,
        backup_destination=manifest.get("backup_destination", args.backup_repo_url),
        status=manifest.get("status", "verified"),
        authorization_status=manifest.get("authorization_status", {}),
        missing_or_blocked=manifest.get("missing_or_blocked", []),
        remote_commit=manifest.get("remote_commit"),
    )

    # Step 5: Restore from remote commit
    print(f"\nStep 4: Restore {snapshot.eligible_count()} files to {target_dir}...")
    commit_ref = snapshot.remote_commit if snapshot.remote_commit else None
    ok, failures, restored_bytes = restorer.restore_snapshot(
        snapshot, target_dir, overwrite=True, commit_ref=commit_ref
    )

    if ok:
        print(f"  OK: {_fmt_size(restored_bytes)} bytes restored, {snapshot.eligible_count()} files")
    else:
        print(f"  FAILED: {len(failures)} failures")
        for f in failures[:10]:
            print(f"    {f['path']}: {f['reason']}")
        return 1

    # Step 6: Verify all restored files using SHA-256
    print(f"\nStep 5: Verify all restored files using SHA-256...")
    verified = 0
    failed = 0
    for entry in snapshot.eligible_files():
        restored_path = os.path.join(target_dir, entry.relative_path)
        if not os.path.isfile(restored_path):
            print(f"  MISSING: {entry.relative_path}")
            failed += 1
            continue
        with open(restored_path, "rb") as _fh:
            actual_sha = hashlib.sha256(_fh.read()).hexdigest()
        if actual_sha == entry.sha256:
            verified += 1
        else:
            print(f"  MISMATCH: {entry.relative_path} (expected {entry.sha256[:16]}, got {actual_sha[:16]})")
            failed += 1

    print(f"\n=== FRESH-MACHINE RECOVERY RESULT ===")
    print(f"  Verified: {verified}/{snapshot.eligible_count()}")
    print(f"  Failed: {failed}")
    print(f"  Restored bytes: {_fmt_size(restored_bytes)}")

    # Report restricted files
    print(f"\n  Restricted files NOT restored (must be re-acquired from source):")
    # Scan a small sample to show what's restricted
    print("  (See backup plan for full restricted file list)")

    if failed == 0:
        print("\nFresh-machine recovery: SUCCESS — all files restored and verified.")
        return 0
    print("\nFresh-machine recovery: PARTIAL FAILURE — some files could not be restored.")
    return 1


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="FFBE Remastered V2.01B.2 Backup and Disaster Recovery CLI"
    )
    sub = parser.add_subparsers(dest="command", required=True)

    def add_common(p: argparse.ArgumentParser) -> None:
        p.add_argument("--repo-dir", default=DEFAULT_REPO_DIR)
        p.add_argument("--journal", default=DEFAULT_JOURNAL_PATH)
        p.add_argument("--snapshots-dir", default=DEFAULT_SNAPSHOTS_DIR)
        p.add_argument("--backup-repo-url", default=DEFAULT_BACKUP_REPO_URL)
        p.add_argument("--backup-work-dir", default=DEFAULT_BACKUP_WORK_DIR)

    p_plan = sub.add_parser("plan", help="Dry-run backup plan (no upload)")
    add_common(p_plan)
    p_plan.add_argument("--manifest", default=DEFAULT_MANIFEST_PATH)
    p_plan.set_defaults(func=cmd_plan)

    p_status = sub.add_parser("status", help="Show backup journal status")
    add_common(p_status)
    p_status.set_defaults(func=cmd_status)

    p_backup = sub.add_parser("backup", help="Scan, snapshot, upload, verify")
    add_common(p_backup)
    p_backup.add_argument("--manifest", default=DEFAULT_MANIFEST_PATH)
    p_backup.add_argument("--max-retries", type=int, default=3)
    p_backup.set_defaults(func=cmd_backup)

    p_verify = sub.add_parser("verify", help="Verify backup integrity against remote")
    add_common(p_verify)
    p_verify.add_argument("--snapshot", help="Snapshot ID to verify (default: latest)")
    p_verify.set_defaults(func=cmd_verify)

    p_restore = sub.add_parser("restore", help="Restore from backup to target dir")
    add_common(p_restore)
    p_restore.add_argument("--target-dir", required=True, help="Restore target directory")
    p_restore.add_argument("--overwrite", action="store_true", help="Overwrite existing files")
    p_restore.add_argument("--snapshot", help="Snapshot ID to restore (default: latest verified)")
    p_restore.set_defaults(func=cmd_restore)

    p_restore_plan = sub.add_parser("restore-plan", help="Show restore plan without restoring")
    add_common(p_restore_plan)
    p_restore_plan.set_defaults(func=cmd_restore_plan)

    p_snapshots = sub.add_parser("snapshots", help="List backup snapshots (local journal)")
    add_common(p_snapshots)
    p_snapshots.set_defaults(func=cmd_snapshots)

    p_remote_snaps = sub.add_parser("remote-snapshots", help="List snapshots from remote backup repo")
    add_common(p_remote_snaps)
    p_remote_snaps.set_defaults(func=cmd_remote_snapshots)

    p_fresh = sub.add_parser("fresh-machine-recovery", help="Simulate fresh-machine disaster recovery")
    add_common(p_fresh)
    p_fresh.add_argument("--target-dir", required=True, help="Restore target directory")
    p_fresh.add_argument("--snapshot", help="Snapshot ID to restore (default: latest)")
    p_fresh.set_defaults(func=cmd_fresh_machine_recovery)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())