"""Build the Godot Asset Viewer manifest and bake animation strips.

Usage:
  python3 -m tools.assets.build_viewer manifest
  python3 -m tools.assets.build_viewer bake --key unitform:100000102
  python3 -m tools.assets.build_viewer bake --demo            # curated set
  python3 -m tools.assets.build_viewer bake --all --limit N   # bounded bulk

Outputs (all under content-local/viewer/, local-only, regenerable):
  manifest.json                      subject + animation index
  baked/<safe_key>/<variant>/<anim>.png + .json   composed strips
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys

from PIL import Image

from tools.assets import cgg as cggmod
from tools.assets import subjects as subjmod

VIEWER_DIR = os.environ.get(
    "FFBE_VIEWER_DIR",
    os.path.join(subjmod.CL, "viewer"))
try:
    from tools.assets import storage as _storage
    VIEWER_DIR = _storage.viewer_dir()
except Exception:
    pass
MANIFEST = os.path.join(VIEWER_DIR, "manifest.json")
BAKED = os.path.join(VIEWER_DIR, "baked")

# Animations prioritized for reconstruction (spec section 4).
PRIORITY_ANIMS = ["idle", "standby", "atk", "attack", "magic_atk",
                  "magic", "damage", "dying", "dead", "win", "win_before",
                  "limit_atk", "limit", "move", "jump"]
# Categories reported as unsupported when encountered.
UNSUPPORTED_PATTERNS = ("appear", "vanish", "spawn", "portal")


def _safe_key(key):
    return key.replace(":", "__").replace("/", "_")


def discover_anims(subject, variant=None):
    """Return {anim_name: {"cgg": path|None, "cgs": path|None,
    "status": ...}} for a subject variant."""
    cgg_path = subjmod.frame_data_path(subject, variant)
    cgs_map = subjmod.anim_csv_paths(subject, variant)
    sheets = subjmod.sheet_paths(subject, variant)
    out = {}
    for name, cgs_path in sorted(cgs_map.items()):
        status = "ready"
        if not sheets:
            status = "missing_sheet"
        elif cgg_path is None:
            status = "missing_cgg"
        elif not os.path.isfile(cgg_path):
            status = "missing_cgg"
        elif any(p in name for p in UNSUPPORTED_PATTERNS):
            status = "unsupported_variant"
        out[name] = {"cgg": cgg_path, "cgs": cgs_path, "status": status}
    # cgs files without timing rows still listed; cgg-only aniamtions:
    for name in PRIORITY_ANIMS:
        if name not in out:
            out[name] = {"cgg": cgg_path, "cgs": None,
                         "status": "no_timing_data" if cgg_path else
                         "missing_cgg"}
    return out


def bake_anim(subject, variant, anim, viewer_dir=VIEWER_DIR):
    """Bake one animation. Returns manifest fragment or raises."""
    info = discover_anims(subject, variant).get(anim)
    if not info or info["status"] != "ready":
        raise cggmod.AssetFormatError(
            f"animation {anim} not ready: "
            f"{(info or {}).get('status', 'absent')}")
    sheets_rel = subjmod.sheet_paths(subject, variant)
    if not sheets_rel:
        raise cggmod.AssetFormatError("no sprite sheets")
    sheets = {pid: Image.open(p).convert("RGBA")
              for pid, p in sheets_rel.items()}
    sheet_sizes = {pid: im.size for pid, im in sheets.items()}
    cgg_frames = cggmod.parse_cgg(info["cgg"])
    cgs_frames = cggmod.parse_cgs(info["cgs"], len(cgg_frames))
    violations = cggmod.validate_frame_bounds(cgg_frames, sheet_sizes)
    if violations:
        raise cggmod.AssetFormatError(
            f"{len(violations)} frame bound violations; first: "
            f"{violations[0]}")
    out_dir = os.path.join(BAKED, _safe_key(subject["key"]),
                           variant or "main")
    os.makedirs(out_dir, exist_ok=True)
    png_path = os.path.join(out_dir, f"{anim}.png")
    json_path = os.path.join(out_dir, f"{anim}.json")
    sheet_hash = hashlib.sha256()
    for pid in sorted(sheets):
        sheet_hash.update(pid.encode())
        sheet_hash.update(cggmod.sha256_file(sheets_rel[pid]).encode())
    meta = cggmod.bake_animation(
        cgg_frames, cgs_frames, sheets, png_path, json_path,
        source_hashes={
            "cgg": cggmod.sha256_file(info["cgg"]),
            "cgs": cggmod.sha256_file(info["cgs"]),
            "sheets": sheet_hash.hexdigest()})
    meta["sheet_pages"] = len(sheets)
    # strip hash for cache validation (all pages)
    strip_hash = hashlib.sha256()
    for pf in meta.get("page_files", [os.path.basename(png_path)]):
        strip_hash.update(cggmod.sha256_file(
            os.path.join(out_dir, pf)).encode())
    meta["strip_sha256"] = strip_hash.hexdigest()
    with open(json_path, "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    # multi-page strips: point "png" at page 0 (full set in page_files)
    pfiles = meta.get("page_files") or [os.path.basename(png_path)]
    first_png = os.path.join(out_dir, pfiles[0])
    return {
        "anim": anim,
        "variant": variant or "main",
        "png": first_png if os.path.exists(first_png) else png_path,
        "json": json_path,
        "frame_count": meta["frame_count"],
        "duration": meta["total_duration"],
        "status": "baked",
        "diagnostics": [],
    }


BG_DIR = os.path.join(subjmod.ARCH, "battle_bg")
BG_EXTS = (".png", ".jpg", ".jpeg")


def _bg_subjects(limit=4000):
    """Battle background pseudo-subjects (static images, no region evidence)."""
    if not os.path.isdir(BG_DIR):
        return
    count = 0
    for fn in sorted(os.listdir(BG_DIR)):
        if count >= limit:
            break
        low = fn.lower()
        if not low.endswith(BG_EXTS):
            continue
        name = os.path.splitext(fn)[0]
        yield {
            "key": f"battlebg:{name}",
            "kind": "battlebg",
            "master_id": name,
            "name": name.replace("_", " "),
            "identity_status": "no_region_evidence",
            "regions": [],
            "identities": {},
            "icon": None, "icons": [],
            "illustration": None, "illustrations": [],
            "sprite_sheets": [], "animation_csvs": [],
            "frame_data_files": [], "animation_sets": [],
            "asset_dir": BG_DIR,
            "static_image": f"battle_bg/{fn}",
        }
        count += 1


def build_manifest(subjects=None, viewer_dir=VIEWER_DIR):
    """Write manifest.json describing all subjects and baked anims."""
    if subjects is None:
        subjects = subjmod.load_subjects()
    subjects = list(subjects) + list(_bg_subjects())
    os.makedirs(viewer_dir, exist_ok=True)
    entries = []
    stats = {"subjects": 0, "with_name": 0, "regions": {"GL": 0, "JP": 0,
             "both": 0, "unknown": 0}, "kinds": {}}
    for s in subjects:
        stats["subjects"] += 1
        stats["kinds"][s["kind"]] = stats["kinds"].get(s["kind"], 0) + 1
        if s.get("name"):
            stats["with_name"] += 1
        regs = set(s.get("regions") or [])
        if regs == {"GL", "JP"}:
            stats["regions"]["both"] += 1
        elif regs:
            stats["regions"][next(iter(regs))] += 1
        else:
            stats["regions"]["unknown"] += 1
        variants = [vs.get("variant") or "main"
                    for vs in s.get("animation_sets") or []] or ["main"]
        anims = {}
        for v in ([] if s["kind"] == "battlebg" else variants):
            discovered = discover_anims(s, None if v == "main" else v)
            baked_dir = os.path.join(BAKED, _safe_key(s["key"]), v)
            for name, info in discovered.items():
                frag = None
                jp = os.path.join(baked_dir, f"{name}.json")
                pp = os.path.join(baked_dir, f"{name}.png")
                if os.path.isfile(jp) and os.path.isfile(pp):
                    try:
                        with open(jp, encoding="utf8") as fh:
                            meta = json.load(fh)
                        frag = {
                            "status": "baked",
                            "png": pp, "json": jp,
                            "frame_count": meta.get("frame_count"),
                            "duration": meta.get("total_duration"),
                        }
                    except (OSError, json.JSONDecodeError):
                        frag = {"status": "corrupt_cache"}
                if frag is None:
                    frag = {"status": info["status"]}
                anims[f"{v}:{name}"] = frag
        static_img = None
        if s.get("static_image"):
            static_img = subjmod.resolve_rel(s, s["static_image"])
        entries.append({
            "key": s["key"],
            "kind": s["kind"],
            "master_id": s["master_id"],
            "name": s.get("name"),
            "identity_status": s.get("identity_status"),
            "regions": s.get("regions") or [],
            "identities": s.get("identities") or {},
            "icon": subjmod.icon_path(s),
            "illustration": subjmod.illustration_path(s),
            "static_image": static_img,
            "has_sheets": bool(s.get("sprite_sheets")),
            "anims": anims,
        })
    manifest = {
        "format": "ffbe-viewer-manifest-1",
        "provider": "daddyraegen",
        "revision": "f82d603",
        "rights": {"runtime_usage": "BLOCKED",
                   "redistribution": "BLOCKED",
                   "mode": "local_research_only"},
        "stats": stats,
        "subjects": entries,
    }
    tmp = MANIFEST + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False)
    os.replace(tmp, MANIFEST)
    return stats


def _find_subject(subjects, key):
    for s in subjects:
        if s["key"] == key or s["master_id"] == key:
            return s
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(prog="build_viewer")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("manifest")
    b = sub.add_parser("bake")
    b.add_argument("--key")
    b.add_argument("--demo", action="store_true")
    b.add_argument("--all", action="store_true")
    b.add_argument("--limit", type=int, default=0)
    b.add_argument("--anims", default="")
    b.add_argument("--variant", default="")
    args = ap.parse_args(argv)

    subjects = subjmod.load_subjects()
    if args.cmd == "manifest":
        print(json.dumps(build_manifest(subjects), indent=2))
        return 0

    wanted_anims = [a for a in args.anims.split(",") if a] or None
    targets = []
    if args.demo:
        demo_ids = ["100000102", "100000103", "204000103", "401014207",
                    "9990196"]
        for s in subjects:
            if s["master_id"] in demo_ids or \
                    any(d in (s.get("name") or "") for d in
                        ("Rain", "Kain")):
                targets.append(s)
    elif args.all:
        targets = [s for s in subjects if s.get("sprite_sheets")]
        if args.limit:
            targets = targets[:args.limit]
    elif args.key:
        s = _find_subject(subjects, args.key)
        if not s:
            print(f"subject not found: {args.key}", file=sys.stderr)
            return 2
        targets = [s]
    else:
        ap.error("bake requires --key, --demo or --all")

    results = {"baked": 0, "skipped": 0, "failed": []}
    for s in targets:
        variants = ([args.variant] if args.variant else
                    [vs.get("variant") or "main"
                     for vs in s.get("animation_sets") or []] or ["main"])
        for v in variants:
            varg = None if v == "main" else v
            discovered = discover_anims(s, varg)
            names = wanted_anims or [n for n, i in discovered.items()
                                     if i["status"] == "ready"]
            for name in names:
                try:
                    bake_anim(s, varg, name)
                    results["baked"] += 1
                except Exception as exc:  # diagnostic, not fatal
                    results["failed"].append(
                        {"key": s["key"], "anim": name,
                         "error": str(exc)[:200]})
                    results["skipped"] += 1
    stats = build_manifest(subjects)
    print(json.dumps({"bake": results, "manifest_stats": stats},
                     indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
