"""Viewer subject index built directly from verified DaddyRaegen catalogs.

Sources (read-only, immutable):
  catalog/unit_master.json  — units/unitforms with identity evidence
  catalog/monsters.json     — monster sprites (no region evidence -> UNKNOWN)
  catalog/vision_cards.json — VC sprites (no region evidence -> UNKNOWN)

All filesystem access goes through safe_member_path(): containment under
the archive root plus symlink resolution. Region claims come only from
``identities[].server`` evidence; absent evidence yields UNKNOWN, never an
assumed GL/JP share.
"""

from __future__ import annotations

import json
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CL = os.path.join(ROOT, "content-local")
ARCH = os.path.join(CL, "archives", "daddyraegen", "f82d603")
CATALOG = os.path.join(ARCH, "catalog")
def _viewer_dir():
    from tools.assets import storage
    return storage.viewer_dir()


VIEWER_DIR = _viewer_dir()


def safe_member_path(rel, root=ARCH):
    """Resolve ``rel`` under ``root``; return abs path or None if unsafe.

    Rejects absolute paths, ``..`` escapes, and symlink escapes. Requires
    the target to be a regular file.
    """
    if not rel or os.path.isabs(rel):
        return None
    norm = os.path.normpath(rel)
    if norm == ".." or norm.startswith(".." + os.sep):
        return None
    root_real = os.path.realpath(root)
    cand = os.path.realpath(os.path.join(root_real, norm))
    if cand != root_real and not cand.startswith(root_real + os.sep):
        return None
    if not os.path.isfile(cand):
        return None
    return cand


def _load(name):
    path = os.path.join(CATALOG, name)
    if not os.path.isfile(path):
        return []
    with open(path, encoding="utf8") as fh:
        data = json.load(fh)
    if isinstance(data, dict):
        for key in ("units", "monsters", "vision_cards", "cards"):
            if isinstance(data.get(key), list):
                return data[key]
        return []
    return data if isinstance(data, list) else []


def _asset_dir_for(mid):
    """Regional unit asset dir if present, else archive root."""
    for region in ("gl", "jp"):
        cand = os.path.join(ARCH, "regional_units", region, mid)
        if os.path.isdir(cand):
            return cand
    return ARCH


_IDENTITY_EXTRAS = None
_IDENTITY_EXTRAS_CAT = None
_RARITY_MAP = None


def _identity_extras():
    """original_id -> {unit_id, character_reference, is_shift_form}
    from unit_identity_sources.json (DaddyRaegen evidence catalog).

    Rows are merged across GL/JP/translated providers; conflicting
    unit_id values for the same original_id are kept per-region by the
    caller via ``by_region`` — ``unit_id`` is only set when unambiguous.
    """
    global _IDENTITY_EXTRAS, _IDENTITY_EXTRAS_CAT
    # cache is keyed to the catalog dir — tests/tools may repoint
    # CATALOG, and a stale cache must never leak across catalogs
    if _IDENTITY_EXTRAS is not None and _IDENTITY_EXTRAS_CAT == CATALOG:
        return _IDENTITY_EXTRAS
    _IDENTITY_EXTRAS = {}
    _IDENTITY_EXTRAS_CAT = CATALOG
    path = os.path.join(CATALOG, "unit_identity_sources.json")
    if not os.path.isfile(path):
        return _IDENTITY_EXTRAS
    try:
        with open(path, encoding="utf8") as fh:
            data = json.load(fh)
    except (OSError, json.JSONDecodeError):
        return _IDENTITY_EXTRAS
    for srv, sd in (data.get("sources") or {}).items():
        for row in sd.get("rows") or []:
            oid = str(row.get("original_id") or "")
            if not oid:
                continue
            e = _IDENTITY_EXTRAS.setdefault(oid, {
                "by_region": {}, "unit_id": None,
                "character_reference": None, "is_shift_form": False,
                "_cref_votes": set()})
            uid = str(row.get("unit_id") or "")
            e["by_region"][srv] = uid
            if e["unit_id"] is None:
                e["unit_id"] = uid
            elif e["unit_id"] != uid:
                e["unit_id"] = ""  # ambiguous across regions
            cref = str(row.get("character_reference") or "")
            if cref and cref != "0":
                e["character_reference"] = cref
            if cref != "":
                # explicit "0" is a vote AGAINST a character link —
                # track it so conflicting regional evidence can be
                # detected (V2.11.1c §5 family audit)
                e["_cref_votes"].add(cref)
            if str(row.get("is_shift_form") or "") == "1":
                e["is_shift_form"] = True
    # Regional conflict: one source asserts a character link while
    # another explicitly reports "0" (e.g. JP links 401014507 to Rain,
    # GL reports no link). Unproven relationships must not merge units —
    # drop the cref so grouping falls back to the unit's own family_id.
    for e in _IDENTITY_EXTRAS.values():
        votes = e.pop("_cref_votes", set())
        nonzero = {v for v in votes if v != "0"}
        if "0" in votes and nonzero:
            e["character_reference"] = None
            e["character_reference_conflict"] = True
    return _IDENTITY_EXTRAS


def _rarity_map():
    """original_id -> form rarity (1-7 stars) from normalized
    unitform records (aEnigmatic GL+JP). JP preferred, GL fills gaps."""
    global _RARITY_MAP
    if _RARITY_MAP is not None:
        return _RARITY_MAP
    _RARITY_MAP = {}
    import gzip
    base = os.path.join(CL, "normalized", "unitform")
    # JP first so its values win the "first seen" slots below
    for fn in ("aenigmatic-jp__units__JP.jsonl.gz",
               "aenigmatic-gl__units__GL.jsonl.gz"):
        path = os.path.join(base, fn)
        if not os.path.isfile(path):
            continue
        try:
            with gzip.open(path, "rt", encoding="utf8") as fh:
                for line in fh:
                    try:
                        rec = json.loads(line).get("record") or {}
                    except json.JSONDecodeError:
                        continue
                    rid = str(rec.get("id") or "")
                    # "unitform:JP:100000102@base" -> 100000102
                    num = rid.rsplit(":", 1)[-1].split("@")[0] \
                        if ":" in rid else ""
                    if not num.isdigit():
                        continue
                    nf = rec.get("native_fields") or {}
                    rar = nf.get("rarity")
                    if isinstance(rar, int) and rar not in _RARITY_MAP:
                        _RARITY_MAP[num] = rar
        except OSError:
            continue
    return _RARITY_MAP


def _family_fields(idmap):
    """Evidence-based family linkage for a unitform subject.

    Only attaches fields when local evidence exists; never merges
    records on name alone.
    """
    extras = _identity_extras()
    rar = _rarity_map()
    out = {}
    uids = {}
    conflict = False
    for region, oid in (idmap or {}).items():
        e = extras.get(str(oid))
        if not e:
            continue
        uid = e.get("unit_id") or ""
        if uid:
            uids[region] = uid
        if e.get("character_reference") and \
                "character_reference" not in out:
            out["character_reference"] = e["character_reference"]
        if e.get("is_shift_form"):
            out["is_shift_form"] = True
        if e.get("character_reference_conflict"):
            conflict = True
    if uids:
        vals = set(uids.values())
        if len(vals) == 1:
            out["family_id"] = next(iter(vals))
        out["family_ids"] = uids
    # grouping key: brave-shift/awakened forms reference their base
    # character; everything else groups by unit_id
    if out.get("character_reference"):
        out["group_id"] = out["character_reference"]
    elif out.get("family_id"):
        out["group_id"] = out["family_id"]
    if conflict and not out.get("character_reference"):
        out["character_reference_conflict"] = True
    for oid in (idmap or {}).values():
        r = rar.get(str(oid))
        if r is not None:
            out["rarity"] = r
            break
    return out


def _unit_subjects():
    for u in _load("unit_master.json"):
        mid = str(u.get("master_id") or u.get("original_id") or "")
        if not mid:
            continue
        assets = u.get("assets") or {}
        idmap = {}
        name = u.get("name")
        for ident in u.get("identities") or []:
            srv = ident.get("server")
            oid = ident.get("original_id")
            if srv in ("GL", "JP") and oid is not None:
                idmap[srv] = str(oid)
            if not name and ident.get("name"):
                name = ident["name"]
        anim_sets = []
        for s in assets.get("animation_sets") or []:
            if isinstance(s, dict):
                anim_sets.append({
                    "variant": s.get("variant"),
                    "sprite_sheets": s.get("sprite_sheets") or [],
                    "frame_data": s.get("frame_data"),
                    "animation_csvs": s.get("animation_csvs") or [],
                })
        yield {
            "key": f"unitform:{mid}",
            "kind": "unitform",
            "master_id": mid,
            "name": name,
            "identity_status": u.get("identity_status"),
            "regions": sorted(idmap),
            "identities": idmap,
            "icon": assets.get("icon"),
            "icons": assets.get("icons") or [],
            "illustration": assets.get("illustration"),
            "illustrations": assets.get("illustrations") or [],
            "sprite_sheets": assets.get("sprite_sheets") or [],
            "animation_csvs": assets.get("animation_csvs") or [],
            "frame_data_files": assets.get("frame_data_files") or [],
            "animation_sets": anim_sets,
            "asset_dir": _asset_dir_for(mid),
            **_family_fields(idmap),
        }


def _simple_subjects(kind, filename, id_field="id"):
    for row in _load(filename):
        mid = str(row.get(id_field) or "")
        if not mid:
            continue
        sheet = row.get("sprite_sheet")
        idle = row.get("idle_animation")
        cgg = row.get("frame_data")
        yield {
            "key": f"{kind}:{mid}",
            "kind": kind,
            "master_id": mid,
            "name": row.get("name"),
            "identity_status": "no_region_evidence",
            "regions": [],
            "identities": {},
            "icon": None,
            "icons": [],
            "illustration": None,
            "illustrations": [],
            "sprite_sheets": [sheet] if sheet else [],
            "animation_csvs": [idle] if idle else [],
            "frame_data_files": [cgg] if cgg else [],
            "animation_sets": [],
            "asset_dir": ARCH,
        }


def load_subjects(catalog_dir=CATALOG):
    global CATALOG, ARCH
    CATALOG = catalog_dir
    ARCH = os.path.dirname(catalog_dir)
    subjects = []
    subjects.extend(_unit_subjects())
    subjects.extend(_simple_subjects("enemy", "monsters.json"))
    subjects.extend(_simple_subjects("visioncard", "vision_cards.json"))
    return subjects


def resolve_rel(subject, rel):
    return (safe_member_path(rel, subject["asset_dir"]) or
            safe_member_path(rel, ARCH))


def sheet_paths(subject, variant=None):
    """Ordered {page_id: abs_path} sprite sheets for a subject/variant."""
    rels = []
    if variant:
        for s in subject.get("animation_sets") or []:
            if s.get("variant") == variant:
                rels = s.get("sprite_sheets") or []
                break
    if not rels:
        rels = subject.get("sprite_sheets") or []
    out = {}
    for i, rel in enumerate(rels):
        p = resolve_rel(subject, rel)
        if p:
            out[i] = p
    return out


def anim_csv_paths(subject, variant=None):
    """{anim_name: abs_path} for cgs timing files of a variant."""
    rels = []
    if variant:
        for s in subject.get("animation_sets") or []:
            if s.get("variant") == variant:
                rels = s.get("animation_csvs") or []
                break
    if not rels:
        rels = subject.get("animation_csvs") or []
    from tools.assets import cgg as cggmod
    out = {}
    for rel in rels:
        p = resolve_rel(subject, rel)
        if not p:
            continue
        name = cggmod.anim_name_from_path(p)
        if name:
            out[name] = p
    return out


def frame_data_path(subject, variant=None):
    rel = None
    if variant:
        for s in subject.get("animation_sets") or []:
            if s.get("variant") == variant:
                rel = s.get("frame_data")
                break
    if not rel:
        rels = subject.get("frame_data_files") or []
        rel = rels[0] if rels else None
    return resolve_rel(subject, rel) if rel else None


def icon_path(subject):
    cands = []
    if subject.get("icon"):
        cands.append(subject["icon"])
    cands.extend(subject.get("icons") or [])
    for rel in cands:
        if isinstance(rel, str):
            p = resolve_rel(subject, rel)
            if p:
                return p
    return None


def illustration_path(subject):
    cands = []
    if subject.get("illustration"):
        cands.append(subject["illustration"])
    cands.extend(subject.get("illustrations") or [])
    for rel in cands:
        if isinstance(rel, str):
            p = resolve_rel(subject, rel)
            if p:
                return p
    return None
