#!/usr/bin/env python3
"""Verify all acquired provider datasets against their manifests.

Checks, for every provider revision under ``content-local``:

- Each manifest pack maps to ``archives/<provider>/<rev>/<id>.zip`` and the
  file exists with the manifest-declared size and SHA-256.
- Packs missing on disk may be *deduplicated*: downloader stores identical
  digests once, so a missing file is acceptable only when another verified
  pack (any provider) owns the same SHA-256.
- Elvlin additionally verifies extracted trees against ZIP member
  inventories (names, sizes, duplicates, unique content hashes).
- DaddyRaegen verifies the persistent checkout against the pinned Git tree
  and emits a complete SHA-256 inventory of every persistent file.

Writes a JSON report. Fails closed: any missing/corrupt entry makes the
report ``integrity_ok: false``.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
import zipfile
from collections import Counter
from typing import Any, Optional

CHUNK = 1 << 20

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCES = os.path.join(ROOT, "content-local", "sources")
ARCHIVES = os.path.join(ROOT, "content-local", "archives")
EXTRACTED = os.path.join(ROOT, "content-local", "extracted")


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(CHUNK), b""):
            digest.update(block)
    return digest.hexdigest()


def load_manifest(provider: str, revision: str) -> dict[str, Any]:
    path = os.path.join(SOURCES, provider, revision, "latest.json")
    with open(path, "r", encoding="utf-8") as handle:
        return json.load(handle)


def zip_members(path: str) -> tuple[list[tuple[str, int]], dict[str, int]]:
    """Return (member name list, name->count) for a zip archive."""
    names: list[str] = []
    with zipfile.ZipFile(path) as zf:
        for info in zf.infolist():
            names.append(info.filename)
    return names, dict(Counter(names))


def verify_manifest_packs(provider: str, revision: str) -> dict[str, Any]:
    """Verify every pack in a provider manifest against its zip on disk."""
    manifest = load_manifest(provider, revision)
    rev_dir = os.path.join(ARCHIVES, provider, revision)
    results = []
    ok = True
    for pack in manifest.get("packs", []):
        entry_id = pack["id"]
        expected_size = pack.get("size")
        expected_sha = pack.get("sha256")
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
        if expected_size is not None and actual_size != expected_size:
            rec["status"] = "size_mismatch"
            results.append(rec)
            ok = False
            continue
        actual_sha = sha256_file(zpath)
        rec["actual_sha256"] = actual_sha
        if expected_sha and actual_sha != expected_sha:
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


def resolve_dedup(report: dict[str, Any], all_reports: list[dict[str, Any]]) -> None:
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


def verify_elvlin_extraction() -> dict[str, Any]:
    """Compare extracted Elvlin trees with ZIP member inventories."""
    rev_dir = os.path.join(ARCHIVES, "elvlin", "39")
    ext_root = os.path.join(EXTRACTED, "elvlin", "39")
    packs = []
    totals = Counter()
    ok = True
    for zname in sorted(os.listdir(rev_dir)):
        if not zname.endswith(".zip"):
            continue
        pack_id = zname[:-4]
        zpath = os.path.join(rev_dir, zname)
        members, name_counts = zip_members(zpath)
        dup_members = {n: c for n, c in name_counts.items() if c > 1}
        logical_entries = len(members)
        unique_names = len(name_counts)
        ext_dir = os.path.join(ext_root, pack_id)
        physical = 0
        size_mismatch = []
        if os.path.isdir(ext_dir):
            disk_files = {}
            for dirpath, _dirs, files in os.walk(ext_dir):
                for fn in files:
                    fp = os.path.join(dirpath, fn)
                    rel = os.path.relpath(fp, ext_root)
                    disk_files[rel] = os.path.getsize(fp)
                    physical += 1
        else:
            disk_files = {}
        # member sizes from zip
        member_sizes: dict[str, int] = {}
        with zipfile.ZipFile(zpath) as zf:
            for info in zf.infolist():
                if info.filename not in member_sizes:
                    member_sizes[info.filename] = info.file_size
        expected_rel = {f"{pack_id}/{n}": s for n, s in member_sizes.items()}
        missing = sorted(set(expected_rel) - set(disk_files))
        extra = sorted(set(disk_files) - set(expected_rel))
        for rel in set(expected_rel) & set(disk_files):
            if disk_files[rel] != expected_rel[rel]:
                size_mismatch.append(rel)
        # unique content hashes of extracted files
        unique_hashes = set()
        hashed_bytes = 0
        for rel in disk_files:
            fp = os.path.join(ext_root, rel)
            try:
                unique_hashes.add(sha256_file(fp))
                hashed_bytes += disk_files[rel]
            except OSError:
                pass
        pack_ok = not (missing or extra or size_mismatch)
        ok = ok and pack_ok
        totals["logical_entries"] += logical_entries
        totals["unique_member_names"] += unique_names
        totals["duplicate_member_names"] += sum(
            c - 1 for c in dup_members.values()
        )
        totals["physical_files"] += physical
        totals["missing_members"] += len(missing)
        totals["extra_files"] += len(extra)
        totals["size_mismatches"] += len(size_mismatch)
        packs.append(
            {
                "id": pack_id,
                "logical_entries": logical_entries,
                "unique_member_names": unique_names,
                "duplicate_member_paths": dup_members,
                "physical_files": physical,
                "unique_content_hashes": len(unique_hashes),
                "hashed_bytes": hashed_bytes,
                "missing_members": len(missing),
                "extra_files": len(extra),
                "size_mismatches": len(size_mismatch),
                "missing_sample": missing[:20],
                "extra_sample": extra[:20],
                "size_mismatch_sample": size_mismatch[:20],
                "integrity_ok": pack_ok,
            }
        )
    return {
        "provider": "elvlin",
        "revision": "39",
        "extract_root": os.path.relpath(ext_root, ROOT),
        "packs": packs,
        "totals": dict(totals),
        "integrity_ok": ok,
    }


def verify_daddyraegen(repo_dir: str, revision: str) -> dict[str, Any]:
    """Verify persistent checkout vs pinned Git tree + full SHA-256 inventory."""
    sys.path.insert(0, os.path.join(ROOT, "tools", "inventory"))
    import verify_checkout  # noqa: E402

    persistent = os.path.join(ARCHIVES, "daddyraegen", revision)
    tree_out = subprocess.run(
        ["git", "-C", repo_dir, "ls-tree", "-r", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    tree_path = os.path.join("/tmp", "dr_tree_rerun.txt")
    with open(tree_path, "w", encoding="utf-8") as handle:
        handle.write(tree_out)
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
        help="Blobless clone used as authoritative DaddyRaegen Git tree",
    )
    args = parser.parse_args()

    report: dict[str, Any] = {"providers": {}}
    archive_reports = []
    for provider, revision in [
        ("aenigmatic-gl", "9572737"),
        ("aenigmatic-jp", "ea7d9fa"),
        ("danugore", "ce7d98a"),
        ("elvlin", "39"),
    ]:
        rep = verify_manifest_packs(provider, revision)
        archive_reports.append(rep)
        report["providers"][f"{provider}/{revision}"] = rep
    resolve_dedup(report["providers"], archive_reports)

    report["providers"]["elvlin-extraction"] = verify_elvlin_extraction()
    report["providers"]["daddyraegen"] = verify_daddyraegen(
        args.dr_repo, "f82d603"
    )

    all_ok = all(
        rep["integrity_ok"] for rep in report["providers"].values()
    )
    report["integrity_ok"] = all_ok
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(report, handle, indent=1)
    print(json.dumps({"integrity_ok": all_ok, "out": args.out}))
    for key, rep in report["providers"].items():
        print(
            f"  {key}: ok={rep['integrity_ok']} "
            f"verified={rep.get('verified', rep.get('totals', {}).get('physical_files'))}"
        )
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
