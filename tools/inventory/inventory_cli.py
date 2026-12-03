#!/usr/bin/env python3
"""Searchable research CLI for the V2.02 inventory index.

Commands:

    build      (re)build content-local/inventory/inventory.db
    status     show index metadata and counts
    summary    aggregate counts by provider/category/type/region
    search     substring search across paths, entries and tables
    provider   detail for one provider
    category   files in one logical category
    table      NDJSON table instances and fields
    dataset    structured dataset entry detail
    gaps       unresolved/blocked/missing inventory items
    verify     re-hash a bounded sample of indexed files vs stored SHA-256

All queries are bounded (``--limit``/``--offset``); no command dumps whole
datasets.
"""

from __future__ import annotations

import argparse
import json
import os
import sqlite3
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import inventory_index  # noqa: E402

DEFAULT_DB = inventory_index.DEFAULT_DB


def connect(db: str) -> sqlite3.Connection:
    if not os.path.isfile(db):
        raise SystemExit(f"inventory DB not found: {db} (run 'build' first)")
    conn = sqlite3.connect(db)
    conn.row_factory = sqlite3.Row
    return conn


def _rows(conn: sqlite3.Connection, sql: str, args: tuple = ()) -> list[sqlite3.Row]:
    return conn.execute(sql, args).fetchall()


def _print_rows(rows: list[sqlite3.Row], limit: int) -> None:
    for row in rows[:limit]:
        print(" | ".join("" if v is None else str(v) for v in row))
    if len(rows) > limit:
        print(f"... ({len(rows) - limit} more; use --limit/--offset)")


def cmd_build(args: argparse.Namespace) -> int:
    argv = ["--db", args.db]
    if args.incremental:
        argv.append("--incremental")
    if args.skip_elvlin_hashes:
        argv.append("--skip-elvlin-hashes")
    sys.argv = ["inventory_index.py", *argv]
    return inventory_index.main()


def cmd_status(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    meta = {r["key"]: r["value"] for r in _rows(conn, "SELECT key,value FROM meta")}
    print(f"DB: {args.db} ({os.path.getsize(args.db) / 1e6:.1f} MB)")
    print(f"counts: {meta.get('counts')}")
    for t in ("files", "datasets", "table_stats", "tables", "evidence"):
        n = conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
        print(f"  {t}: {n}")
    conn.close()
    return 0


def cmd_summary(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    print("== by provider ==")
    _print_rows(_rows(conn, """
        SELECT provider, revision, COUNT(*) files, SUM(size_bytes) bytes
        FROM files GROUP BY provider, revision ORDER BY provider"""), 50)
    print("\n== by integrity ==")
    _print_rows(_rows(conn, """
        SELECT integrity, COUNT(*) FROM files GROUP BY integrity"""), 20)
    print("\n== by category (top 30) ==")
    _print_rows(_rows(conn, """
        SELECT category, COUNT(*) files, SUM(size_bytes) bytes
        FROM files GROUP BY category ORDER BY files DESC LIMIT 30"""), 30)
    print("\n== datasets ==")
    _print_rows(_rows(conn, """
        SELECT provider, COUNT(*) entries, SUM(record_count) records
        FROM datasets GROUP BY provider"""), 20)
    print("\n== elvlin tables ==")
    _print_rows(_rows(conn, """
        SELECT COUNT(*) instances, COUNT(DISTINCT table_name) unique_tables,
               SUM(record_count) records FROM table_stats"""), 5)
    conn.close()
    return 0


def cmd_search(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    term = f"%{args.term}%"
    offset = args.offset or 0
    limit = args.limit or 50
    print("== files ==")
    rows = _rows(conn, """
        SELECT provider, revision, rel_path, content_type, category,
               size_bytes, integrity FROM files
        WHERE rel_path LIKE ? OR provider LIKE ? OR category LIKE ?
        ORDER BY provider, rel_path LIMIT ? OFFSET ?""",
        (term, term, term, limit, offset))
    _print_rows(rows, limit)
    print("\n== datasets ==")
    rows = _rows(conn, """
        SELECT provider, entry_id, region, record_count, integrity
        FROM datasets
        WHERE entry_id LIKE ? OR provider LIKE ?
        ORDER BY provider, entry_id LIMIT ? OFFSET ?""",
        (term, term, limit, offset))
    _print_rows(rows, limit)
    print("\n== tables ==")
    rows = _rows(conn, """
        SELECT table_name, instances, total_records FROM tables
        WHERE table_name LIKE ? ORDER BY table_name LIMIT ? OFFSET ?""",
        (term, limit, offset))
    _print_rows(rows, limit)
    conn.close()
    return 0


def cmd_provider(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    prov = args.name
    print(f"== files: {prov} ==")
    _print_rows(_rows(conn, """
        SELECT revision, region, COUNT(*) files, SUM(size_bytes) bytes,
               SUM(CASE WHEN integrity='verified' THEN 1 ELSE 0 END) verified
        FROM files WHERE provider=? GROUP BY revision, region""", (prov,)), 50)
    print("\n== categories ==")
    _print_rows(_rows(conn, """
        SELECT category, COUNT(*) files, SUM(size_bytes) bytes
        FROM files WHERE provider=? GROUP BY category
        ORDER BY bytes DESC LIMIT ?""", (prov, args.limit or 30)), args.limit or 30)
    print("\n== datasets ==")
    _print_rows(_rows(conn, """
        SELECT entry_id, region, record_count, integrity, limitations
        FROM datasets WHERE provider=? ORDER BY entry_id LIMIT ?""",
        (prov, args.limit or 50)), args.limit or 50)
    conn.close()
    return 0


def cmd_category(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    cat = args.name
    _print_rows(_rows(conn, """
        SELECT provider, revision, COUNT(*) files, SUM(size_bytes) bytes
        FROM files WHERE category=? GROUP BY provider, revision""", (cat,)), 50)
    print("\n== sample ==")
    _print_rows(_rows(conn, """
        SELECT provider, rel_path, size_bytes, sha256 FROM files
        WHERE category=? ORDER BY provider, rel_path LIMIT ?""",
        (cat, args.limit or 25)), args.limit or 25)
    conn.close()
    return 0


def cmd_table(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    name = args.name
    row = conn.execute(
        "SELECT * FROM tables WHERE table_name=?", (name,)
    ).fetchone()
    if not row:
        print(f"table not found: {name}")
        conn.close()
        return 1
    print(f"table: {row['table_name']}")
    print(f"  instances: {row['instances']}  packs: {row['packs_json']}")
    print(f"  total_records: {row['total_records']}")
    print(f"  union_fields: {row['union_fields_json'][:2000]}")
    print(f"  notes: {row['notes']}")
    print("\n== instances ==")
    _print_rows(_rows(conn, """
        SELECT pack, rel_path, record_count, field_count, malformed,
               size_bytes FROM table_stats WHERE table_name=?
        ORDER BY pack, rel_path LIMIT ?""",
        (name, args.limit or 50)), args.limit or 50)
    conn.close()
    return 0


def cmd_dataset(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    row = conn.execute(
        "SELECT * FROM datasets WHERE provider=? AND entry_id=?",
        (args.provider, args.entry),
    ).fetchone()
    if not row:
        print("dataset not found")
        conn.close()
        return 1
    for key in row.keys():
        value = row[key]
        if key == "fields_json" and value:
            fields = json.loads(value)
            print(f"{key}: {len(fields)} fields")
            for fname, fstat in list(fields.items())[: args.limit or 60]:
                print(f"    {fname}: {fstat.get('type')} "
                      f"nulls={fstat.get('null_count')}")
        elif isinstance(value, str) and len(value) > 500:
            print(f"{key}: {value[:500]}...")
        else:
            print(f"{key}: {value}")
    conn.close()
    return 0


def cmd_gaps(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    print("== files with integrity != verified ==")
    _print_rows(_rows(conn, """
        SELECT provider, rel_path, integrity, limitations FROM files
        WHERE integrity != 'verified' ORDER BY provider, rel_path
        LIMIT ?""", (args.limit or 100,)), args.limit or 100)
    print("\n== files with known limitations ==")
    _print_rows(_rows(conn, """
        SELECT provider, rel_path, limitations FROM files
        WHERE limitations IS NOT NULL ORDER BY provider, rel_path
        LIMIT ?""", (args.limit or 100,)), args.limit or 100)
    print("\n== datasets not fully verified ==")
    _print_rows(_rows(conn, """
        SELECT provider, entry_id, integrity, limitations FROM datasets
        WHERE integrity != 'verified' LIMIT ?""", (args.limit or 100,)),
        args.limit or 100)
    print("\n== evidence by status ==")
    _print_rows(_rows(conn, """
        SELECT req_group, req_id, status, confidence, title FROM evidence
        ORDER BY req_group, req_id"""), 50)
    conn.close()
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    conn = connect(args.db)
    n = args.sample or 200
    rows = conn.execute(
        "SELECT provider, source_root, rel_path, sha256, size_bytes "
        "FROM files WHERE sha256 IS NOT NULL "
        "ORDER BY provider, rel_path LIMIT ?", (n,)
    ).fetchall()
    ok = bad = missing = 0
    bad_list = []
    for row in rows:
        src_root = os.path.join(inventory_index.CONTENT_LOCAL,
                                row["source_root"])
        fp = os.path.join(src_root, row["rel_path"])
        if not os.path.isfile(fp):
            missing += 1
            bad_list.append((row["rel_path"], "missing"))
            continue
        if os.path.getsize(fp) != row["size_bytes"]:
            bad += 1
            bad_list.append((row["rel_path"], "size"))
            continue
        actual = inventory_index.sha256_file(fp)
        if actual == row["sha256"]:
            ok += 1
        else:
            bad += 1
            bad_list.append((row["rel_path"], "sha256"))
    print(f"verify sample: {len(rows)} files — ok={ok} bad={bad} missing={missing}")
    for path, why in bad_list[:20]:
        print(f"  {why}: {path}")
    conn.close()
    return 0 if bad == 0 and missing == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                   formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--db", default=DEFAULT_DB)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("build")
    p.add_argument("--incremental", action="store_true")
    p.add_argument("--skip-elvlin-hashes", action="store_true")
    p.set_defaults(func=cmd_build)

    sub.add_parser("status").set_defaults(func=cmd_status)
    sub.add_parser("summary").set_defaults(func=cmd_summary)

    p = sub.add_parser("search")
    p.add_argument("term")
    p.add_argument("--limit", type=int, default=50)
    p.add_argument("--offset", type=int, default=0)
    p.set_defaults(func=cmd_search)

    p = sub.add_parser("provider")
    p.add_argument("name")
    p.add_argument("--limit", type=int, default=50)
    p.set_defaults(func=cmd_provider)

    p = sub.add_parser("category")
    p.add_argument("name")
    p.add_argument("--limit", type=int, default=25)
    p.set_defaults(func=cmd_category)

    p = sub.add_parser("table")
    p.add_argument("name")
    p.add_argument("--limit", type=int, default=50)
    p.set_defaults(func=cmd_table)

    p = sub.add_parser("dataset")
    p.add_argument("provider")
    p.add_argument("entry")
    p.add_argument("--limit", type=int, default=60)
    p.set_defaults(func=cmd_dataset)

    p = sub.add_parser("gaps")
    p.add_argument("--limit", type=int, default=100)
    p.set_defaults(func=cmd_gaps)

    p = sub.add_parser("verify")
    p.add_argument("--sample", type=int, default=200)
    p.set_defaults(func=cmd_verify)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
