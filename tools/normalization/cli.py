"""V2.07 normalization CLI.

Commands: normalize, resume, status, summary, provider, entity,
search, inspect, references, collisions, gaps, quarantine, validate
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "data_architecture"))
import pipeline  # noqa: E402
import identity as ident  # noqa: E402
import schemas as schema_mod  # noqa: E402

OUT = pipeline.OUT
SCHEMA = schema_mod.load_schema()


def _iter_norm(entity=None, region=None):
    base = OUT
    for ent in sorted(os.listdir(base)):
        if entity and ent != entity:
            continue
        edir = os.path.join(base, ent)
        if not os.path.isdir(edir):
            continue
        for fn in sorted(os.listdir(edir)):
            if region and f"__{region}." not in fn and \
                    not fn.startswith(f"{region}__"):
                continue
            path = os.path.join(edir, fn)
            if not path.endswith(".gz"):
                continue
            with gzip.open(path, "rt", encoding="utf-8") as fh:
                for line in fh:
                    yield ent, json.loads(line)


def cmd_normalize(args):
    providers = args.provider.split(",") if args.provider else None
    stats = pipeline.run(providers=providers, force=args.force,
                         limit_files=args.limit)
    print(json.dumps(stats, indent=2, default=str))
    return 0


def cmd_status(_args):
    state_p = pipeline.STATE_PATH
    if os.path.exists(state_p):
        st = json.load(open(state_p))
        print(f"tracked source files: {len(st)}")
    else:
        print("no state (not yet normalized)")
    total = 0
    for ent in sorted(os.listdir(OUT)):
        edir = os.path.join(OUT, ent)
        if not os.path.isdir(edir):
            continue
        n = 0
        for fn in os.listdir(edir):
            p = os.path.join(edir, fn)
            if p.endswith(".gz"):
                with gzip.open(p, "rt") as fh:
                    n += sum(1 for _ in fh)
        total += n
        print(f"  {ent}: {n} records")
    print(f"total normalized records: {total}")
    return 0


def cmd_summary(_args):
    by_ent, by_reg, by_prov = {}, {}, {}
    for ent, row in _iter_norm():
        by_ent[ent] = by_ent.get(ent, 0) + 1
        by_reg[row.get("region","?")] = by_reg.get(row.get("region","?"), 0) + 1
        by_prov[row.get("provider","?")] = by_prov.get(row.get("provider","?"), 0) + 1
    print(json.dumps({"by_entity": by_ent, "by_region": by_reg,
                      "by_provider": by_prov}, indent=2, sort_keys=True))
    return 0


def cmd_provider(args):
    n = 0
    for ent, row in _iter_norm():
        if row.get("provider","?") == args.name:
            n += 1
    print(f"{args.name}: {n} records")
    return 0


def cmd_entity(args):
    n = 0
    for ent, row in _iter_norm(entity=args.name):
        n += 1
        if n <= args.limit:
            print(row.get("id",""), "|", row.get("provider","?"), "|",
                  row["source_path"])
    print(f"{args.name}: {n} records total")
    return 0


def cmd_search(args):
    needle = args.text.lower()
    n = 0
    for ent, row in _iter_norm(entity=args.entity):
        blob = json.dumps(row["record"], ensure_ascii=False).lower()
        if needle in blob or needle in row.get("id","").lower():
            n += 1
            if n <= args.limit:
                print(row.get("id",""), "|", row.get("provider","?"), "|", ent)
    print(f"matches: {n}")
    return 0


def cmd_inspect(args):
    for ent, row in _iter_norm():
        if row.get("id","") == args.id or row.get("id","").endswith(":" + args.id):
            print(json.dumps(row, ensure_ascii=False, indent=2)[:4000])
            return 0
    print("not found:", args.id)
    return 1


def cmd_references(_args):
    import sqlite3
    import tempfile
    db = sqlite3.connect(":memory:")
    db.execute("CREATE TABLE ids(id TEXT PRIMARY KEY)")
    ids = set()
    # pass 1: collect ids (bounded: unique ids only, dedup in python set
    # then bulk insert)
    for _, r in _iter_norm():
        ids.add(r.get("id",""))
    db.executemany("INSERT OR IGNORE INTO ids VALUES (?)",
                   ((i,) for i in ids))
    db.commit()
    missing = []
    checked = 0
    for _, r in _iter_norm():
        def walk(v, path=""):
            nonlocal checked
            if isinstance(v, str) and ":" in v and "@" in v \
                    and not v.startswith("custom_"):
                checked += 1
                try:
                    if ident.parse(v) and not db.execute(
                            "SELECT 1 FROM ids WHERE id=?",
                            (v,)).fetchone():
                        missing.append(f"{r['id']} {path} -> {v}")
                except Exception:
                    pass
            elif isinstance(v, dict):
                for k, vv in v.items():
                    walk(vv, f"{path}.{k}")
            elif isinstance(v, list):
                for j, vv in enumerate(v):
                    walk(vv, f"{path}[{j}]")
        walk(r.get("record", {}))
    for m in missing[:50]:
        print("unresolved:", m)
    print(f"{len(missing)} unresolved refs / {len(ids)} ids "
          f"/ {checked} checked")
    return 0


def cmd_collisions(_args):
    groups = {}
    for ent, row in _iter_norm():
        p = ident.parse(row.get("id",""))
        if p:
            groups.setdefault((p.kind, p.native_id), []).append(row.get("id",""))
    pairs = {k: v for k, v in groups.items() if len({i.split(":")[1] for i in v}) > 1}
    print(f"{len(pairs)} cross-region collision groups")
    for k, v in list(pairs.items())[:30]:
        print(" ", k, "->", v)
    return 0


def cmd_gaps(_args):
    have = {ent for ent, _ in _iter_norm()}
    all_ents = set(schema_mod.entity_names(SCHEMA))
    missing = sorted(all_ents - have)
    print(f"{len(missing)} entity types with no normalized records:")
    for m in missing:
        print(" ", m)
    return 0


def cmd_quarantine(_args):
    qdir = os.path.join(OUT, "_quarantine")
    n = 0
    if os.path.isdir(qdir):
        for fn in sorted(os.listdir(qdir)):
            n += 1
            if n <= 20:
                print(" ", fn)
    print(f"{n} quarantined shard files")
    return 0


CLASSES = ("canonical", "research", "quarantined",
           "runtime_structural", "authorized_runtime")


def cmd_validate(args):
    n = ok = research_ok = 0
    class_counts = {c: 0 for c in CLASSES}
    errs = {}
    limit = args.limit or 0
    for ent, row in _iter_norm(entity=args.entity):
        n += 1
        rec = row.get("record", {})
        cls = row.get("record_class", "research")
        if rec.get("id") and rec.get("provenance"):
            research_ok += 1
            class_counts["research"] += 1 if cls == "research" else 0
        e = schema_mod.validate_record(ent, rec, SCHEMA)
        if e:
            errs[ent] = errs.get(ent, 0) + 1
            class_counts["research"] += 1 if cls != "research" else 0
        else:
            ok += 1
            class_counts["runtime_structural"] += 1
        if limit and n >= limit:
            break
    print(f"validated {n} records: {research_ok} research-valid, "
          f"{ok} schema-valid, {n - ok} schema-incomplete")
    print("classes:", {k: v for k, v in class_counts.items() if v})
    for k, v in sorted(errs.items()):
        print(f"  {k}: {v} incomplete")
    if args.gate == "canonical" and n - ok > 0:
        return 1
    if args.gate == "research" and research_ok == 0:
        return 1
    return 0


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)
    n = sub.add_parser("normalize")
    n.add_argument("--provider")
    n.add_argument("--force", action="store_true")
    n.add_argument("--limit", type=int, default=0)
    sub.add_parser("resume")
    sub.add_parser("status")
    sub.add_parser("summary")
    pr = sub.add_parser("provider"); pr.add_argument("name")
    en = sub.add_parser("entity"); en.add_argument("name")
    en.add_argument("--limit", type=int, default=20)
    se = sub.add_parser("search"); se.add_argument("text")
    se.add_argument("--entity"); se.add_argument("--limit", type=int, default=20)
    ins = sub.add_parser("inspect"); ins.add_argument("id")
    sub.add_parser("references")
    sub.add_parser("collisions")
    sub.add_parser("gaps")
    sub.add_parser("quarantine")
    va = sub.add_parser("validate"); va.add_argument("--entity")
    va.add_argument("--limit", type=int, default=0)
    va.add_argument("--gate", choices=["research", "canonical"])
    args = p.parse_args(argv)
    return {"normalize": cmd_normalize, "resume": cmd_normalize,
            "status": cmd_status,
            "summary": cmd_summary, "provider": cmd_provider,
            "entity": cmd_entity, "search": cmd_search,
            "inspect": cmd_inspect, "references": cmd_references,
            "collisions": cmd_collisions, "gaps": cmd_gaps,
            "quarantine": cmd_quarantine,
            "validate": cmd_validate}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
