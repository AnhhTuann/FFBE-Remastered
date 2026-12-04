"""data_architecture CLI.

Commands:
  schema            list entity types / show one entity's fields
  validate FILE     validate JSON records [{entity, record}...]
  identity TEXT     parse/validate an identity string
  mappings          validate all mapping contracts
  check-references  check id refs inside a records file
  pack FILE.json    validate a content pack manifest
"""

from __future__ import annotations

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import identity as ident_mod  # noqa: E402
import schemas as schema_mod  # noqa: E402
import mappings as map_mod  # noqa: E402
import packs as pack_mod  # noqa: E402


def _load_records(path):
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    if isinstance(data, dict) and "records" in data:
        return data["records"]
    if isinstance(data, list):
        return data
    return [data]


def cmd_schema(args):
    schema = schema_mod.load_schema()
    ents = schema_mod.entity_names(schema)
    if args.entity:
        spec = schema["entities"].get(args.entity)
        if spec is None:
            print(f"unknown entity {args.entity!r}; "
                  f"{len(ents)} entities available")
            return 1
        print(json.dumps({args.entity: spec}, indent=2))
        return 0
    for name in ents:
        fields = schema["entities"][name].get("fields", {})
        req = [k for k, v in fields.items() if v.get("req")]
        print(f"{name}: {len(fields)} fields ({len(req)} required)")
    print(f"total: {len(ents)} entities")
    return 0


def cmd_validate(args):
    schema = schema_mod.load_schema()
    records = _load_records(args.file)
    total_err = 0
    unknown_report = {}
    for i, item in enumerate(records):
        if not isinstance(item, dict) or "entity" not in item \
                or "record" not in item:
            print(f"records[{i}]: expected {{entity, record}}")
            total_err += 1
            continue
        entity, record = item["entity"], item["record"]
        errs = schema_mod.validate_record(entity, record, schema) + schema_mod.validate_domain(entity, record)
        for e in errs:
            print(f"records[{i}] {entity}: {e}")
        total_err += len(errs)
        for f in schema_mod.unknown_fields(entity, record, schema):
            unknown_report.setdefault(entity, set()).add(f)
    for entity, fields in sorted(unknown_report.items()):
        print(f"note: {entity} unknown fields preserved: "
              f"{sorted(fields)}")
    print(f"validated {len(records)} records, {total_err} errors")
    return 1 if total_err else 0


def cmd_identity(args):
    ident = ident_mod.parse(args.value)
    if ident is None:
        print(f"INVALID: {args.value}")
        return 1
    print(json.dumps({"valid": True, "kind": ident.kind,
                      "region": ident.region, "native_id": ident.native_id,
                      "form": ident.form, "text": ident.as_text()},
                     indent=2))
    return 0


def cmd_mappings(_args):
    errs = 0
    for path, contract in map_mod.all_contracts():
        cerrs = map_mod.validate_contract(contract)
        for e in cerrs:
            print(f"{os.path.basename(path)}: {e}")
        errs += len(cerrs)
        n = sum(len(d.get("fields", []))
                for d in contract.get("datasets", {}).values())
        print(f"{os.path.basename(path)}: "
              f"{contract.get('provider')}@{contract.get('revision')} "
              f"{len(contract.get('datasets', {}))} datasets, "
              f"{n} field mappings")
    print(f"mapping contracts checked, {errs} errors")
    return 1 if errs else 0


def cmd_check_references(args):
    schema = schema_mod.load_schema()
    records = _load_records(args.file)
    ids = set()
    for item in records:
        rec = item.get("record", item) if isinstance(item, dict) else item
        if isinstance(rec, dict):
            for key in ("id", "content_id"):
                if isinstance(rec.get(key), str):
                    ids.add(rec[key])
    missing = []
    REF_KEYS = ("_ref", "_refs", "refs", "unit", "ability", "item",
                "banner", "event", "target", "reward", "currency",
                "shop", "pool", "family", "series", "policy",
                "schedule", "stage", "mission", "boss", "drop_table",
                "encounter", "wave", "enemy", "form", "skill",
                "leader_skill", "trust_reward", "rate_table",
                "pity_policy", "selector", "exchange", "scoring",
                "asset_ref", "sheet_ref", "frames", "subject_ref",
                "area_ref", "world_ref", "season_ref", "event_ref",
                "raid_ref", "series_ref", "mode_ref", "from_area",
                "to_area", "form_ref", "limitburst_ref", "unit_ref",
                "ability_ref", "parent", "member")

    def is_ref_key(k):
        return isinstance(k, str) and (
            k.endswith("_ref") or k.endswith("_refs") or k == "refs"
            or k in REF_KEYS)

    def check_val(v, path):
        if isinstance(v, str) and ":" in v and "@" in v \
                and v not in ids and not v.startswith("custom_"):
            try:
                import identity as _i
                if _i.parse(v) is None:
                    return
            except ImportError:
                return
            missing.append(f"{path} -> {v}")
        elif isinstance(v, dict):
            for k, vv in v.items():
                if is_ref_key(k):
                    vals = vv if isinstance(vv, list) else [vv]
                    for x in vals:
                        if isinstance(x, str):
                            check_val(x, f"{path}.{k}")
                else:
                    check_val(vv, f"{path}.{k}")
        elif isinstance(v, list):
            for j, vv in enumerate(v):
                check_val(vv, f"{path}[{j}]")

    for item in records:
        rec = item.get("record", item) if isinstance(item, dict) else item
        check_val(rec, "")
    for m in missing[:args.limit]:
        print("unresolved:", m)
    print(f"{len(missing)} unresolved references "
          f"(ids known: {len(ids)})")
    return 1 if missing else 0


def cmd_pack(args):
    with open(args.file, "r", encoding="utf-8") as fh:
        pack = json.load(fh)
    errs = pack_mod.validate_pack(pack)
    for e in errs:
        print("ERROR:", e)
    if errs:
        return 1
    print(f"OK: pack {pack.get('pack_id')} valid "
          f"({len(pack.get('contents', []))} contents)")
    return 0


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("schema"); s.add_argument("entity", nargs="?")
    v = sub.add_parser("validate"); v.add_argument("file")
    i = sub.add_parser("identity"); i.add_argument("value")
    sub.add_parser("mappings")
    c = sub.add_parser("check-references"); c.add_argument("file")
    c.add_argument("--limit", type=int, default=50)
    pk = sub.add_parser("pack"); pk.add_argument("file")
    args = p.parse_args(argv)
    return {"schema": cmd_schema, "validate": cmd_validate,
            "identity": cmd_identity, "mappings": cmd_mappings,
            "check-references": cmd_check_references,
            "pack": cmd_pack}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
