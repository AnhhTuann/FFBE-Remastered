"""V2.07.5 DaddyRaegen asset index builder.

Reads the verified DaddyRaegen catalogs (data.json, catalog/*.json) and
produces:

1. Canonical asset entities (assetreference/spritesheet/animationsequence/
   icon/illustration) written as normalization shards.
2. ``asset_index.jsonl.gz`` — compact viewer-ready index consumed by V2.08.

All asset paths are validated for existence under the archive root.
GIF previews and protected containers are referenced, never decoded.
"""

from __future__ import annotations

import csv
import gzip
import json
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CL = os.path.join(ROOT, "content-local")
ARCH = os.path.join(CL, "archives", "daddyraegen", "f82d603")
OUT = os.path.join(CL, "normalized")
INDEX_PATH = os.path.join(OUT, "asset_index.jsonl.gz")
REVISION = "f82d603"
PROVIDER = "daddyraegen"

ANIM_CATEGORIES = ("unit_animated", "monster_animated")
ICON_DIRS = ("unit_icons", "equip_icons", "item_icons", "icons")
ILL_DIRS = ("unit_illustrations", "gallery")


def _prov(source):
    return {"provider": PROVIDER, "revision": REVISION,
            "source": source, "mapper": "asset-index-1",
            "class": "offline_modification", "original": False}


def _cid(entity, region, nid, form="base"):
    return f"{entity}:{region}:{nid}@{form}"


def _exists(rel):
    """Safe existence check: containment under ARCH + symlink resolution."""
    if not rel or os.path.isabs(rel):
        return False
    norm = os.path.normpath(rel)
    if norm == ".." or norm.startswith(".." + os.sep):
        return False
    root_real = os.path.realpath(ARCH)
    cand = os.path.realpath(os.path.join(root_real, norm))
    if cand != root_real and not cand.startswith(root_real + os.sep):
        return False
    return os.path.isfile(cand)


def load_catalogs():
    cats = {}
    cdir = os.path.join(ARCH, "catalog")
    for fn in sorted(os.listdir(cdir)):
        if fn.endswith(".json"):
            try:
                cats[fn[:-5]] = json.load(
                    open(os.path.join(cdir, fn), encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                cats[fn[:-5]] = None
    return cats


def _unit_rows(unit_master):
    """Yield normalized per-form asset rows from unit_master.json."""
    units = (unit_master or {}).get("units") or []
    for u in units:
        mid = str(u.get("master_id") or u.get("original_id") or "")
        if not mid:
            continue
        regions = u.get("regions") or []
        identity_status = u.get("identity_status", "unknown")
        assets = u.get("assets") or {}
        anim_sets = assets.get("animation_sets") or []
        yield {
            "subject_kind": "unitform",
            "master_id": mid,
            "original_id": str(u.get("original_id") or mid),
            "name": u.get("name"),
            "identity_status": identity_status,
            "regions": regions,
            "sprite_sheets": assets.get("sprite_sheets") or [],
            "animation_csvs": assets.get("animation_csvs") or [],
            "frame_data_files": assets.get("frame_data_files") or [],
            "asset_files": assets.get("asset_files") or [],
            "animation_sets": [
                {"variant": s.get("variant"),
                 "status": s.get("status"),
                 "sprite_sheets": s.get("sprite_sheets") or [],
                 "animation_csvs": s.get("animation_csvs") or [],
                 "frame_data": s.get("frame_data")}
                for s in anim_sets if isinstance(s, dict)],
        }


def _vision_rows(vision_cards):
    for v in vision_cards or []:
        vid = str(v.get("id") or "")
        if not vid:
            continue
        yield {
            "subject_kind": "visioncard",
            "master_id": vid,
            "original_id": vid,
            "name": v.get("name"),
            # no per-region identity evidence in catalog -> UNKNOWN
            "identity_status": "no_region_evidence",
            "regions": [],
            "sprite_sheets": [v["sprite_sheet"]] if v.get(
                "sprite_sheet") else [],
            "animation_csvs": [v["idle_animation"]] if v.get(
                "idle_animation") else [],
            "frame_data_files": [v["frame_data"]] if v.get(
                "frame_data") else [],
            "asset_files": [p for p in (
                v.get("sprite_sheet"), v.get("idle_animation"),
                v.get("frame_data")) if p],
            "animation_sets": [],
        }


def _monster_rows(monsters):
    for m in monsters or []:
        mid = str(m.get("id") or "")
        if not mid:
            continue
        yield {
            "subject_kind": "enemy",
            "master_id": mid,
            "original_id": mid,
            "name": m.get("name"),
            # monster regional identity is not evidenced -> UNKNOWN
            "identity_status": "no_region_evidence",
            "regions": [],
            "sprite_sheets": [m["sprite_sheet"]] if m.get(
                "sprite_sheet") else [],
            "animation_csvs": [m["idle_animation"]] if m.get(
                "idle_animation") else [],
            "frame_data_files": [m["frame_data"]] if m.get(
                "frame_data") else [],
            "asset_files": [p for p in (
                m.get("sprite_sheet"), m.get("idle_animation"),
                m.get("frame_data")) if p],
            "animation_sets": [],
        }


def _equip_item_rows(catalog_name):
    """Generic rows for equipment/item/materia icon catalogs."""
    return []


def _cgs_timing(rel):
    """Cheap timing summary for *_cgs_*.csv files (60fps frame units)."""
    if "_cgs_" not in os.path.basename(rel).lower():
        return None
    path = os.path.join(ARCH, rel)
    try:
        if os.path.getsize(path) > 2_000_000:
            return {"status": "too_large"}
        frames = 0
        total = 0
        with open(path, newline="", encoding="utf-8") as fh:
            for row in csv.reader(fh):
                if len(row) >= 4:
                    try:
                        total += int(row[3].strip())
                        frames += 1
                    except ValueError:
                        pass
        if frames == 0:
            return {"status": "unparsed"}
        return {"status": "parsed", "frame_count": frames,
                "total_duration": total / 60.0}
    except OSError:
        return {"status": "unreadable"}


def asset_records_for(row):
    """Emit canonical assetreference/spritesheet/icon/illustration recs."""
    mid = row["master_id"]
    kind = row["subject_kind"]
    base = f"{kind}:{mid}"
    out = []
    regions = row.get("regions") or ["UNKNOWN"]
    for rel in row.get("asset_files") or []:
        top = rel.split("/", 1)[0]
        a_kind = ("spritesheet" if top in ANIM_CATEGORIES or
                  rel.lower().endswith(".png") and "csv" not in rel
                  else "animation_csv")
        low = rel.lower()
        if "icon" in low:
            a_kind = "icon"
        elif "illustration" in low or "ills" in low or "gallery" in low:
            a_kind = "illustration"
        elif low.endswith(".csv"):
            a_kind = "animationsequence"
        ent = {"spritesheet": "spritesheet", "icon": "icon",
               "illustration": "illustration",
               "animationsequence": "animationsequence"}.get(
            a_kind, "assetreference")
        for region in regions:
            if region not in ("GL", "JP"):
                region = "UNKNOWN"
            nid = f"{kind}_{mid}__{os.path.basename(rel)}"
            nid = re.sub(r"[^A-Za-z0-9_\-\.]", "_", nid)
            rec = {
                "id": _cid(ent, region, nid),
                "kind": a_kind,
                "region": region,
                "member_path": rel,
                "container": "daddyraegen_archive",
                "status": "exists" if _exists(rel) else "missing",
                "provenance": _prov("catalog/" +
                                    ("unit_master.json")),
            }
            if ent == "spritesheet":
                rec["asset_ref"] = _cid("assetreference", region, nid)
            elif ent == "icon":
                rec["asset_ref"] = _cid("assetreference", region, nid)
                rec["subject_ref"] = _cid(kind, region, mid)
            elif ent == "illustration":
                rec["asset_ref"] = _cid("assetreference", region, nid)
                rec["subject_ref"] = _cid(kind, region, mid)
            elif ent == "animationsequence":
                rec["frames"] = []  # spriteframe entities not yet emitted
                rec["source_format"] = "cgg_csv"
                timing = _cgs_timing(rel)
                if timing:
                    rec["timing"] = timing
            out.append((ent, rec, "canonical" if _exists(rel)
                        else "research"))
    return out


def build(limit=None):
    cats = load_catalogs()
    rows = []
    rows.extend(_unit_rows(cats.get("unit_master")))
    rows.extend(_vision_rows(cats.get("vision_cards")))
    rows.extend(_monster_rows(cats.get("monsters")))
    if limit:
        rows = rows[:limit]

    # index + entity shards
    index_tmp = INDEX_PATH + ".tmp"
    os.makedirs(os.path.dirname(INDEX_PATH), exist_ok=True)
    shards = {}
    stats = {"rows": 0, "asset_records": 0, "missing_files": 0,
             "matched_regions": {"GL": 0, "JP": 0, "both": 0,
                                 "unresolved": 0}}
    with gzip.open(index_tmp, "wt", encoding="utf-8") as idx:
        for row in rows:
            stats["rows"] += 1
            regions = [r for r in row["regions"] if r in ("GL", "JP")]
            if len(regions) == 2:
                stats["matched_regions"]["both"] += 1
            elif regions:
                stats["matched_regions"][regions[0]] += 1
            else:
                stats["matched_regions"]["unresolved"] += 1
            entry = {
                "subject_kind": row["subject_kind"],
                "master_id": row["master_id"],
                "original_id": row["original_id"],
                "name": row["name"],
                "identity_status": row["identity_status"],
                "regions": regions,
                "sprite_sheets": row["sprite_sheets"],
                "animation_csvs": row["animation_csvs"],
                "frame_data_files": row["frame_data_files"],
                "animation_sets": row["animation_sets"],
            }
            idx.write(json.dumps(entry, ensure_ascii=False) + "\n")
            for ent, rec, cls in asset_records_for(row):
                stats["asset_records"] += 1
                if rec.get("status") == "missing":
                    stats["missing_files"] += 1
                if ent not in shards:
                    edir = os.path.join(OUT, ent)
                    os.makedirs(edir, exist_ok=True)
                    shards[ent] = gzip.open(
                        os.path.join(
                            edir,
                            f"{PROVIDER}__catalog__ALL.jsonl.gz"
                            + ".tmp"), "wt", encoding="utf-8")
                shard = shards[ent]
                shard.write(json.dumps(
                    {"entity": ent, "id": rec["id"],
                     "region": rec.get("region", "UNKNOWN"),
                     "provider": PROVIDER, "revision": REVISION,
                     "record": rec,
                     "record_class": cls}, ensure_ascii=False) + "\n")
    for h in shards.values():
        h.close()
    # atomic publish shards + index
    for ent, path in list(shards.items()):
        pass
    os.replace(index_tmp, INDEX_PATH)
    # rename shard tmps (they were opened with .tmp suffix inside entity dir)
    for ent in shards:
        d = os.path.join(OUT, ent)
        for fn in os.listdir(d):
            if fn.endswith(".tmp"):
                os.replace(os.path.join(d, fn),
                           os.path.join(d, fn[:-4]))
    return stats


if __name__ == "__main__":
    print(json.dumps(build(), indent=2))
