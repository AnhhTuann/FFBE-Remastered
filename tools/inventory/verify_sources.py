#!/usr/bin/env python3
"""Verify all acquired provider datasets against their manifests.

Checks, for every provider revision under ``content-local``:

- Manifest structure is validated strictly: non-empty pack list, every
  pack requires ``id``, positive ``size`` and a 64-hex ``sha256``.
- Each manifest pack maps to ``archives/<provider>/<rev>/<id>.zip`` and
  the file exists with the manifest-declared size and SHA-256.
- Packs missing on disk may be *deduplicated*: downloader stores identical
  digests once, so a missing file is acceptable only when another verified
  pack (any provider) owns the same SHA-256.
- Elvlin additionally verifies extracted trees against ZIP member
  inventories: names, sizes AND decompressed-content SHA-256, with
  unreadable files counted as failures.
- DaddyRaegen verifies the persistent checkout against the pinned Git
  tree at the full revision (not HEAD). The validated ``git ls-tree``
  inventory is persisted under ``content-local/sources/daddyraegen/`` so
  verification does not depend on ``/tmp``.

Writes a JSON report. Fails closed: any missing/corrupt/unreadable entry
makes the report ``integrity_ok: false``.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import zipfile
from collections import Counter
from typing import Any, Optional

CHUNK = 1 << 20
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCES = os.path.join(ROOT, "content-local", "sources")
ARCHIVES = os.path.join(ROOT, "content-local", "archives")
EXTRACTED = os.path.join(ROOT, "content-local", "extracted")

DR_REVISION = "f82d603c90ec799f539280267d3af7589c79f117"
DR_TREE_FILE = os.path.join(
    SOURCES, "daddyraegen", f"{DR_REVISION[:7]}-git-tree.txt"
)


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(CHUNK), b""):
            digest.update(block)
    return digest.hexdigest()


def sha256_stream(stream) -> str:
    digest = hashlib.sha256()
    for block in iter(lambda: stream.read(CHUNK), b""):
        digest.update(block)
    return digest.hexdigest()


def load_manifest(provider: str, revision: str) -> dict[str, Any]:
    """Load and strictly validate a provider manifest.

    Raises ``ValueError`` on malformed structure so verification fails
    closed instead of silently skipping checksum checks.
    """
    path = os.path.join(SOURCES, provider, revision, "latest.json")
    with open(path, "r", encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"{path}: manifest is not a JSON object")
    packs = data.get("packs")
    if not isinstance(packs, list) or not packs:
        raise ValueError(f"{path}: manifest has no packs")
    seen_ids: set[str] = set()
    for i, pack in enumerate(packs):
        if not isinstance(pack, dict):
            raise ValueError(f"{path}: packs[{i}] is not an object")
        entry_id = pack.get("id")
        if not isinstance(entry_id, str) or not entry_id:
            raise ValueError(f"{path}: packs[{i}] missing/invalid id")
        if entry_id in seen_ids:
            raise ValueError(f"{path}: duplicate pack id {entry_id!r}")
        seen_ids.add(entry_id)
        size = pack.get("size")
        if not isinstance(size, int) or size < 0:
            raise ValueError(f"{path}: pack {entry_id!r} missing/invalid size")
        sha = pack.get("sha256")
        if not isinstance(sha, str) or not SHA256_RE.fullmatch(sha):
            raise ValueError(
                f"{path}: pack {entry_id!r} missing/invalid sha256"
            )
    return data


def verify_manifest_packs(provider: str, revision: str) -> dict[str, Any]:
    """Verify every pack in a provider manifest against its zip on disk."""
    manifest = load_manifest(provider, revision)
    rev_dir = os.path.join(ARCHIVES, provider, revision)
    results = []
    ok = True
    for pack in manifest.get("packs", []):
        entry_id = pack["id"]
        expected_size = pack["size"]
        expected_sha = pack["sha256"]
        zpath = os.path.join(rev_dir, f"{entry_id}.zip")
        rec: dict[str, Any] = {
            "id": entry_id,
            "path": os.path.relpath(zpath, ROOT),
            "expected_size": expected_size,
            "expected_sha256": expected_sha,
        }
        if not os.path.isfile(zpath):
            rec["status"] = "missing"
            results.append(rec)
            ok = False
            continue
        actual_size = os.path.getsize(zpath)
        rec["actual_size"] = actual_size
        if actual_size != expected_size:
            rec["status"] = "size_mismatch"
            results.append(rec)
            ok = False
            continue
        actual_sha = sha256_file(zpath)
        rec["actual_sha256"] = actual_sha
        if actual_sha != expected_sha:
            rec["status"] = "sha256_mismatch"
            results.append(rec)
            ok = False
            continue
        rec["status"] = "verified"
        results.append(rec)
    return {
        "provider": provider,
        "revision": revision,
        "manifest_revision": manifest.get("revision"),
        "packs_expected": len(manifest.get("packs", [])),
        "packs_on_disk": len(
            [f for f in os.listdir(rev_dir) if f.endswith(".zip")]
        )
        if os.path.isdir(rev_dir)
        else 0,
        "packs": results,
        "verified": sum(1 for r in results if r["status"] == "verified"),
        "missing": [r["id"] for r in results if r["status"] == "missing"],
        "corrupt": [
            r["id"]
            for r in results
            if r["status"] in ("size_mismatch", "sha256_mismatch")
        ],
        "integrity_ok": ok and all(
            r["status"] == "verified" for r in results
        ),
    }


def resolve_dedup(all_reports: list[dict[str, Any]]) -> None:
    """Mark missing packs as deduplicated when another provider owns the digest."""
    digest_owner: dict[str, tuple[str, str]] = {}
    for rep in all_reports:
        for pack in rep["packs"]:
            if pack.get("status") == "verified" and pack.get("actual_sha256"):
                digest_owner[pack["actual_sha256"]] = (
                    rep["provider"],
                    pack["id"],
                )
    for rep in all_reports:
        for pack in rep["packs"]:
            if pack["status"] != "missing":
                continue
            expected = pack.get("expected_sha256")
            owner = digest_owner.get(expected or "")
            if owner and owner[0] != rep["provider"]:
                pack["status"] = "deduplicated"
                pack["dedup_owner"] = f"{owner[0]}:{owner[1]}"
                rep["missing"].remove(pack["id"])
                rep["deduplicated"] = rep.get("deduplicated", []) + [pack["id"]]
                rep["verified"] += 1
                rep["integrity_ok"] = all(
                    r["status"] in ("verified", "deduplicated")
                    for r in rep["packs"]
                ) and not rep["corrupt"]


def verify_pack_extraction(zpath: str, ext_dir: str,
                           check_content: bool = True) -> dict[str, Any]:
    """Compare one extracted tree against its ZIP member inventory.

    For every unique member name: extracted file must exist, match the
    member's uncompressed size, and its SHA-256 must equal the SHA-256 of
    the decompressed member stream. Unreadable files fail closed.
    """
    member_sizes: dict[str, int] = {}
    member_dupes: dict[str, int] = {}
    logical = 0
    with zipfile.ZipFile(zpath) as zf:
        for info in zf.infolist():
            logical += 1
            if info.filename in member_sizes:
                member_dupes[info.filename] = member_dupes.get(info.filename, 1) + 1
            else:
                member_sizes[info.filename] = info.file_size

    disk_files: dict[str, int] = {}
    unreadable_disk: list[str] = []
    if os.path.isdir(ext_dir):
        for dirpath, _dirs, files in os.walk(ext_dir):
            for fn in files:
                fp = os.path.join(dirpath, fn)
                rel = os.path.relpath(fp, ext_dir)
                try:
                    disk_files[rel] = os.path.getsize(fp)
                except OSError:
                    unreadable_disk.append(rel)

    missing = sorted(set(member_sizes) - set(disk_files))
    extra = sorted(set(disk_files) - set(member_sizes))
    size_mismatch = sorted(
        n for n in set(member_sizes) & set(disk_files)
        if disk_files[n] != member_sizes[n]
    )
    content_mismatch: list[str] = []
    unreadable_members: list[str] = []
    hashed = 0
    hashed_bytes = 0
    unique_hashes: set[str] = set()

    # Stream-decompress each member and compare content SHA-256.
    if check_content:
        with zipfile.ZipFile(zpath) as zf:
            for name in member_sizes:
                if name not in disk_files:
                    continue
                fp = os.path.join(ext_dir, name)
                try:
                    with zf.open(name) as stream, open(fp, "rb") as handle:
                        member_sha = sha256_stream(stream)
                        file_sha = sha256_stream(handle)
                except (OSError, zipfile.BadZipFile, RuntimeError) as exc:
                    unreadable_members.append(f"{name}: {exc}")
                    continue
                hashed += 1
                hashed_bytes += member_sizes[name]
                unique_hashes.add(file_sha)
                if member_sha != file_sha:
                    content_mismatch.append(name)
    else:
        for name in member_sizes:
            if name in disk_files:
                try:
                    unique_hashes.add(sha256_file(os.path.join(ext_dir, name)))
                    hashed += 1
                    hashed_bytes += member_sizes[name]
                except OSError:
                    unreadable_members.append(name)

    ok = not (
        missing or extra or size_mismatch or content_mismatch
        or unreadable_disk or unreadable_members
    )
    return {
        "logical_entries": logical,
        "unique_member_names": len(member_sizes),
        "duplicate_member_paths": member_dupes,
        "physical_files": len(disk_files),
        "unique_content_hashes": len(unique_hashes),
        "hashed_members": hashed,
        "hashed_bytes": hashed_bytes,
        "missing_members": len(missing),
        "extra_files": len(extra),
        "size_mismatches": len(size_mismatch),
        "content_mismatches": len(content_mismatch),
        "unreadable_disk_files": len(unreadable_disk),
        "unreadable_members": len(unreadable_members),
        "missing_sample": missing[:20],
        "extra_sample": extra[:20],
        "size_mismatch_sample": size_mismatch[:20],
        "content_mismatch_sample": content_mismatch[:20],
        "unreadable_sample": (unreadable_disk + unreadable_members)[:20],
        "integrity_ok": ok,
    }


def verify_elvlin_extraction(rev_dir: Optional[str] = None,
                             ext_root: Optional[str] = None,
                             check_content: bool = True) -> dict[str, Any]:
    """Compare extracted Elvlin trees with ZIP member inventories."""
    if rev_dir is None:
        rev_dir = os.path.join(ARCHIVES, "elvlin", "39")
    if ext_root is None:
        ext_root = os.path.join(EXTRACTED, "elvlin", "39")
    packs = []
    totals = Counter()
    ok = True
    for zname in sorted(os.listdir(rev_dir)):
        if not zname.endswith(".zip"):
            continue
        pack_id = zname[:-4]
        res = verify_pack_extraction(
            os.path.join(rev_dir, zname),
            os.path.join(ext_root, pack_id),
            check_content=check_content,
        )
        res["id"] = pack_id
        for key in (
            "logical_entries", "unique_member_names", "duplicate_member_paths",
            "physical_files", "unique_content_hashes", "hashed_members",
            "hashed_bytes", "missing_members", "extra_files",
            "size_mismatches", "content_mismatches",
            "unreadable_disk_files", "unreadable_members",
        ):
            value = res[key]
            if key == "duplicate_member_paths":
                totals["duplicate_member_paths"] += sum(
                    c - 1 for c in value.values()
                )
            else:
                totals[key] += value
        ok = ok and res["integrity_ok"]
        packs.append(res)
    return {
        "provider": "elvlin",
        "revision": "39",
        "extract_root": os.path.relpath(ext_root, ROOT),
        "packs": packs,
        "totals": dict(totals),
        "integrity_ok": ok,
    }


def _git(repo_dir: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", repo_dir, *args],
        capture_output=True,
        text=True,
    )


def dr_tree_inventory(repo_dir: Optional[str]) -> tuple[str, str]:
    """Return (tree_text, source) for the pinned DaddyRaegen revision.

    Prefers a live ``git ls-tree`` at the pinned full revision; falls back
    to the persisted validated tree file so verification does not depend
    on ``/tmp``. Persists fresh output for future offline runs.
    """
    if repo_dir:
        exists = _git(repo_dir, "cat-file", "-e", f"{DR_REVISION}^{{commit}}")
        if exists.returncode == 0:
            out = _git(repo_dir, "ls-tree", "-r", DR_REVISION)
            if out.returncode == 0:
                os.makedirs(os.path.dirname(DR_TREE_FILE), exist_ok=True)
                with open(DR_TREE_FILE, "w", encoding="utf-8") as handle:
                    handle.write(out.stdout)
                return out.stdout, f"git:{repo_dir}@{DR_REVISION}"
    if os.path.isfile(DR_TREE_FILE):
        with open(DR_TREE_FILE, "r", encoding="utf-8") as handle:
            return handle.read(), f"persisted:{DR_TREE_FILE}"
    raise RuntimeError(
        "no Git repo with pinned revision and no persisted tree file"
    )


def verify_daddyraegen(repo_dir: Optional[str], revision: str) -> dict[str, Any]:
    """Verify persistent checkout vs pinned Git tree + full SHA-256 inventory."""
    sys.path.insert(0, os.path.join(ROOT, "tools", "inventory"))
    import verify_checkout  # noqa: E402

    persistent = os.path.join(ARCHIVES, "daddyraegen", revision)
    tree_text, tree_source = dr_tree_inventory(repo_dir)
    tree_path = os.path.join("/tmp", "dr_tree_verify.txt")
    with open(tree_path, "w", encoding="utf-8") as handle:
        handle.write(tree_text)
    expected = verify_checkout.parse_git_tree(tree_path)
    report = verify_checkout.verify_tree(persistent, expected)

    # Complete SHA-256 inventory of every persistent file.
    inventory: dict[str, dict[str, Any]] = {}
    total_bytes = 0
    for dirpath, _dirs, files in os.walk(persistent):
        for fn in files:
            fp = os.path.join(dirpath, fn)
            rel = os.path.relpath(fp, persistent)
            try:
                st = os.lstat(fp)
                if not os.path.isfile(fp) or os.path.islink(fp):
                    inventory[rel] = {"type": "non_regular"}
                    continue
                digest = sha256_file(fp)
                inventory[rel] = {
                    "sha256": digest,
                    "size": st.st_size,
                }
                total_bytes += st.st_size
            except OSError as exc:
                inventory[rel] = {"error": str(exc)}
    inv_path = os.path.join(
        SOURCES, "daddyraegen", f"{revision}-sha256.json"
    )
    with open(inv_path, "w", encoding="utf-8") as handle:
        json.dump(
            {
                "provider": "daddyraegen",
                "revision": revision,
                "persistent_root": os.path.relpath(persistent, ROOT),
                "file_count": len(inventory),
                "total_bytes": total_bytes,
                "files": inventory,
            },
            handle,
        )
    return {
        "provider": "daddyraegen",
        "revision": revision,
        "pinned_revision": DR_REVISION,
        "tree_source": tree_source,
        "persistent_root": os.path.relpath(persistent, ROOT),
        "git_tree_entries": len(expected),
        "verify_report": {
            "checked_files": report["checked_files"],
            "verified_ok": report["verified_ok"],
            "counts": report["counts"],
            "integrity_ok": report["integrity_ok"],
            "missing_sample": report["missing"][:20],
            "extra_sample": report["extra"][:20],
            "mismatch_sample": report["mismatch"][:20],
            "unreadable_sample": report.get("unreadable", [])[:20],
        },
        "sha256_inventory": {
            "path": os.path.relpath(inv_path, ROOT),
            "file_count": len(inventory),
            "total_bytes": total_bytes,
            "errors": sum(1 for v in inventory.values() if "error" in v),
        },
        "integrity_ok": report["integrity_ok"]
        and not any("error" in v for v in inventory.values()),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        default=os.path.join(
            ROOT, "content-local", "reports", "v201f-provider-verification.json"
        ),
    )
    parser.add_argument(
        "--dr-repo",
        default="/tmp/dr_recover/repo",
        help="Git clone used as authoritative DaddyRaegen tree source "
        "(optional when a persisted tree file exists)",
    )
    parser.add_argument(
        "--skip-extraction-hashes",
        action="store_true",
        help="Skip decompressed-content SHA-256 comparison for Elvlin "
        "(size-only check; faster but weaker)",
    )
    args = parser.parse_args()

    report: dict[str, Any] = {"providers": {}}
    archive_reports = []
    errors = []
    for provider, revision in [
        ("aenigmatic-gl", "9572737"),
        ("aenigmatic-jp", "ea7d9fa"),
        ("danugore", "ce7d98a"),
        ("elvlin", "39"),
    ]:
        try:
            rep = verify_manifest_packs(provider, revision)
        except (ValueError, OSError) as exc:
            rep = {
                "provider": provider,
                "revision": revision,
                "integrity_ok": False,
                "error": str(exc),
            }
            errors.append(str(exc))
        archive_reports.append(rep)
        report["providers"][f"{provider}/{revision}"] = rep
    resolve_dedup(archive_reports)

    report["providers"]["elvlin-extraction"] = verify_elvlin_extraction(
        check_content=not args.skip_extraction_hashes
    )
    report["providers"]["daddyraegen"] = verify_daddyraegen(
        args.dr_repo if os.path.isdir(args.dr_repo) else None, "f82d603"
    )

    all_ok = all(
        rep.get("integrity_ok", False) for rep in report["providers"].values()
    )
    report["integrity_ok"] = all_ok
    report["errors"] = errors
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(report, handle, indent=1)
    print(json.dumps({"integrity_ok": all_ok, "out": args.out}))
    for key, rep in report["providers"].items():
        print(
            f"  {key}: ok={rep.get('integrity_ok')} "
            f"verified={rep.get('verified', rep.get('totals', {}).get('physical_files'))}"
        )
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
