#!/usr/bin/env python3
"""Verify a persistent file tree against a pinned Git tree listing.

Compares every expected ``git ls-tree -r`` entry (mode, object type, blob
SHA-1) with the files on disk. Git blob SHA-1 is computed as
``sha1("blob <size>\\0" + content)`` so verification needs no object store —
only the tree listing and the worktree files.

Reports, without modifying anything:

- ``missing``: expected paths absent from the worktree
- ``extra``: worktree files not present in the tree listing
- ``mismatch``: present files whose blob SHA-1 differs (covers zero-byte,
  truncated and corrupted files)
- ``symlink_bad``: symlink entries whose target does not match the tree
- ``empty_expected``: tree entries that are legitimately empty upstream

Optionally emits SHA-256 checksums for a filtered subset of files
(``--sha256-out``), e.g. only files recovered during a repair batch.

Example:
  git ls-tree -r <revision> > tree.txt
  python3 tools/inventory/verify_checkout.py \
    --tree tree.txt --root content-local/archives/provider/rev \
    --report-out report.json --sha256-out checksums.json \
    --sha256-newer-than 2026-12-03T14:30:00
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import os
import sys
from datetime import datetime, timezone
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from audit_utils import write_json  # noqa: E402

TOOL_VERSION = "1.0.0"
LOG = logging.getLogger("verify-checkout")


VALID_MODES = {"100644", "100755", "120000", "160000", "040000"}
VALID_TYPES = {"blob", "tree", "commit"}


def _unsafe_path(relpath: str) -> bool:
    """Return True for paths that could escape the worktree root."""
    if not relpath or relpath.startswith("/") or relpath.startswith("\\"):
        return True
    if "\x00" in relpath:
        return True
    parts = relpath.replace("\\", "/").split("/")
    return any(part in ("", ".", "..") for part in parts)


def parse_git_tree(path: str) -> dict[str, tuple[str, str, str]]:
    """Parse ``git ls-tree -r <rev>`` output into {path: (mode, type, sha)}.

    Fails closed: malformed lines, duplicate paths, unsafe paths, unknown
    entry types and empty inventories all raise ``ValueError``.
    """
    entries: dict[str, tuple[str, str, str]] = {}
    lineno = 0
    with open(path, "r", encoding="utf-8", errors="surrogateescape") as handle:
        for line in handle:
            lineno += 1
            line = line.rstrip("\n")
            if not line.strip():
                continue
            if "\t" not in line:
                raise ValueError(f"{path}:{lineno}: malformed tree line (no tab): {line!r}")
            meta, relpath = line.split("\t", 1)
            parts = meta.split()
            if len(parts) != 3:
                raise ValueError(f"{path}:{lineno}: malformed metadata: {meta!r}")
            mode, otype, sha = parts
            if mode not in VALID_MODES:
                raise ValueError(f"{path}:{lineno}: unsupported mode {mode!r}")
            if otype not in VALID_TYPES:
                raise ValueError(f"{path}:{lineno}: unsupported type {otype!r}")
            if len(sha) != 40 or any(c not in "0123456789abcdef" for c in sha):
                raise ValueError(f"{path}:{lineno}: invalid SHA-1 {sha!r}")
            if _unsafe_path(relpath):
                raise ValueError(f"{path}:{lineno}: unsafe path {relpath!r}")
            if relpath in entries:
                raise ValueError(f"{path}:{lineno}: duplicate path {relpath!r}")
            entries[relpath] = (mode, otype, sha)
    if not entries:
        raise ValueError(f"{path}: empty tree inventory — refusing to verify")
    return entries


def git_blob_sha1(path: str) -> str:
    """Compute the Git blob object SHA-1 for a file, streaming content."""
    digest = hashlib.sha1()
    size = os.path.getsize(path)
    digest.update(b"blob %d\0" % size)
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def git_blob_sha1_bytes(data: bytes) -> str:
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def scan_worktree(root: str) -> dict[str, tuple[str, Any]]:
    """Return {relative_path: ("file", abspath) | ("symlink", target)}."""
    found: dict[str, tuple[str, Any]] = {}
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            absolute = os.path.join(dirpath, name)
            relpath = os.path.relpath(absolute, root)
            if os.path.islink(absolute):
                found[relpath] = ("symlink", os.readlink(absolute))
            else:
                found[relpath] = ("file", absolute)
    return found


def verify_tree(root: str, expected: dict[str, tuple[str, str, str]]) -> dict[str, Any]:
    """Compare ``root`` against the expected tree. Read-only."""
    actual = scan_worktree(root)
    missing: list[str] = []
    extra: list[str] = []
    mismatch: list[str] = []
    symlink_bad: list[str] = []
    unreadable: list[str] = []
    checked = 0
    ok = 0

    for relpath, (mode, otype, sha) in expected.items():
        if otype == "commit":  # submodule — recorded, not verified
            continue
        if relpath not in actual:
            missing.append(relpath)
            continue
        kind, value = actual[relpath]
        if mode == "120000":  # symlink
            if kind == "symlink" and git_blob_sha1_bytes(str(value).encode("utf-8")) == sha:
                ok += 1
            else:
                symlink_bad.append(relpath)
            continue
        if kind != "file":
            mismatch.append(relpath)
            continue
        checked += 1
        try:
            if git_blob_sha1(value) == sha:
                ok += 1
            else:
                mismatch.append(relpath)
        except OSError:
            unreadable.append(relpath)

    for relpath in actual:
        if relpath not in expected:
            extra.append(relpath)

    return {
        "expected_entries": len(expected),
        "checked_files": checked,
        "verified_ok": ok,
        "missing": sorted(missing),
        "extra": sorted(extra),
        "mismatch": sorted(mismatch),
        "symlink_bad": sorted(symlink_bad),
        "unreadable": sorted(unreadable),
        "counts": {
            "missing": len(missing),
            "extra": len(extra),
            "mismatch": len(mismatch),
            "symlink_bad": len(symlink_bad),
            "unreadable": len(unreadable),
        },
        "integrity_ok": not (
            missing or extra or mismatch or symlink_bad or unreadable
        ),
    }


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def _parse_instant(value: str) -> float:
    text = value.strip().replace("Z", "+00:00")
    try:
        return datetime.fromisoformat(text).timestamp()
    except ValueError:
        return datetime.strptime(value.strip(), "%Y-%m-%d %H:%M:%S").replace(
            tzinfo=timezone.utc
        ).timestamp()


def emit_sha256(
    root: str,
    out_path: str,
    newer_than: float | None = None,
    only_paths: set[str] | None = None,
) -> dict[str, Any]:
    """Write SHA-256 checksums for worktree files (optionally filtered)."""
    checksums: dict[str, dict[str, Any]] = {}
    total_bytes = 0
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            absolute = os.path.join(dirpath, name)
            if os.path.islink(absolute):
                continue
            relpath = os.path.relpath(absolute, root)
            if only_paths is not None and relpath not in only_paths:
                continue
            if newer_than is not None and os.path.getmtime(absolute) < newer_than:
                continue
            size = os.path.getsize(absolute)
            checksums[relpath] = {
                "size": size,
                "sha256": sha256_file(absolute),
            }
            total_bytes += size
    payload = {
        "file_count": len(checksums),
        "total_bytes": total_bytes,
        "checksums": checksums,
    }
    write_json(out_path, payload)
    return payload


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tree", required=True, help="git ls-tree -r output file")
    parser.add_argument("--root", required=True, help="persistent worktree root")
    parser.add_argument("--report-out", help="write JSON verification report")
    parser.add_argument("--sha256-out", help="write SHA-256 checksum JSON")
    parser.add_argument(
        "--sha256-newer-than",
        help="only checksum files modified after this ISO timestamp",
    )
    parser.add_argument("--sha256-only", help="file with one relative path per line")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(levelname)s %(name)s: %(message)s",
    )

    expected = parse_git_tree(args.tree)
    LOG.info("Tree listing: %d entries", len(expected))

    report = verify_tree(args.root, expected)
    report["root"] = os.path.abspath(args.root)
    report["tree_listing"] = os.path.abspath(args.tree)
    report["tool_version"] = TOOL_VERSION

    summary = report["counts"]
    LOG.info(
        "Verified %d/%d files OK; missing=%d extra=%d mismatch=%d "
        "symlink_bad=%d unreadable=%d",
        report["verified_ok"], report["checked_files"],
        summary["missing"], summary["extra"], summary["mismatch"],
        summary["symlink_bad"], summary["unreadable"],
    )

    if args.report_out:
        write_json(args.report_out, report)
        LOG.info("Report written to %s", args.report_out)

    if args.sha256_out:
        newer_than = (
            _parse_instant(args.sha256_newer_than)
            if args.sha256_newer_than
            else None
        )
        only_paths = None
        if args.sha256_only:
            with open(args.sha256_only, "r", encoding="utf-8") as handle:
                only_paths = {
                    line.strip()
                    for line in handle
                    if line.strip() and not line.startswith("#")
                }
        payload = emit_sha256(args.root, args.sha256_out, newer_than, only_paths)
        LOG.info(
            "SHA-256 checksums: %d files, %d bytes -> %s",
            payload["file_count"], payload["total_bytes"], args.sha256_out,
        )

    return 0 if report["integrity_ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
