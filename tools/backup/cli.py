"""Backup and disaster recovery CLI.

Entry point for the V2.01B.1 backup system:

    python3 tools/backup/cli.py plan
    python3 tools/backup/cli.py backup
    python3 tools/backup/cli.py status
    python3 tools/backup/cli.py verify
    python3 tools/backup/cli.py restore
    python3 tools/backup/cli.py restore-plan
    python3 tools/backup/cli.py snapshots
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from typing import Any, Dict, List, Optional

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


def cmd_plan(args: argparse.Namespace) -> int:
    """Dry-run: show what would be backed up without uploading anything."""
    repo_dir = args.repo_dir
    manifest_path = args.manifest

    authorization = {
        "local_acquisition": True,
        "local_inspection": True,
        "local_backup": True,
        "remote_backup": False,  # Not yet authorized for third-party content
        "runtime_usage": False,
        "redistribution": False,
    }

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
    """Perform a backup: scan, snapshot, upload, verify."""
    repo_dir = args.repo_dir
    manifest_path = args.manifest

    # Load or create journal
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    # Authorization
    authorization = {
        "local_acquisition": True,
        "local_inspection": True,
        "local_backup": True,
        "remote_backup": False,  # Third-party remote backup not authorized
        "runtime_usage": False,
        "redistribution": False,
    }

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
    import subprocess

    def _git_commit() -> str:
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

    snapshot_id = str(uuid.uuid4())
    created_at = datetime.now(timezone.utc).isoformat()

    snapshot = Snapshot(
        snapshot_id=snapshot_id,
        created_at=created_at,
        project_git_commit=_git_commit(),
        source_provider="elvlin",
        source_revision="39",
        manifest_sha256=manifest_sha,
        files=entries,
        backup_destination=args.backup_repo_url,
        status="planned",
        authorization_status=authorization,
        missing_or_blocked=missing_or_blocked,
    )

    # Save snapshot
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
    uploader = BackupUploader(repo_dir, args.backup_repo_url, args.backup_work_dir)

    ok, err = uploader.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        record_operation(journal, op_id, snapshot_id, "backup", FAILED, detail=err)
        save_journal(args.journal, journal)
        return 1

    upload_ok, failures, uploaded_bytes = uploader.upload_eligible(elig, snapshot, max_retries=args.max_retries)

    if upload_ok:
        record_operation(journal, op_id, snapshot_id, "backup", UPLOADED, detail=f"{uploaded_bytes} bytes uploaded")
    else:
        record_operation(journal, op_id, snapshot_id, "backup", FAILED, detail=f"{len(failures)} failures")
    save_journal(args.journal, journal)

    # Update snapshot status
    snapshot.status = "uploaded" if upload_ok else "failed"
    save_snapshot(snapshot, snapshot_path)

    if not upload_ok:
        print(f"\nBackup FAILED: {len(failures)} failures")
        for f in failures[:10]:
            print(f"  {f['path']}: {f['reason']}")
        return 1

    print(f"\nBackup uploaded: {_fmt_size(uploaded_bytes)} bytes")

    # Verify upload
    print("\nVerifying upload...")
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
        return 1

    save_journal(args.journal, journal)

    print(f"\n=== BACKUP COMPLETE ===")
    print(f"Snapshot: {snapshot_id[:8]}")
    print(f"Files: {len(elig)} eligible, {len(restr)} restricted/blocked")
    print(f"Uploaded: {_fmt_size(uploaded_bytes)}")
    print(f"Status: verified")
    print(f"\nRestricted files NOT backed up (re-acquire from source if needed):")
    for entry in restr[:10]:
        print(f"  {entry.relative_path} ({_fmt_size(entry.size_bytes)}) — {entry.reason}")
    if len(restr) > 10:
        print(f"  ... and {len(restr) - 10} more")

    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    """Verify backup integrity against local files."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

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

    # Rescan and compare
    authorization = {
        "local_acquisition": True,
        "local_inspection": True,
        "local_backup": True,
        "remote_backup": False,
        "runtime_usage": False,
        "redistribution": False,
    }
    entries = scan_directory(args.repo_dir, authorization=authorization)
    elig = eligible_files(entries)

    # Build lookup by relative path
    local_by_path = {e.relative_path: e for e in elig}
    snapshot_by_path = {e.relative_path: e for e in snapshot.eligible_files()}

    mismatches = 0
    missing_locally = 0
    missing_in_snapshot = 0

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
        print("Verification: ALL OK")
        return 0
    print("Verification: ISSUES FOUND")
    return 1


def cmd_restore(args: argparse.Namespace) -> int:
    """Restore files from backup to a target directory."""
    target_dir = args.target_dir
    overwrite = args.overwrite

    os.makedirs(target_dir, exist_ok=True)

    restorer = BackupRestorer(args.backup_repo_url, args.backup_work_dir)

    ok, err = restorer.init_backup_repo()
    if not ok:
        print(f"ERROR: cannot init backup repo: {err}")
        return 1

    # Find latest verified snapshot
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    snapshots = journal.get("snapshots", [])
    verified_snapshots = [s for s in snapshots if s.get("status") == "verified"]
    if not verified_snapshots:
        print("No verified snapshots found. Nothing to restore.")
        return 1

    latest_verified = verified_snapshots[-1]
    snapshot_id = latest_verified["snapshot_id"]

    snapshot_path = os.path.join(args.snapshots_dir, f"{snapshot_id}.json")
    snapshot, error = load_snapshot(snapshot_path)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    print(f"Restoring snapshot {snapshot.snapshot_id[:8]} to {target_dir}...")
    print(f"  Overwrite existing: {overwrite}")
    print(f"  Eligible files: {snapshot.eligible_count()}")

    ok, failures, restored_bytes = restorer.restore_snapshot(
        snapshot, target_dir, overwrite=overwrite
    )

    if ok:
        print(f"\nRestore complete: {_fmt_size(restored_bytes)} bytes restored, {snapshot.eligible_count()} files")
        return 0

    print(f"\nRestore FAILED: {len(failures)} failures")
    for f in failures[:10]:
        print(f"  {f['path']}: {f['reason']}")
    return 1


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


def cmd_snapshots(args: argparse.Nnapshot) -> int:
    """List all backup snapshots."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1

    snapshots = journal.get("snapshots", [])
    if not snapshots:
        print("No snapshots found.")
        return 0

    print("=== BACKUP SNAPSHOTS ===")
    for snap in snapshots:
        sid = snap.get("snapshot_id", "?")
        status = snap.get("status", "?")
        print(f"  {sid[:8]} — {status}")
    return 0


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="FFBE Remastered V2.01B.1 Backup and Disaster Recovery CLI"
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

    p_verify = sub.add_parser("verify", help="Verify backup integrity")
    add_common(p_verify)
    p_verify.set_defaults(func=cmd_verify)

    p_restore = sub.add_parser("restore", help="Restore from backup to target dir")
    add_common(p_restore)
    p_restore.add_argument("--target-dir", required=True, help="Restore target directory")
    p_restore.add_argument("--overwrite", action="store_true", help="Overwrite existing files")
    p_restore.set_defaults(func=cmd_restore)

    p_restore_plan = sub.add_parser("restore-plan", help="Show restore plan without restoring")
    add_common(p_restore_plan)
    p_restore_plan.set_defaults(func=cmd_restore_plan)

    p_snapshots = sub.add_parser("snapshots", help="List backup snapshots")
    add_common(p_snapshots)
    p_snapshots.set_defaults(func=cmd_snapshots)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
