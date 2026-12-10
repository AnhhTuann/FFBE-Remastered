#!/usr/bin/env python3
"""Backfill ``src_min`` into existing baked clip JSON metadata.

V2.11.2 fidelity fix: strip-2 clips are content-fit canvases, so each
animation's canvas lives in its own translated copy of the shared
source coordinate space. ``src_min`` (placement-bounds minimum in
source coords, added to new bakes by ``cgg.bake_animation``) lets the
Asset Viewer composite sprite+effect tracks in the ORIGINAL shared
coordinate space instead of centering each independently.

Only subjects that own a baked effect track (``*eff`` anim) and their
sibling clips are patched — that is the full set the composite
feature can ever consume. JSON metadata only; strip pixels and
``strip_sha256`` are untouched. Writes are atomic.

Usage:
    python3 -m tools.assets.patch_src_anchor [--viewer-dir DIR]
        [--catalog DIR] [--dry-run] [--subject KEY]
"""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(
    os.path.dirname(os.path.abspath(__file__)))))

from tools.assets import build_viewer as bv          # noqa: E402
from tools.assets import cgg as cggmod                # noqa: E402
from tools.assets import storage                      # noqa: E402
from tools.assets import subjects as subjmod          # noqa: E402


def _safe_key(key):
    return key.replace(":", "__")


def _baked_json_path(viewer_dir, key, variant, anim):
    return os.path.join(viewer_dir, "baked", _safe_key(key),
                        variant or "main", anim + ".json")


def _manifest_baked(viewer_dir):
    """{(subject_key, variant, anim): clip_json_path} for baked clips."""
    mpath = os.path.join(viewer_dir, "manifest.json")
    with open(mpath, encoding="utf8") as fh:
        manifest = json.load(fh)
    out = {}
    for s in manifest.get("subjects", []):
        key = s.get("key", "")
        for akey, info in (s.get("anims") or {}).items():
            if str(info.get("status", "")) != "baked":
                continue
            if ":" in akey:
                variant, anim = akey.split(":", 1)
            else:
                variant, anim = "main", akey
            j = _baked_json_path(viewer_dir, key, variant, anim)
            if os.path.isfile(j):
                out[(key, variant, anim)] = j
    return out


def _subjects_with_effects(baked):
    """Subject keys owning at least one baked ``*eff`` anim."""
    return {k for (k, _v, a) in baked if a.endswith("eff")}


def _src_min_for(cgg_path, cgs_path):
    cgg_frames = cggmod.parse_cgg(cgg_path)
    cgs_frames = cggmod.parse_cgs(cgs_path, len(cgg_frames))
    min_x, min_y, _, _, _, _, _, _ = cggmod._frame_placements(
        cgg_frames, cgs_frames)
    return {"x": min_x, "y": min_y}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--viewer-dir", default=None)
    ap.add_argument("--catalog", default=None,
                    help="catalog dir (default: restricted local archive)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--subject", default=None,
                    help="only patch this subject key")
    args = ap.parse_args(argv)

    viewer_dir = args.viewer_dir or storage.viewer_dir()
    if not viewer_dir or not os.path.isdir(viewer_dir):
        print("viewer dir unavailable: %s" % viewer_dir, file=sys.stderr)
        return 2

    baked = _manifest_baked(viewer_dir)
    eff_keys = _subjects_with_effects(baked)
    if args.subject:
        eff_keys &= {args.subject}
    targets = {(k, v, a) for (k, v, a) in baked if k in eff_keys}
    print("baked clips total: %d; effect-owner subjects: %d; "
          "clips to patch: %d" % (len(baked), len(eff_keys), len(targets)))

    catalog_dir = args.catalog or subjmod.CATALOG
    if not os.path.isdir(catalog_dir):
        print("catalog unavailable (restricted local archive): %s"
              % catalog_dir, file=sys.stderr)
        return 2
    subjects = {s["key"]: s for s in subjmod.load_subjects(catalog_dir)}

    patched = skipped = missing = errors = 0
    for key in sorted(eff_keys):
        s = subjects.get(key)
        if s is None:
            print("  !! subject not in catalog: %s" % key)
            errors += 1
            continue
        clips = [(v, a) for (k, v, a) in targets if k == key]
        # group clips by variant for one discover_anims call each
        by_variant = {}
        for v, a in clips:
            by_variant.setdefault(v, []).append(a)
        for variant, anims in sorted(by_variant.items()):
            disc = bv.discover_anims(s, None if variant == "main"
                                     else variant)
            cgg_cache = {}
            for anim in anims:
                jpath = _baked_json_path(viewer_dir, key, variant, anim)
                info = disc.get(anim) or {}
                cgg_p, cgs_p = info.get("cgg"), info.get("cgs")
                if not cgg_p or not cgs_p \
                        or not os.path.isfile(cgg_p) \
                        or not os.path.isfile(cgs_p):
                    print("  -- no source for %s:%s:%s" % (key, variant,
                                                           anim))
                    missing += 1
                    continue
                vk = (cgg_p, cgs_p)
                if vk not in cgg_cache:
                    try:
                        cgg_cache[vk] = _src_min_for(cgg_p, cgs_p)
                    except Exception as exc:  # noqa: BLE001
                        cgg_cache[vk] = exc
                res = cgg_cache[vk]
                if isinstance(res, Exception):
                    print("  !! parse failed %s:%s:%s: %s"
                          % (key, variant, anim, res))
                    errors += 1
                    continue
                with open(jpath, encoding="utf8") as fh:
                    meta = json.load(fh)
                if meta.get("src_min") == res:
                    skipped += 1
                    continue
                meta["src_min"] = res
                if args.dry_run:
                    patched += 1
                    continue
                tmp = jpath + ".tmp"
                with open(tmp, "w", encoding="utf8") as fh:
                    json.dump(meta, fh)
                os.replace(tmp, jpath)
                patched += 1
    print("patched=%d unchanged=%d missing_source=%d errors=%d%s"
          % (patched, skipped, missing, errors,
             " (dry-run)" if args.dry_run else ""))
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
