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

import os as _os
import sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.dirname(
    _os.path.dirname(_os.path.abspath(__file__)))))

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


def _cgs_has_displayable_frame(path):
    """True when the CGS file contains at least one row with delay > 0.

    V2.12A.2: ~20 real CGS files carry a single zero-delay row — they
    parse as errors at bake time but are really 'no displayable
    timing', i.e. unavailable rather than failed (audit found 21 such
    slots across 7 units). Cheap line scan, no full parse.
    """
    try:
        with open(path, "r", encoding="utf-8", newline="") as fh:
            for row in fh:
                row = row.strip()
                if not row:
                    continue
                parts = [c.strip() for c in row.split(",")]
                if len(parts) >= 4:
                    try:
                        if int(parts[3]) > 0:
                            return True
                    except ValueError:
                        continue
        return False
    except OSError:
        return False


def _provider_gif_path(subject, anim):
    """Path of the provider pre-rendered GIF for (subject, anim), or
    None. Lazy import avoids the build_viewer <-> gif_fallback_bake
    circular dependency."""
    try:
        from tools.assets import gif_fallback_bake as gfb
        return gfb.gif_path_for(subject, anim)
    except Exception:
        return None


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
        elif cgs_path and os.path.isfile(cgs_path) and \
                not _cgs_has_displayable_frame(cgs_path):
            # V2.12A.3: a CGS file whose rows are ALL zero-delay has
            # no displayable timing, but the provider may ship a
            # pre-rendered GIF for the same animation — recover it as
            # an honest alternate-source clip (gif_only) instead of
            # hiding the slot entirely.
            status = "gif_only" if _provider_gif_path(subject,
                                                    name) else \
                "no_timing_data"
        out[name] = {"cgg": cgg_path, "cgs": cgs_path, "status": status}
    # cgs files without timing rows still listed; cgg-only aniamtions:
    for name in PRIORITY_ANIMS:
        if name not in out:
            out[name] = {"cgg": cgg_path, "cgs": None,
                         "status": "no_timing_data" if cgg_path else
                         "missing_cgg"}
    return out


def bake_anim(subject, variant, anim, viewer_dir=None):
    """Bake one animation. Returns manifest fragment or raises."""
    info = discover_anims(subject, variant).get(anim)
    if info and info.get("status") == "gif_only":
        # V2.12A.3: CGS has no displayable timing; bake the provider's
        # own pre-rendered GIF as an honest alternate-source clip.
        return _bake_gif_anim(subject, variant, anim, info,
                              viewer_dir)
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
    # Only CGG frames actually referenced by this animation's timing
    # rows are composited — validating the whole CGG table would let
    # unused broken rows block otherwise-valid animations (V2.11.1a).
    used = sorted({af["cgg_frame"] for af in cgs_frames})
    sub_frames = [cgg_frames[i] for i in used]
    violations = cggmod.validate_frame_bounds(sub_frames, sheet_sizes)
    if violations:
        raise cggmod.AssetFormatError(
            f"{len(violations)} frame bound violations; first: "
            f"{violations[0]}")
    viewer_dir = viewer_dir or VIEWER_DIR
    out_dir = os.path.join(viewer_dir, "baked", _safe_key(subject["key"]),
                           variant or "main")
    os.makedirs(out_dir, exist_ok=True)
    # Bake into a private temp dir and commit atomically: a failed or
    # interrupted rebuild must never destroy a previously valid cache
    # (V2.11.1b §5). Old outputs are only removed AFTER the new strip
    # is fully written, hashed and validated.
    import shutil
    import threading
    # pid+thread+anim keeps concurrent workers (thread pool) and
    # simultaneous manual/batch bakes from sharing a temp dir
    tmp_dir = out_dir + ".tmp-%d-%d-%s" % (
        os.getpid(), threading.get_ident(), anim)
    shutil.rmtree(tmp_dir, ignore_errors=True)
    os.makedirs(tmp_dir)
    try:
        png_path = os.path.join(tmp_dir, f"{anim}.png")
        json_path = os.path.join(tmp_dir, f"{anim}.json")
        sheet_hash = hashlib.sha256()
        for pid in sorted(sheets):
            sheet_hash.update(str(pid).encode())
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
                os.path.join(tmp_dir, pf)).encode())
        meta["strip_sha256"] = strip_hash.hexdigest()
        with open(json_path, "w", encoding="utf-8") as fh:
            json.dump(meta, fh)
        # commit: drop previous outputs for THIS anim only, then move
        # the validated new files into place
        import glob as _glob
        for old in _glob.glob(os.path.join(out_dir, anim + ".*")) + \
                _glob.glob(os.path.join(out_dir, anim + "_p*.png")):
            try:
                os.remove(old)
            except OSError:
                pass
        for fn in os.listdir(tmp_dir):
            os.replace(os.path.join(tmp_dir, fn),
                       os.path.join(out_dir, fn))
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    # multi-page strips: point "png" at page 0 (full set in page_files)
    pfiles = meta.get("page_files") or [os.path.basename(png_path)]
    first_png = os.path.join(out_dir, pfiles[0])
    return {
        "anim": anim,
        "variant": variant or "main",
        "png": first_png if os.path.exists(first_png) else png_path,
        "json": os.path.join(out_dir, f"{anim}.json"),
        "frame_count": meta["frame_count"],
        "duration": meta["total_duration"],
        "status": "baked",
        "diagnostics": [],
    }


def _bake_gif_anim(subject, variant, anim, info, viewer_dir=None):
    """Bake a ``gif_only`` animation from the provider's pre-rendered
    GIF (V2.12A.3). Same atomic tmp-dir commit as :func:`bake_anim`;
    output is an honest ``provider_gif`` ffbe-strip-2 clip."""
    import shutil
    import threading
    from tools.assets import gif_fallback_bake as gfb
    gp = _provider_gif_path(subject, anim)
    if gp is None:
        raise cggmod.AssetFormatError(
            f"animation {anim}: gif_only but provider GIF missing")
    viewer_dir = viewer_dir or VIEWER_DIR
    out_dir = os.path.join(viewer_dir, "baked", _safe_key(subject["key"]),
                           variant or "main")
    os.makedirs(out_dir, exist_ok=True)
    tmp_dir = out_dir + ".tmp-%d-%d-%s" % (
        os.getpid(), threading.get_ident(), anim)
    shutil.rmtree(tmp_dir, ignore_errors=True)
    os.makedirs(tmp_dir)
    try:
        stage = os.path.join(tmp_dir, "stage")
        png_path = os.path.join(tmp_dir, f"{anim}.png")
        json_path = os.path.join(tmp_dir, f"{anim}.json")
        meta = gfb.bake_gif_clip(gp, stage, anim, png_path, json_path)
        # bake_gif_clip writes page strips under stage/ and the meta
        # json at json_path; promote staged pages into tmp_dir so the
        # shared commit loop below moves everything atomically
        for pf in meta.get("page_files", []):
            os.replace(os.path.join(stage, pf),
                       os.path.join(tmp_dir, pf))
        shutil.rmtree(stage, ignore_errors=True)
        # commit: drop previous outputs for THIS anim only
        import glob as _glob
        for old in _glob.glob(os.path.join(out_dir, anim + ".*")) + \
                _glob.glob(os.path.join(out_dir, anim + "_p*.png")):
            try:
                os.remove(old)
            except OSError:
                pass
        for fn in os.listdir(tmp_dir):
            os.replace(os.path.join(tmp_dir, fn),
                       os.path.join(out_dir, fn))
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    pfiles = meta.get("page_files") or [os.path.basename(png_path)]
    first_png = os.path.join(out_dir, pfiles[0])
    return {
        "anim": anim,
        "variant": variant or "main",
        "png": first_png if os.path.exists(first_png)
        else os.path.join(out_dir, f"{anim}.png"),
        "json": os.path.join(out_dir, f"{anim}.json"),
        "frame_count": meta["frame_count"],
        "duration": meta["total_duration"],
        "status": "baked",
        "diagnostics": ["provider_gif alternate source"],
    }


BG_DIR = os.path.join(subjmod.ARCH, "battle_bg")
BG_EXTS = (".png", ".jpg", ".jpeg")


def _bg_subjects(limit=4000):
    """Battle background pseudo-subjects (static images, no region
    evidence). Many stems exist as BOTH .png and .jpg — they are
    distinct files and stay distinct subjects (verified count = file
    count), but keys must be unique and stable: the preferred format
    (.png > .jpg > .jpeg) keeps the plain ``battlebg:<stem>`` key and
    alternates get a deterministic ``@<ext>`` suffix (V2.11.1b §7)."""
    if not os.path.isdir(BG_DIR):
        return
    files = []
    for fn in sorted(os.listdir(BG_DIR)):
        low = fn.lower()
        if low.endswith(BG_EXTS):
            files.append(fn)
    # group by stem, pick a deterministic primary per stem
    stems = {}
    for fn in files:
        stems.setdefault(os.path.splitext(fn)[0], []).append(fn)
    rank = {".png": 0, ".jpg": 1, ".jpeg": 2}
    count = 0
    for stem in sorted(stems):
        variants = sorted(stems[stem],
                          key=lambda f: (rank.get(
                              os.path.splitext(f)[1].lower(), 9), f))
        for vi, fn in enumerate(variants):
            if count >= limit:
                return
            name = os.path.splitext(fn)[0]
            ext = os.path.splitext(fn)[1].lower().lstrip(".")
            key = f"battlebg:{name}" if vi == 0 else \
                f"battlebg:{name}@{ext}"
            disp = name.replace("_", " ")
            if vi > 0:
                disp += f" ({ext.upper()})"
            yield {
                "key": key,
                "kind": "battlebg",
                "master_id": name,
                "name": disp,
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


def _cache_fragment(baked_dir, name, info):
    """Version-aware baked-cache discovery for strip-1 and strip-2.

    strip-1: <anim>.png + <anim>.json (direct PNG sha256).
    strip-2: <anim>.json + page_files[] PNGs (combined page digest).
    Returns a manifest fragment dict.
    """
    jp = os.path.join(baked_dir, f"{name}.json")
    if not os.path.isfile(jp):
        # orphan strip output without its manifest = partial/corrupt
        # cache, not a clean "never baked" state (V2.11.1b §10)
        if os.path.isfile(os.path.join(baked_dir, f"{name}.png")) or \
                os.path.isfile(os.path.join(baked_dir,
                                            f"{name}_p0.png")):
            return {"status": "corrupt_cache"}
        return {"status": info["status"]}
    try:
        with open(jp, encoding="utf8") as fh:
            meta = json.load(fh)
    except (OSError, json.JSONDecodeError):
        return {"status": "corrupt_cache"}
    fmt = str(meta.get("format", ""))
    if fmt == "ffbe-strip-2":
        pages = meta.get("page_files") or []
        if not pages:
            return {"status": "corrupt_cache"}
        pngs = [os.path.join(baked_dir, str(p)) for p in pages]
        if not all(os.path.isfile(p) for p in pngs):
            return {"status": "corrupt_cache"}
        # combined digest must match recorded strip_sha256 if present
        expect = str(meta.get("strip_sha256", ""))
        if expect:
            h = hashlib.sha256()
            for p in pngs:
                h.update(cggmod.sha256_file(p).encode())
            if h.hexdigest() != expect:
                return {"status": "corrupt_cache"}
        # stale source check: recorded source hashes must match inputs
        stale = _sources_stale(meta, info)
        if stale:
            return {"status": "stale_cache", "reason": stale}
        return {"status": "baked", "png": pngs[0], "json": jp,
                "page_files": [os.path.basename(p) for p in pngs],
                "format": fmt,
                "frame_count": meta.get("frame_count"),
                "duration": meta.get("total_duration")}
    # legacy strip-1 (or unknown): require png+json, verify direct hash
    pp = os.path.join(baked_dir, f"{name}.png")
    if not os.path.isfile(pp):
        return {"status": "corrupt_cache"}
    expect = str(meta.get("strip_sha256", ""))
    if expect and cggmod.sha256_file(pp) != expect:
        return {"status": "corrupt_cache"}
    stale = _sources_stale(meta, info)
    if stale:
        return {"status": "stale_cache", "reason": stale}
    return {"status": "baked", "png": pp, "json": jp,
            "format": fmt or "ffbe-strip-1",
            "frame_count": meta.get("frame_count"),
            "duration": meta.get("total_duration")}


def _sources_stale(meta, info):
    """Return reason string if baked clip sources changed, else None."""
    for key, path_key in (("source_sha256_cgg", "cgg"),
                          ("source_sha256_cgs", "cgs")):
        recorded = meta.get(key)
        src = info.get(path_key)
        if recorded and src and os.path.isfile(src) \
                and cggmod.sha256_file(src) != recorded:
            return f"{path_key} hash changed"
    recorded_algo = meta.get("algo_version")
    # provider_gif clips bypass CGG compositing entirely — their pixels
    # come from the provider's own rendered GIF, so cgg ALGO_VERSION
    # bumps must not invalidate them (V2.12A.2)
    if recorded_algo is not None and \
            meta.get("source_kind") != "provider_gif":
        algo = int(recorded_algo or 1)
        if algo != cggmod.ALGO_VERSION:
            return f"algo_version {algo} != {cggmod.ALGO_VERSION}"
    # legacy strip-1 meta carries no algo_version: its "format" field is
    # the version marker, so absence must not invalidate it
    return None


def all_subjects(catalog=""):
    """Authoritative subject list — the ONLY place catalog composition
    happens. Real mode returns unit/enemy/visioncard subjects plus
    battle backgrounds exactly once; catalog mode returns the fixture
    subjects verbatim (no backgrounds)."""
    if catalog:
        return _load_catalog(catalog)
    return list(subjmod.load_subjects()) + list(_bg_subjects())


def build_manifest(subjects=None, viewer_dir=None,
                   manifest_name="manifest.json", include_bg=None):
    """Write manifest.json describing all subjects and baked anims.

    ``subjects=None`` resolves the authoritative catalog via
    :func:`all_subjects`. Callers that already built the complete list
    (e.g. with a fixture catalog) pass it verbatim — backgrounds are
    never appended a second time (V2.11.1b manifest duplication fix).
    ``include_bg`` is accepted for backward compatibility and ignored.
    """
    viewer_dir = viewer_dir or VIEWER_DIR
    if subjects is None:
        subjects = all_subjects()
    subjects = list(subjects)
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
            r = next(iter(regs))
            stats["regions"][r] = stats["regions"].get(r, 0) + 1
        else:
            stats["regions"]["unknown"] += 1
        variants = [vs.get("variant") or "main"
                    for vs in s.get("animation_sets") or []] or ["main"]
        anims = {}
        for v in ([] if s["kind"] == "battlebg" else variants):
            try:
                discovered = discover_anims(s, None if v == "main" else v)
            except Exception as exc:
                discovered = {"__scan_error__": {
                    "cgg": None, "cgs": None, "status": "scan_error",
                    "error": str(exc)[:200]}}
            baked_dir = os.path.join(viewer_dir, "baked",
                                       _safe_key(s["key"]), v)
            for name, info in discovered.items():
                frag = _cache_fragment(baked_dir, name, info)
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
            "family_id": s.get("family_id"),
            "group_id": s.get("group_id"),
            "character_reference": s.get("character_reference"),
            "is_shift_form": s.get("is_shift_form", False),
            "rarity": s.get("rarity"),
            "regions": s.get("regions") or [],
            "identities": s.get("identities") or {},
            "icon": subjmod.icon_path(s),
            "illustration": subjmod.illustration_path(s),
            "static_image": static_img,
            "has_sheets": bool(s.get("sprite_sheets")),
            "anims": anims,
        })
    # unique stable subject keys: exact duplicates are collapsed and
    # counted; same-key records with DIFFERENT content are real identity
    # collisions — reported, never silently deleted (V2.11.1b §7)
    seen_keys = {}
    deduped = 0
    collisions = []
    unique_entries = []
    for e in entries:
        k = e["key"]
        if k in seen_keys:
            if json.dumps(e, sort_keys=True, default=str) == \
                    json.dumps(seen_keys[k], sort_keys=True, default=str):
                deduped += 1
                continue
            collisions.append(k)
        else:
            seen_keys[k] = e
        unique_entries.append(e)
    stats["duplicate_keys_deduped"] = deduped
    stats["key_collisions"] = collisions
    stats["subjects"] = len(unique_entries)
    manifest = {
        "format": "ffbe-viewer-manifest-1",
        "provider": "daddyraegen",
        "revision": "f82d603",
        "rights": {"runtime_usage": "BLOCKED",
                   "redistribution": "BLOCKED",
                   "mode": "local_research_only"},
        "stats": stats,
        "subjects": unique_entries,
    }
    mpath = os.path.join(viewer_dir, manifest_name)
    tmp = mpath + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False)
    os.replace(tmp, mpath)
    return stats


def _find_subject(subjects, key):
    for s in subjects:
        if s["key"] == key or s["master_id"] == key:
            return s
    return None


def _load_catalog(path):
    """Load a fixture subject catalog (project-owned synthetic sources)."""
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    subjects = data.get("subjects", data if isinstance(data, list) else [])
    cat_dir = os.path.dirname(os.path.abspath(path))
    for s in subjects:
        ad = s.get("asset_dir") or cat_dir
        if not os.path.isabs(ad):
            ad = os.path.normpath(os.path.join(cat_dir, ad))
        s["asset_dir"] = ad
    return subjects


def _bake_one(subject, variant, anim, viewer_dir=None):
    """Bake a single animation; returns structured job result."""
    import time
    t0 = time.time()
    job = {"key": subject["key"], "variant": variant or "main",
           "anim": anim, "status": "failed", "png": None, "json": None,
           "error_code": None, "error_message": None,
           "cache": "miss", "elapsed": 0.0}
    try:
        frag = bake_anim(subject, variant, anim, viewer_dir)
        job.update({"status": "ok", "png": frag["png"],
                    "json": frag["json"], "cache": "written"})
    except cggmod.AssetFormatError as exc:
        job["error_code"] = "unsupported"
        job["error_message"] = str(exc)[:300]
        job["status"] = "unsupported"
    except Exception as exc:  # diagnostic, not fatal
        job["error_code"] = "error"
        job["error_message"] = str(exc)[:300]
    job["elapsed"] = round(time.time() - t0, 3)
    return job


def main(argv=None):
    ap = argparse.ArgumentParser(prog="build_viewer")
    sub = ap.add_subparsers(dest="cmd", required=True)
    mp = sub.add_parser("manifest")
    mp.add_argument("--catalog", default="")
    b = sub.add_parser("bake")
    b.add_argument("--key")
    b.add_argument("--demo", action="store_true")
    b.add_argument("--all", action="store_true")
    b.add_argument("--limit", type=int, default=0)
    b.add_argument("--anims", default="")
    b.add_argument("--variant", default="")
    b.add_argument("--catalog", default="",
                   help="fixture subject catalog JSON (synthetic)")
    b.add_argument("--report", default="",
                   help="write structured job results JSON here")
    args = ap.parse_args(argv)

    if args.cmd == "manifest":
        cat = getattr(args, "catalog", "")
        subjects = all_subjects(cat)
        mname = "fixture_manifest.json" if cat else "manifest.json"
        stats = build_manifest(subjects, manifest_name=mname)
        print(json.dumps(stats, indent=2))
        return 0

    # one authoritative catalog — backgrounds included exactly once
    subjects = all_subjects(getattr(args, "catalog", "") or "")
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
            first_anim = (args.anims or "").split(",")[0]
            job = {"key": args.key,
                   "variant": args.variant or "main",
                   "anim": first_anim, "status": "fail",
                   "png": None, "json": None,
                   "error_code": "subject_not_found",
                   "error_message": f"subject not found: {args.key}",
                   "cache": "skip", "elapsed": 0.0}
            _write_report(args, {"bake": {"requested": 1, "ok": 0,
                             "failed": 1, "jobs": [job]},
                             "manifest_stats": {}})
            print(f"subject not found: {args.key}", file=sys.stderr)
            return 2
        targets = [s]
    else:
        ap.error("bake requires --key, --demo or --all")

    # refuse to write into a missing/unwritable cache volume — never
    # silently fall back to filling the root filesystem
    try:
        from tools.assets import storage as _st
        _st.ensure_writable(VIEWER_DIR)
    except Exception as exc:
        job = {"key": args.key or "", "variant": args.variant or "main",
               "anim": (args.anims or "").split(",")[0],
               "status": "fail", "png": None, "json": None,
               "error_code": "cache_unavailable",
               "error_message": str(exc)[:300],
               "cache": "skip", "elapsed": 0.0}
        _write_report(args, {"bake": {"requested": 1, "ok": 0,
                         "failed": 1, "jobs": [job]},
                         "manifest_stats": {}})
        print(f"cache unavailable: {exc}", file=sys.stderr)
        return 3

    jobs = []
    n_ok = n_fail = 0
    for s in targets:
        # --variant selects exactly one variant ("main" = subject-level);
        # without it, every discovered variant is processed.
        variants = ([args.variant] if args.variant else
                    [vs.get("variant") or "main"
                     for vs in s.get("animation_sets") or []] or ["main"])
        for v in variants:
            varg = None if v == "main" else v
            try:
                discovered = discover_anims(s, varg)
            except Exception as exc:
                jobs.append({"key": s["key"], "variant": v or "main",
                             "anim": "", "status": "fail",
                             "png": None, "json": None,
                             "error_code": "scan_error",
                             "error_message": str(exc)[:300],
                             "cache": "skip", "elapsed": 0.0})
                n_fail += 1
                continue
            names = wanted_anims or [n for n, i in discovered.items()
                                     if i["status"] in ("ready",
                                                        "gif_only")]
            for name in names:
                info = discovered.get(name) or {}
                if info.get("status") not in (None, "ready", "gif_only"):
                    jobs.append({"key": s["key"], "variant": v or "main",
                                 "anim": name, "status": "unsupported",
                                 "error_code": "precondition",
                                 "error_message":
                                     f"animation not ready: "
                                     f"{info.get('status')}",
                                 "png": None, "json": None,
                                 "cache": "skip", "elapsed": 0.0})
                    n_fail += 1
                    continue
                job = _bake_one(s, varg, name)
                jobs.append(job)
                if job["status"] == "ok":
                    n_ok += 1
                else:
                    n_fail += 1
    mname = "fixture_manifest.json" if args.catalog else "manifest.json"
    stats = build_manifest(subjects, manifest_name=mname)
    report = {"bake": {"requested": len(jobs), "ok": n_ok,
                       "failed": n_fail, "jobs": jobs},
              "manifest_stats": stats}
    _write_report(args, report)
    print(json.dumps(report, indent=2))
    # exit non-zero when any requested job failed (was always 0 before)
    return 0 if n_fail == 0 else 1


def _write_report(args, report):
    if not getattr(args, "report", ""):
        return
    os.makedirs(os.path.dirname(os.path.abspath(args.report)),
                exist_ok=True)
    tmp = args.report + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1)
    os.replace(tmp, args.report)


if __name__ == "__main__":
    raise SystemExit(main())
