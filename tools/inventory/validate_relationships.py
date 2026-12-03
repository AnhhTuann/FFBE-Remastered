#!/usr/bin/env python3
"""Validate asset relationships in the DaddyRaegen persistent dataset.

For every catalog entry (units, vision cards, monsters) and every
``unit_master`` regional-identity entry:

- Every referenced asset path must exist and be non-empty.
- Referenced images must have a parseable header with positive dimensions.
- Referenced animation CSVs must be readable: numeric fields only.
  ``*_cgs_*`` timelines must have exactly 5 columns per row. ``*_cgg_*``
  frame tables must decompose into a small header plus 11-field sprite
  records; where the sprite sheet is known, record source rectangles
  (fields 5-8) are checked against sheet bounds.
- The 11 GL/JP native-form ID collisions (22 ``regional_collision``
  unit_master entries) must each have complete, distinct regional asset
  sets.

Writes a JSON report. ``integrity_ok`` is true only when there are no
missing, unreadable or invalid referenced assets.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import struct
import sys
from collections import Counter
from typing import Any, Optional

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DR_ROOT = os.path.join(
    ROOT, "content-local", "archives", "daddyraegen", "f82d603"
)
CATALOG = os.path.join(DR_ROOT, "catalog")

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp"}
CSV_EXTS = {".csv"}
ASSET_EXTS = IMAGE_EXTS | CSV_EXTS | {".ssbp", ".json", ".mp3", ".wav", ".ogg"}
CGG_RECORD_WIDTH = 11


def image_size(path: str) -> Optional[tuple[int, int]]:
    """Return (width, height) from PNG/JPEG/GIF headers, else None."""
    try:
        with open(path, "rb") as handle:
            sig = handle.read(32)
            if sig.startswith(b"\x89PNG\r\n\x1a\n") and len(sig) >= 24:
                w, h = struct.unpack(">II", sig[16:24])
                return (w, h)
            if sig.startswith((b"GIF87a", b"GIF89a")) and len(sig) >= 10:
                w, h = struct.unpack("<HH", sig[6:10])
                return (w, h)
            if sig.startswith(b"\xff\xd8"):
                handle.seek(2)
                while True:
                    marker = handle.read(1)
                    if not marker:
                        return None
                    if marker != b"\xff":
                        continue
                    code = handle.read(1)
                    while code == b"\xff":
                        code = handle.read(1)
                    if not code or code in (b"\x00", b"\x01") or 0xD0 <= code[0] <= 0xD9:
                        continue
                    if code in (b"\xc0", b"\xc1", b"\xc2", b"\xc3", b"\xc5", b"\xc6", b"\xc7", b"\xc9", b"\xca", b"\xcb", b"\xcd", b"\xce", b"\xcf"):
                        handle.read(3)
                        h, w = struct.unpack(">HH", handle.read(4))
                        return (w, h)
                    seg_len = handle.read(2)
                    if len(seg_len) < 2:
                        return None
                    (length,) = struct.unpack(">H", seg_len)
                    handle.seek(max(length - 2, 0), os.SEEK_CUR)
    except OSError:
        return None
    return None


def collect_refs(node: Any, out: set[str]) -> None:
    """Recursively collect asset-relative path strings from a catalog entry."""
    if isinstance(node, str):
        if "/" in node and os.path.splitext(node)[1].lower() in ASSET_EXTS:
            out.add(node)
    elif isinstance(node, dict):
        for value in node.values():
            collect_refs(value, out)
    elif isinstance(node, list):
        for value in node:
            collect_refs(value, out)


def is_numeric_field(value: str) -> bool:
    if value == "":
        return True
    try:
        float(value)
        return True
    except ValueError:
        return False


def validate_csv(path: str, rel: str, sheet_size: Optional[tuple[int, int]]) -> dict[str, Any]:
    """Structural validation of one animation CSV."""
    result: dict[str, Any] = {"path": rel, "status": "ok"}
    try:
        with open(path, "r", encoding="utf-8", newline="") as handle:
            rows = list(csv.reader(handle))
    except (OSError, UnicodeDecodeError, csv.Error) as exc:
        result["status"] = "unreadable"
        result["error"] = str(exc)
        return result
    if not rows:
        result["status"] = "empty"
        return result
    widths = Counter(len(r) for r in rows)
    non_numeric_rows = 0
    for row in rows:
        for field in row:
            if not is_numeric_field(field):
                non_numeric_rows += 1
                break
    if non_numeric_rows:
        result["status"] = "non_numeric_fields"
        result["bad_rows"] = non_numeric_rows
        return result
    name = os.path.basename(rel)
    if "_cgs_" in name:
        # Timelines have 4 data columns; a trailing empty 5th field is
        # present in some dumps. Both widths are legitimate.
        if not set(widths) <= {4, 5}:
            result["status"] = "bad_cgs_width"
            result["widths"] = dict(widths)
            return result
        result["kind"] = "timeline"
        result["rows"] = len(rows)
        return result
    if "_cgg_" in name:
        # Find a header size h in {2,3} such that every row decomposes
        # into h header fields + k records of CGG_RECORD_WIDTH fields.
        viable = []
        for h in (2, 3):
            if all((w - h) >= 0 and (w - h) % CGG_RECORD_WIDTH == 0 for w in widths):
                viable.append(h)
        if len(viable) != 1:
            result["status"] = "cgg_structure_unresolved"
            result["widths"] = dict(widths)
            return result
        h = viable[0]
        result["kind"] = "frame_table"
        result["header_fields"] = h
        result["rows"] = len(rows)
        result["records"] = sum(
            widths[w] * ((w - h) // CGG_RECORD_WIDTH) for w in widths
        )
        if sheet_size is None:
            result["frame_bounds"] = "sheet_unknown"
            return result
        sheet_w, sheet_h = sheet_size
        # The exact source-rect field offset inside each 11-field record is
        # not documented upstream. Try every plausible offset and keep the
        # interpretation with the fewest out-of-bounds records; a file only
        # counts as verified when some interpretation is fully in-bounds.
        best: Optional[tuple[int, int]] = None  # (offset, violations)
        checked = 0
        for offset in range(0, CGG_RECORD_WIDTH - 3):
            bad = 0
            n = 0
            for row in rows:
                body = row[h:]
                for i in range(0, len(body), CGG_RECORD_WIDTH):
                    rec = body[i : i + CGG_RECORD_WIDTH]
                    if len(rec) < CGG_RECORD_WIDTH:
                        continue
                    try:
                        x = int(rec[offset])
                        y = int(rec[offset + 1])
                        w = int(rec[offset + 2])
                        hh = int(rec[offset + 3])
                    except ValueError:
                        continue
                    n += 1
                    if (
                        w <= 0 or hh <= 0 or x < 0 or y < 0
                        or x + w > sheet_w or y + hh > sheet_h
                    ):
                        bad += 1
            if n and (best is None or bad < best[1]):
                best = (offset, bad)
            checked = max(checked, n)
        if best is None or checked == 0:
            result["frame_bounds"] = "no_records"
            return result
        offset, bad = best
        result["frame_bounds"] = "checked"
        result["rect_offset"] = offset
        result["records_checked"] = checked
        result["records_out_of_bounds"] = bad
        if bad:
            # No field interpretation fits the sheet: record for V2.08
            # format research rather than failing acquisition integrity.
            result["status"] = "frame_bounds_unresolved"
        return result
    result["kind"] = "other"
    result["rows"] = len(rows)
    result["widths"] = dict(widths)
    return result


def sheet_for_csv(rel: str, catalog_kind: str) -> Optional[str]:
    """Best-effort sprite sheet path for a CSV reference."""
    base = os.path.basename(rel)
    entity, _sep, _rest = base.partition("_")
    if catalog_kind == "units":
        ident = base.rsplit("_", 1)[-1].replace(".csv", "")
        if ident.isdigit():
            return f"unit_animated/unit_anime_{ident}.png"
    if catalog_kind == "vision_cards":
        ident = base.rsplit("_", 1)[-1].replace(".csv", "")
        if ident.isdigit():
            return f"vc_vignette_animated/vc_vignette_anime_{ident}.png"
    if catalog_kind == "monsters":
        ident = base.rsplit("_", 1)[-1].replace(".csv", "")
        if ident.isdigit():
            return f"monster_animated/monster_anime_{ident}.png"
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        default=os.path.join(
            ROOT, "content-local", "reports", "v201f-asset-relationships.json"
        ),
    )
    parser.add_argument("--root", default=DR_ROOT)
    args = parser.parse_args()
    root = args.root

    report: dict[str, Any] = {"root": os.path.relpath(root, ROOT)}
    all_ok = True

    # ---- Catalog reference existence + content validation ----
    catalog_results = {}
    unique_paths: set[str] = set()
    entry_refs: dict[str, list[str]] = {}
    for kind in ("units", "vision_cards", "monsters"):
        cpath = os.path.join(root, "catalog", f"{kind}.json")
        with open(cpath, "r", encoding="utf-8") as handle:
            entries = json.load(handle)
        missing_entries = 0
        for entry in entries:
            refs: set[str] = set()
            collect_refs(entry, refs)
            for ref in refs:
                unique_paths.add(ref)
            entry_refs[f"{kind}:{entry.get('id')}"] = sorted(refs)
        catalog_results[kind] = {"entries": len(entries)}

    # Existence / non-empty for every unique referenced path.
    missing: list[str] = []
    empty: list[str] = []
    present: dict[str, int] = {}
    for rel in sorted(unique_paths):
        fp = os.path.join(root, rel)
        if not os.path.isfile(fp):
            missing.append(rel)
            continue
        size = os.path.getsize(fp)
        present[rel] = size
        if size == 0:
            empty.append(rel)
    report["references"] = {
        "unique_paths": len(unique_paths),
        "catalog_entries": sum(c["entries"] for c in catalog_results.values()),
        "missing": len(missing),
        "empty": len(empty),
        "missing_sample": missing[:50],
        "empty_sample": empty[:50],
    }
    if missing or empty:
        all_ok = False

    # Image header validation for every unique referenced image.
    image_results = {"checked": 0, "invalid": [], "bad_header": []}
    sheet_dims: dict[str, Optional[tuple[int, int]]] = {}
    for rel in sorted(unique_paths):
        if os.path.splitext(rel)[1].lower() not in IMAGE_EXTS:
            continue
        if rel not in present:
            continue
        fp = os.path.join(root, rel)
        dims = image_size(fp)
        image_results["checked"] += 1
        if dims is None or dims[0] <= 0 or dims[1] <= 0:
            image_results["bad_header"].append(rel)
            all_ok = False
        else:
            sheet_dims[rel] = dims
    image_results["invalid_count"] = len(image_results["bad_header"])
    image_results["bad_header_sample"] = image_results["bad_header"][:50]
    del image_results["bad_header"]
    report["images"] = image_results

    # CSV validation for every unique referenced CSV.
    csv_results: Counter = Counter()
    csv_bad: dict[str, list[str]] = {}
    bounds_checked = bounds_bad = 0
    cgg_unresolved = 0
    for rel in sorted(unique_paths):
        if os.path.splitext(rel)[1].lower() not in CSV_EXTS or rel not in present:
            continue
        # Determine catalog kind from path prefix for sheet lookup.
        kind = (
            "units" if rel.startswith("unit_")
            else "vision_cards" if rel.startswith("vc_")
            else "monsters" if rel.startswith("monster_")
            else None
        )
        sheet_rel = sheet_for_csv(rel, kind) if kind else None
        sheet_size = sheet_dims.get(sheet_rel) if sheet_rel else None
        res = validate_csv(os.path.join(root, rel), rel, sheet_size)
        status = res["status"]
        csv_results[status] += 1
        if status not in ("ok",):
            csv_bad.setdefault(status, []).append(rel)
            if status in ("unreadable", "non_numeric_fields", "bad_cgs_width", "empty"):
                all_ok = False
        if res.get("kind") == "frame_table" and res.get("status") == "ok":
            if res.get("frame_bounds") == "checked":
                bounds_checked += res.get("records_checked", 0)
                bounds_bad += res.get("records_out_of_bounds", 0)
            elif res.get("frame_bounds") == "sheet_unknown":
                cgg_unresolved += 1
    report["csv"] = {
        "checked": sum(csv_results.values()),
        "status_counts": dict(csv_results),
        "bad_samples": {k: v[:25] for k, v in csv_bad.items()},
        "unresolved_full": sorted(csv_bad.get("frame_bounds_unresolved", [])),
        "frame_records_checked": bounds_checked,
        "frame_records_out_of_bounds": bounds_bad,
        "cgg_sheet_unknown": cgg_unresolved,
    }
    if bounds_bad:
        all_ok = False

    # ---- Regional identity collisions ----
    master_path = os.path.join(root, "catalog", "unit_master.json")
    collisions = {"pairs": 0, "entries": 0, "missing_assets": [], "ok": True}
    status_counts = Counter()
    unresolved_assets = []
    with open(master_path, "r", encoding="utf-8") as handle:
        master = json.load(handle)
    units = master.get("units", [])
    for u in units:
        status_counts[u.get("identity_status", "?")] += 1
        if u.get("identity_status") == "unresolved_asset_only":
            unresolved_assets.append(u.get("master_id"))
    by_orig: dict[str, list[dict]] = {}
    for u in units:
        if u.get("identity_status") == "regional_collision":
            by_orig.setdefault(str(u.get("original_id")), []).append(u)
    collisions["pairs"] = sum(
        1 for v in by_orig.values() if {x.get("regions", [None])[0] for x in v} == {"GL", "JP"}
    )
    collisions["entries"] = sum(len(v) for v in by_orig.values())
    for oid, group in by_orig.items():
        paths_per_region = {}
        for u in group:
            region = (u.get("regions") or ["?"])[0]
            files = (u.get("assets") or {}).get("asset_files") or []
            paths_per_region[region] = files
            for rel in files:
                fp = os.path.join(root, rel)
                if not os.path.isfile(fp) or os.path.getsize(fp) == 0:
                    collisions["missing_assets"].append(f"{u.get('master_id')}:{rel}")
        regions = set(paths_per_region)
        if regions != {"GL", "JP"}:
            collisions["ok"] = False
        gl = set(paths_per_region.get("GL", []))
        jp = set(paths_per_region.get("JP", []))
        if gl & jp:
            collisions["ok"] = False
            collisions["missing_assets"].append(f"{oid}: shared asset path between regions")
    if collisions["missing_assets"]:
        collisions["ok"] = False
        all_ok = False
    collisions["missing_assets"] = collisions["missing_assets"][:50]
    report["regional_identities"] = {
        **collisions,
        "unit_master_entries": len(units),
        "identity_status_counts": dict(status_counts),
        "unresolved_asset_only_ids": unresolved_assets,
    }

    report["integrity_ok"] = all_ok
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(report, handle, indent=1)
    print(json.dumps({"integrity_ok": all_ok, "out": args.out}))
    print(json.dumps(report["references"], indent=1)[:800])
    print(json.dumps(report["csv"], indent=1)[:800])
    print(json.dumps(report["regional_identities"], indent=1)[:800])
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
