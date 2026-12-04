#!/usr/bin/env python3
"""Evidence registry for V2.03 Exvius Offline research.

Loads ``docs/v2/research/exvius-offline/evidence_registry.json`` — a curated
set of research claims about the reference project, each tied to an exact
source revision, file/symbol and an honest status. The registry records
*claims about sources*; it is not game data and contains no copyrighted
content.

Statuses: SOURCE_CONFIRMED, DOCUMENTED, DATA_SUPPORTED, HYPOTHESIS,
UNVERIFIED, UNAVAILABLE.

CLI:
    evidence_registry.py validate           # schema + referential checks
    evidence_registry.py stats              # counts by status/subsystem
    evidence_registry.py query --status X --subsystem Y [--text T]
"""

from __future__ import annotations

import argparse
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
REGISTRY_PATH = os.path.join(
    ROOT, "docs", "v2", "research", "exvius-offline", "evidence_registry.json"
)

STATUSES = {
    "SOURCE_CONFIRMED",
    "DOCUMENTED",
    "DATA_SUPPORTED",
    "HYPOTHESIS",
    "UNVERIFIED",
    "UNAVAILABLE",
}
ORIGIN = {
    "original", "offline_modified", "community", "authored", "mixed",
    "owner", "unknown",
    "original+offline_modified", "community+authored",
}
REQUIRED = (
    "id", "subsystem", "source_url", "revision", "source_ref",
    "summary", "origin", "status", "uncertainty", "rights",
)


def load(path: str = REGISTRY_PATH) -> dict:
    with open(path, "r", encoding="utf-8") as handle:
        return json.load(handle)


def iter_claims(doc: dict):
    return doc.get("claims", [])


def validate(doc: dict) -> list[str]:
    errors: list[str] = []
    claims = iter_claims(doc)
    seen: set[str] = set()
    for i, claim in enumerate(claims):
        where = f"claims[{i}] ({claim.get('id', '?')})"
        for field in REQUIRED:
            if field not in claim:
                errors.append(f"{where}: missing '{field}'")
            elif field != "uncertainty" and claim[field] in (None, ""):
                errors.append(f"{where}: empty '{field}'")
        cid = claim.get("id")
        if cid in seen:
            errors.append(f"{where}: duplicate id")
        seen.add(cid)
        if claim.get("status") not in STATUSES:
            errors.append(f"{where}: bad status {claim.get('status')!r}")
        if claim.get("origin") not in ORIGIN:
            errors.append(f"{where}: bad origin {claim.get('origin')!r}")
        # Status honesty: UNVERIFIED/UNAVAILABLE must carry uncertainty text.
        if claim.get("status") in ("UNVERIFIED", "UNAVAILABLE") and not str(
            claim.get("uncertainty") or ""
        ).strip():
            errors.append(f"{where}: {claim.get('status')} without uncertainty")
        # SOURCE_CONFIRMED requires a concrete source_ref.
        if claim.get("status") == "SOURCE_CONFIRMED" and not str(
            claim.get("source_ref") or ""
        ).strip():
            errors.append(f"{where}: SOURCE_CONFIRMED without source_ref")
    return errors


def stats(doc: dict) -> dict:
    by_status: dict[str, int] = {}
    by_subsystem: dict[str, int] = {}
    by_origin: dict[str, int] = {}
    for claim in iter_claims(doc):
        by_status[claim["status"]] = by_status.get(claim["status"], 0) + 1
        by_subsystem[claim["subsystem"]] = (
            by_subsystem.get(claim["subsystem"], 0) + 1
        )
        by_origin[claim["origin"]] = by_origin.get(claim["origin"], 0) + 1
    return {
        "total": len(iter_claims(doc)),
        "by_status": by_status,
        "by_subsystem": by_subsystem,
        "by_origin": by_origin,
        "meta": doc.get("meta", {}),
    }


def query(doc: dict, status: str | None, subsystem: str | None,
          text: str | None, limit: int = 50) -> list[dict]:
    out = []
    needle = (text or "").lower()
    for claim in iter_claims(doc):
        if status and claim["status"] != status:
            continue
        if subsystem and claim["subsystem"] != subsystem:
            continue
        if needle and needle not in json.dumps(claim).lower():
            continue
        out.append(claim)
        if len(out) >= limit:
            break
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--registry", default=REGISTRY_PATH)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("validate")
    sub.add_parser("stats")
    q = sub.add_parser("query")
    q.add_argument("--status")
    q.add_argument("--subsystem")
    q.add_argument("--text")
    q.add_argument("--limit", type=int, default=50)
    args = parser.parse_args(argv)

    doc = load(args.registry)
    if args.cmd == "validate":
        errors = validate(doc)
        if errors:
            for err in errors:
                print("ERROR:", err)
            return 1
        print(f"OK: {len(iter_claims(doc))} claims valid")
        return 0
    if args.cmd == "stats":
        print(json.dumps(stats(doc), indent=2, sort_keys=True))
        return 0
    rows = query(doc, args.status, args.subsystem, args.text, args.limit)
    for claim in rows:
        print(
            f"{claim['id']} [{claim['status']}/{claim['origin']}] "
            f"{claim['subsystem']}: {claim['summary'][:120]}"
        )
    print(f"-- {len(rows)} claim(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
