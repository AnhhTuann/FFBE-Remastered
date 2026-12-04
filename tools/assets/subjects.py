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
