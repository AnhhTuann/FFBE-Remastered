"""Acquisition command-line interface.

Connects manifest, registry, planner, downloader, extractor and journal into
one usable command-line workflow.

Commands:
  plan      Dry-run: show what would be downloaded/extracted (never downloads).
  status    Show journal status for a provider/revision.
  download  Download entries (respects fail-closed authorization).
  verify    Verify actual files on disk (size + SHA-256), not journal blindly.
  extract   Extract verified archives (respects fail-closed authorization).

All commands operate on ``content-local/`` storage which is gitignored and
kept out of the public Git repository.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from typing import Optional

# Ensure tools is importable when run as ``python tools/acquisition/cli.py``.
_TOOLS_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if _TOOLS_ROOT not in sys.path:
    sys.path.insert(0, _TOOLS_ROOT)

from acquisition.manifest import (  # noqa: E402
    load_manifest,
    parse_manifest,
    total_download_size,
    total_unpacked_size,
)
from acquisition.plan import build_plan  # noqa: E402
from acquisition.downloader import resume_download  # noqa: E402
from acquisition.extractor import extract_zip  # noqa: E402
from acquisition.journal import (  # noqa: E402
    load_journal,
    save_journal,
    get_status,
    set_status,
    PENDING,
    DOWNLOADED,
    VERIFIED,
    EXTRACTED,
    FAILED,
)
from acquisition.duplicate import DuplicateIndex, load_index_from_journal  # noqa: E402
from acquisition.authorization import (  # noqa: E402
    require_local_acquisition,
    APPROVALS_PATH,
)

DEFAULT_MANIFEST = "content-local/sources/elvlin/39/latest.json"
DEFAULT_REGISTRY = "content-local/sources/registry.json"
DEFAULT_JOURNAL = "content-local/sources/journal.json"
DEFAULT_DEST = "content-local"
DEFAULT_PROVIDER = "elvlin"
DEFAULT_REVISION = "39"


def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def _load_json(path: str):
    with open(path, "r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def _fmt_size(num: int) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if num < 1024:
            return f"{num:.2f} {unit}"
        num /= 1024
    return f"{num:.2f} PB"


def cmd_plan(args: argparse.Namespace) -> int:
    """Dry-run plan: never downloads anything."""
    plan, error = build_plan(
        args.manifest,
        args.dest,
        args.provider,
        args.revision,
        max_download_size_bytes=args.max_size,
    )
    if error is not None:
        print(f"ERROR: {error}")
        return 1
    print(f"Provider: {plan['provider']}  Revision: {plan['revision']}")
    print(f"Entries: {plan['entry_count']}")
    print(f"Total download: {_fmt_size(plan['total_download_size_bytes'])}")
    print(f"Total unpacked: {_fmt_size(plan['total_unpacked_size_bytes'])}")
    print(f"Remaining download: {_fmt_size(plan['remaining_download_size_bytes'])}")
    print(f"Remaining extract: {_fmt_size(plan['remaining_extract_size_bytes'])}")
    print(f"Safety reserve: {_fmt_size(plan['safety_reserve_bytes'])}")
    print(f"Total required: {_fmt_size(plan['total_required_bytes'])}")
    print(f"Free disk: {_fmt_size(plan['free_disk_bytes'])}")
    print(f"Fits on disk: {plan['fits_on_disk']}")
    if plan["parse_errors"]:
        print("Parse errors:")
        for err in plan["parse_errors"]:
            print(f"  - {err}")
    for entry in plan["entries"]:
        status = "verified" if entry["verified"] else "pending"
        print(
            f"  {entry['id']}: {_fmt_size(entry['size_bytes'])} "
            f"(remaining {_fmt_size(entry['remaining_download_bytes'])}) [{status}]"
        )
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    """Show journal status."""
    journal, error = load_journal(args.journal)
    if error is not None:
        print(f"ERROR: {error}")
        return 1
    entries = journal.get("entries", [])
    if args.provider and args.revision:
        entries = [
            e
            for e in entries
            if e.get("provider") == args.provider
            and e.get("revision") == args.revision
        ]
    if not entries:
        print("No journal entries.")
        return 0
    for e in entries:
        print(
            f"{e.get('provider')}:{e.get('revision')}:{e.get('entry_id')} "
            f"[{e.get('step')}] {e.get('status')}"
        )
        if e.get("error"):
            print(f"  error: {e['error']}")
        if e.get("sha256"):
            print(f"  sha256: {e['sha256'][:16]}... size={e.get('size_bytes')}")
    return 0


def _entry_archive_path(dest_dir, provider, revision, entry_id):
    return os.path.join(dest_dir, "archives", provider, revision, f"{entry_id}.zip")


def _check_data_layout(args: argparse.Namespace) -> bool:
    """Fail closed when writing/reading large datasets through the default
    content-local dest and the migrated data layout is not on the verified
    external volume. Custom --dest targets are the caller's responsibility.
    """
    if os.path.realpath(args.dest) != os.path.realpath(DEFAULT_DEST):
        return True
    try:
        from assets import storage as _storage
        _storage.verify_data_layout()
        return True
    except Exception as exc:
        print(f"DATA LAYOUT ERROR: {exc}")
        return False


def cmd_download(args: argparse.Namespace) -> int:
    """Download entries, respecting fail-closed authorization."""
    # Authorization check (fail-closed).
    granted, error, record = require_local_acquisition(
        args.provider, args.revision
    )
    if not granted:
        print(f"AUTHORIZATION DENIED: {error}")
        print("Set an entry in data/import-approvals/registry.json to proceed.")
        return 1
    if not _check_data_layout(args):
        return 1

    data, error = load_manifest(args.manifest)
    if error is not None:
        print(f"ERROR: {error}")
        return 1
    entries, parse_errors = parse_manifest(data)
    if parse_errors:
        print("Manifest parse errors:")
        for err in parse_errors:
            print(f"  - {err}")
        return 1

    journal, _ = load_journal(args.journal)
    duplicate_index = load_index_from_journal(journal.get("entries", []))

    target_id = args.entry_id
    selected = entries
    if target_id:
        selected = [e for e in entries if e["id"] == target_id]
        if not selected:
            print(f"Entry not found: {target_id}")
            return 1

    failures = 0
    for entry in selected:
        entry_id = entry["id"]
        archive_path = _entry_archive_path(
            args.dest, args.provider, args.revision, entry_id
        )

        # Duplicate detection across providers.
        existing_owner = duplicate_index.lookup(entry["sha256"])
        if existing_owner is not None and existing_owner != f"{args.provider}:{args.revision}:{entry_id}":
            print(f"SKIP (duplicate): {entry_id} already stored as {existing_owner}")
            set_status(
                journal, args.provider, args.revision, entry_id, "download",
                DOWNLOADED, sha256=entry["sha256"], size_bytes=entry["size"],
            )
            continue

        # Skip if already verified on disk.
        if os.path.isfile(archive_path):
            try:
                actual_size = os.path.getsize(archive_path)
                actual_hash = _sha256_file(archive_path)
                if actual_size == entry["size"] and actual_hash == entry["sha256"]:
                    print(f"SKIP (already verified): {entry_id}")
                    set_status(
                        journal, args.provider, args.revision, entry_id, "download",
                        DOWNLOADED, sha256=entry["sha256"], size_bytes=entry["size"],
                    )
                    save_journal(args.journal, journal)
                    continue
            except OSError:
                pass  # fall through and re-download

        print(f"Downloading: {entry_id} ({_fmt_size(entry['size'])})")
        ok, err, skipped = resume_download(
            entry["url"],
            archive_path,
            entry["sha256"],
            entry["size"],
            min_free_bytes=args.min_free,
        )
        if skipped:
            print(f"SKIP (already verified): {entry_id}")
            set_status(
                journal, args.provider, args.revision, entry_id, "download",
                DOWNLOADED, sha256=entry["sha256"], size_bytes=entry["size"],
            )
        elif ok:
            print(f"OK: {entry_id}")
            duplicate_index.add(
                args.provider, args.revision, entry_id, entry["sha256"]
            )
            set_status(
                journal, args.provider, args.revision, entry_id, "download",
                DOWNLOADED, sha256=entry["sha256"], size_bytes=entry["size"],
            )
        else:
            print(f"FAIL: {entry_id}: {err}")
            set_status(
                journal, args.provider, args.revision, entry_id, "download",
                FAILED, error=err,
            )
            failures += 1

    save_journal(args.journal, journal)
    return 1 if failures else 0


def cmd_verify(args: argparse.Namespace) -> int:
    """Verify actual files on disk (size + SHA-256), not journal blindly."""
    if not _check_data_layout(args):
        return 1
    data, error = load_manifest(args.manifest)
    if error is not None:
        print(f"ERROR: {error}")
        return 1
    entries, parse_errors = parse_manifest(data)
    if parse_errors:
        print("Manifest parse errors:")
        for err in parse_errors:
            print(f"  - {err}")
        return 1

    target_id = args.entry_id
    selected = entries
    if target_id:
        selected = [e for e in entries if e["id"] == target_id]
        if not selected:
            print(f"Entry not found: {target_id}")
            return 1

    failures = 0
    for entry in selected:
        entry_id = entry["id"]
        archive_path = _entry_archive_path(
            args.dest, args.provider, args.revision, entry_id
        )
        if not os.path.isfile(archive_path):
            print(f"MISSING: {entry_id} (no archive on disk)")
            failures += 1
            continue
        try:
            actual_size = os.path.getsize(archive_path)
            actual_hash = _sha256_file(archive_path)
        except OSError as exc:
            print(f"ERROR: {entry_id}: {exc}")
            failures += 1
            continue
        if actual_size == entry["size"] and actual_hash == entry["sha256"]:
            print(f"OK: {entry_id} ({_fmt_size(actual_size)})")
        else:
            print(
                f"MISMATCH: {entry_id} "
                f"(size {actual_size} != {entry['size']}, "
                f"hash {actual_hash[:16]}... != {entry['sha256'][:16]}...)"
            )
            failures += 1
    return 1 if failures else 0


def cmd_extract(args: argparse.Namespace) -> int:
    """Extract verified archives, respecting fail-closed authorization."""
    # Authorization check for local acquisition (extraction is local).
    granted, error, record = require_local_acquisition(
        args.provider, args.revision
    )
    if not granted:
        print(f"AUTHORIZATION DENIED: {error}")
        return 1
    if not _check_data_layout(args):
        return 1

    data, error = load_manifest(args.manifest)
    if error is not None:
        print(f"ERROR: {error}")
        return 1
    entries, parse_errors = parse_manifest(data)
    if parse_errors:
        print("Manifest parse errors:")
        for err in parse_errors:
            print(f"  - {err}")
        return 1

    journal, _ = load_journal(args.journal)

    target_id = args.entry_id
    selected = entries
    if target_id:
        selected = [e for e in entries if e["id"] == target_id]
        if not selected:
            print(f"Entry not found: {target_id}")
            return 1

    failures = 0
    for entry in selected:
        entry_id = entry["id"]
        archive_path = _entry_archive_path(
            args.dest, args.provider, args.revision, entry_id
        )
        extract_dir = os.path.join(
            args.dest, "extracted", args.provider, args.revision, entry_id
        )

        # Verify actual file before extracting (not journal blindly).
        if not os.path.isfile(archive_path):
            print(f"SKIP: {entry_id} (no verified archive on disk)")
            failures += 1
            continue
        try:
            actual_size = os.path.getsize(archive_path)
            actual_hash = _sha256_file(archive_path)
        except OSError as exc:
            print(f"ERROR: {entry_id}: {exc}")
            failures += 1
            continue
        if actual_size != entry["size"] or actual_hash != entry["sha256"]:
            print(f"SKIP: {entry_id} (archive not verified on disk)")
            failures += 1
            continue

        # Skip if already extracted: journal says EXTRACTED, directory exists,
        # is nonempty, and no leftover temp/staging dirs indicate a failed
        # publish. Never trust a nonempty directory alone.
        staging_left = os.path.exists(extract_dir + ".extract-staging")
        tmp_left = os.path.exists(extract_dir + ".extract-tmp")
        journal_done = get_status(
            journal, args.provider, args.revision, entry_id, "extract"
        ) == EXTRACTED
        dir_nonempty = os.path.isdir(extract_dir) and bool(os.listdir(extract_dir))

        if journal_done and dir_nonempty and not staging_left and not tmp_left:
            print(f"SKIP (already extracted): {entry_id}")
            continue

        print(f"Extracting: {entry_id} ({_fmt_size(actual_size)})")
        ok, err, extracted_bytes = extract_zip(
            archive_path,
            extract_dir,
            max_extracted_bytes=args.max_extract,
            min_free_bytes=args.min_free,
        )
        if ok:
            print(f"OK: {entry_id} ({_fmt_size(extracted_bytes)} extracted)")
            set_status(
                journal, args.provider, args.revision, entry_id, "extract",
                EXTRACTED,
            )
        else:
            print(f"FAIL: {entry_id}: {err}")
            set_status(
                journal, args.provider, args.revision, entry_id, "extract",
                FAILED, error=err,
            )
            failures += 1

    save_journal(args.journal, journal)
    return 1 if failures else 0


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="FFBE Remastered source acquisition pipeline"
    )
    sub = parser.add_subparsers(dest="command", required=True)

    def add_common(p: argparse.ArgumentParser) -> None:
        p.add_argument("--manifest", default=DEFAULT_MANIFEST)
        p.add_argument("--dest", default=DEFAULT_DEST)
        p.add_argument("--provider", default=DEFAULT_PROVIDER)
        p.add_argument("--revision", default=DEFAULT_REVISION)
        p.add_argument("--journal", default=DEFAULT_JOURNAL)

    p_plan = sub.add_parser("plan", help="Dry-run acquisition plan (no download)")
    add_common(p_plan)
    p_plan.add_argument("--max-size", type=int, default=0, help="Max download size bytes (0=unlimited)")
    p_plan.set_defaults(func=cmd_plan)

    p_status = sub.add_parser("status", help="Show journal status")
    add_common(p_status)
    p_status.add_argument("--entry-id", default=None)
    p_status.set_defaults(func=cmd_status)

    p_download = sub.add_parser("download", help="Download entries")
    add_common(p_download)
    p_download.add_argument("--entry-id", default=None)
    p_download.add_argument(
        "--min-free", type=int, default=0, help="Min free bytes to keep on disk"
    )
    p_download.set_defaults(func=cmd_download)

    p_verify = sub.add_parser("verify", help="Verify actual files on disk")
    add_common(p_verify)
    p_verify.add_argument("--entry-id", default=None)
    p_verify.set_defaults(func=cmd_verify)

    p_extract = sub.add_parser("extract", help="Extract verified archives")
    add_common(p_extract)
    p_extract.add_argument("--entry-id", default=None)
    p_extract.add_argument(
        "--max-extract", type=int, default=0, help="Max extracted bytes (0=unlimited)"
    )
    p_extract.add_argument(
        "--min-free", type=int, default=0, help="Min free bytes to keep on disk"
    )
    p_extract.set_defaults(func=cmd_extract)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
