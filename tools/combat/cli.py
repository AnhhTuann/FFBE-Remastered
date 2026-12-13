"""V2.12A combat canonicalization CLI.

Usage:
  python3 -m tools.combat.cli inventory
  python3 -m tools.combat.cli build [--norm DIR] [--out DIR]
  python3 -m tools.combat.cli verify [--out DIR]
  python3 -m tools.combat.cli report [--out DIR] [--report PATH]
"""

from __future__ import annotations

import argparse
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, ROOT)

from tools.combat import (convert, effects, engine_profile, inventory,
                          integrity, schema)

DEFAULT_NORM = os.path.join(ROOT, "content-local", "normalized")
DEFAULT_OUT = os.path.join(ROOT, "content-local", "combat")
DEFAULT_REPORT = os.path.join(
    ROOT, "content-local", "reports", "v2.12a", "integrity.json")


def _paths(args):
    norm = os.path.abspath(args.norm or DEFAULT_NORM)
    out = os.path.abspath(args.out or DEFAULT_OUT)
    return norm, out


def cmd_inventory(args):
    norm, _ = _paths(args)
    inv = inventory.inventory(norm)
    out = os.path.join(ROOT, "content-local", "reports", "v2.12a",
                       "inventory.json")
    inventory.write_inventory(inv, out)
    print(json.dumps({
        "total_normalized_records": inv["total_normalized_records"],
        "combat_relevant_records": inv["combat_relevant_records"],
        "providers": inv["providers"],
        "regions": inv["regions"],
        "record_classes": inv["record_classes"],
        "report": out,
    }, indent=2, sort_keys=True))
    return 0


def cmd_build(args):
    norm, out = _paths(args)
    stats = convert.build(norm, out)
    print(json.dumps({"combat_records": stats["combat_records"],
                      "input_records": stats["input_records"],
                      "skipped_noncombat": stats["skipped_noncombat"],
                      "per_entity": stats["per_entity"],
                      "errors": len(stats["errors"]),
                      "out": out}, indent=2, sort_keys=True))
    if stats["errors"]:
        for e in stats["errors"][:20]:
            print("ERROR:", e, file=sys.stderr)
        return 1
    return 0


def cmd_verify(args):
    _, out = _paths(args)
    canon = os.path.join(out, "canonical")
    quarantine = os.path.join(out, "quarantine")
    if not os.path.isdir(canon):
        print(f"no canonical output at {canon}", file=sys.stderr)
        return 1
    report = integrity.validate_output(canon, quarantine)
    path = args.report or DEFAULT_REPORT
    integrity.write_report(report, path)
    summary = {k: report[k] for k in
               ("records", "unique_ids", "schema_errors",
                "duplicate_ids", "missing_refs", "hit_inconsistencies",
                "unknown_opcode_records", "quarantined")}
    summary["regional_collision_kinds"] = len(
        report["regional_collisions"])
    summary["report"] = path
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0 if report["schema_errors"] == 0 else 1


def cmd_report(args):
    _, out = _paths(args)
    canon = os.path.join(out, "canonical")
    quarantine = os.path.join(out, "quarantine")
    report = integrity.validate_output(canon, quarantine)
    reg = effects.registry_stats()
    report["effect_registry"] = reg
    path = args.report or DEFAULT_REPORT
    integrity.write_report(report, path)
    print(json.dumps({"report": path,
                      "records": report["records"],
                      "schema_errors": report["schema_errors"],
                      "quarantined": report["quarantined"],
                      "registry": reg}, indent=2, sort_keys=True))
    return 0


def cmd_engine(args):
    _, out = _paths(args)
    canon = os.path.join(out, "canonical")
    engine_dir = os.path.join(out, "engine")
    if not os.path.isdir(canon):
        print(f"no canonical output at {canon}", file=sys.stderr)
        return 1
    summary = engine_profile.build(canon, engine_dir)
    print(json.dumps({k: summary[k] for k in
                      ("records", "eligible", "rejected",
                       "rejection_reasons", "id_universe")},
                     indent=2, sort_keys=True))
    print("engine dir:", engine_dir)
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="tools.combat.cli")
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("inventory", "build", "verify", "report", "engine"):
        p = sub.add_parser(name)
        p.add_argument("--norm", default=None)
        p.add_argument("--out", default=None)
        p.add_argument("--report", default=None)
        p.set_defaults(func={
            "inventory": cmd_inventory, "build": cmd_build,
            "verify": cmd_verify, "report": cmd_report,
            "engine": cmd_engine}[name])
    args = ap.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
