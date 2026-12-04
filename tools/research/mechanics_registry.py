#!/usr/bin/env python3
"""Validate/query the V2.04 mechanics registry.

Registry: docs/v2/research/original-ffbe/mechanics_registry.json

Each mechanic carries two independent axes:
  origin:      ORIGINAL_RULE | REMASTERED_ADAPTATION | CUSTOM_EXTENSION
  verification: VERIFIED | PARTIAL | UNVERIFIED | UNAVAILABLE

An ORIGINAL_RULE must not be auto-VERIFIED: VERIFIED requires shipped-data
or reproducible-observation evidence named in `sources`.
"""

from __future__ import annotations

import argparse
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
REGISTRY = os.path.join(
    ROOT, "docs", "v2", "research", "original-ffbe", "mechanics_registry.json"
)

ORIGINS = {"ORIGINAL_RULE", "REMASTERED_ADAPTATION", "CUSTOM_EXTENSION"}
VERIFICATIONS = {"VERIFIED", "PARTIAL", "UNVERIFIED", "UNAVAILABLE"}
# Evidence classes, strongest first. VERIFIED requires at least one
# source of a class that constitutes direct evidence.
SOURCE_CLASSES = {
    "shipped_data", "official_doc", "reproducible_observation",
    "community_wiki", "community_calc", "prior_research",
    "owner_requirement", "unavailable_in_acquired",
}
VERIFIED_CLASSES = {"shipped_data", "official_doc",
                    "reproducible_observation"}
REQUIRED = ("id", "subsystem", "region_era", "description",
            "formula_or_rule", "sources", "origin", "verification",
            "exceptions", "unresolved", "milestone")


def load(path: str = REGISTRY) -> dict:
    with open(path, "r", encoding="utf-8") as handle:
        return json.load(handle)


def validate(doc: dict) -> list[str]:
    errors = []
    seen = set()
    for i, m in enumerate(doc.get("mechanics", [])):
        where = f"mechanics[{i}] ({m.get('id', '?')})"
        for field in REQUIRED:
            if field not in m:
                errors.append(f"{where}: missing '{field}'")
        cid = m.get("id")
        if cid in seen:
            errors.append(f"{where}: duplicate id")
        seen.add(cid)
        if m.get("origin") not in ORIGINS:
            errors.append(f"{where}: bad origin {m.get('origin')!r}")
        if m.get("verification") not in VERIFICATIONS:
            errors.append(f"{where}: bad verification {m.get('verification')!r}")
        srcs = m.get("sources")
        if not srcs:
            errors.append(f"{where}: no sources")
        else:
            for j, s in enumerate(srcs):
                if not isinstance(s, dict) or not s.get("ref") \
                        or s.get("class") not in SOURCE_CLASSES:
                    errors.append(
                        f"{where}: sources[{j}] must be "
                        "{ref, class} with class in "
                        f"{sorted(SOURCE_CLASSES)}")
        if m.get("verification") in ("UNVERIFIED", "UNAVAILABLE") \
                and not str(m.get("unresolved") or "").strip():
            errors.append(f"{where}: {m.get('verification')} w/o unresolved")
        # VERIFIED fails closed: needs >=1 direct-evidence source.
        if m.get("verification") == "VERIFIED" and not any(
                isinstance(s, dict) and s.get("class") in VERIFIED_CLASSES
                for s in (srcs or [])):
            errors.append(
                f"{where}: VERIFIED lacks direct-evidence source "
                f"(need class in {sorted(VERIFIED_CLASSES)})")
    return errors


def stats(doc: dict) -> dict:
    by_v = {}
    by_o = {}
    by_s = {}
    for m in doc.get("mechanics", []):
        by_v[m["verification"]] = by_v.get(m["verification"], 0) + 1
        by_o[m["origin"]] = by_o.get(m["origin"], 0) + 1
        by_s[m["subsystem"]] = by_s.get(m["subsystem"], 0) + 1
    return {"total": len(doc.get("mechanics", [])),
            "by_verification": by_v, "by_origin": by_o,
            "by_subsystem": by_s}


def query(doc: dict, verification=None, subsystem=None, origin=None,
          text=None, limit=50):
    needle = (text or "").lower()
    out = []
    for m in doc.get("mechanics", []):
        if verification and m["verification"] != verification:
            continue
        if subsystem and m["subsystem"] != subsystem:
            continue
        if origin and m["origin"] != origin:
            continue
        if needle and needle not in json.dumps(m).lower():
            continue
        out.append(m)
        if len(out) >= limit:
            break
    return out


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--registry", default=REGISTRY)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("validate")
    sub.add_parser("stats")
    q = sub.add_parser("query")
    q.add_argument("--verification")
    q.add_argument("--subsystem")
    q.add_argument("--origin")
    q.add_argument("--text")
    q.add_argument("--limit", type=int, default=50)
    args = p.parse_args(argv)
    doc = load(args.registry)
    if args.cmd == "validate":
        errs = validate(doc)
        for e in errs:
            print("ERROR:", e)
        if errs:
            return 1
        print(f"OK: {len(doc.get('mechanics', []))} mechanics valid")
        return 0
    if args.cmd == "stats":
        print(json.dumps(stats(doc), indent=2, sort_keys=True))
        return 0
    for m in query(doc, args.verification, args.subsystem, args.origin,
                   args.text, args.limit):
        print(f"{m['id']} [{m['verification']}/{m['origin']}] "
              f"{m['subsystem']}: {m['description'][:110]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
