#!/usr/bin/env python3
"""V2.12D.4 scale reference registry.

Measures every baked FFBE animation subject (unitform__* / enemy__*)
from the local clip cache and emits a reproducible scale registry:

  - native sprite dimensions (idle union w/h, canvas, pivot)
  - body/stance bounds vs largest clip bounds (effect-path proxy)
  - source anchor (pivot) and measured foot lift
  - runtime scale profile at the 1920x1080 reference viewport
  - confidence classification

Confidence classes (honest):
  VERIFIED_ORIGINAL — matched against original gameplay footage with
      pixel-level evidence. NONE are assigned by this tool; original
      gameplay scale verification remains an open owner-QA item.
  SOURCE_NATIVE    — measured directly from baked source clips.
  APPROXIMATE      — derived/fallback data (synthetic pack, missing
      measurements, heuristic extents).
  UNKNOWN          — no usable source data.

Output: game/v2/data/scale_registry.json (committed derived data —
measurements only, no copyrighted pixels).

Usage:
  python3 tools/assets/scale_registry.py [--cache-root PATH]
      [--out PATH] [--subjects unitform__100000102 enemy__3080410 ...]
"""

import argparse
import json
import os
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
DEFAULT_OUT = os.path.join(REPO, "game/v2/data/scale_registry.json")

# Mirrors game/v2/battle/presentation/battle_presenter.gd constants —
# keep in sync (runtime profile only; the registry never overrides
# per-subject runtime scale by itself).
REF_VIEW_W = 1920.0
REF_VIEW_H = 1080.0
UNIT_H_FRAC = 0.42
REF_SRC_H = 71.0
BASE_PX_PER_SRC = REF_VIEW_H * UNIT_H_FRAC / REF_SRC_H  # 6.389

IDLE_CANDIDATES = ["idle", "standby", "ready"]


def _clip_meta(clip_dir, clip):
    jp = os.path.join(clip_dir, clip + ".json")
    if not os.path.isfile(jp):
        return None
    try:
        with open(jp, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None


def _reference_clip(clip_dir, clips):
    for cand in IDLE_CANDIDATES:
        if _clip_meta(clip_dir, cand) is not None:
            return cand
    return clips[0] if clips else ""


def _measure_foot_lift(clip_dir, clip, meta):
    """Median transparent rows under the lowest opaque pixel, in
    source px — same algorithm as V2BattleAssets._measure_foot_lift."""
    frames = meta.get("frames", [])
    if not frames:
        return -1.0
    pfiles = meta.get("page_files") or [clip + ".png"]
    jdir = clip_dir
    pages = {}
    lifts = []
    try:
        from PIL import Image
    except ImportError:
        return -1.0
    for fr in frames:
        if fr.get("empty"):
            continue
        pg = int(fr.get("page", 0))
        if pg not in pages:
            pf = pfiles[pg] if pg < len(pfiles) else ""
            path = os.path.join(jdir, pf)
            try:
                pages[pg] = Image.open(path).convert("RGBA") \
                    if os.path.isfile(path) else None
            except Exception:
                pages[pg] = None
        img = pages.get(pg)
        if img is None:
            continue
        x0, y0 = int(fr.get("x", 0)), int(fr.get("y", 0))
        w, h = int(fr.get("w", 0)), int(fr.get("h", 0))
        if w <= 0 or h <= 0:
            continue
        lowest = -1
        for yy in range(h - 1, -1, -1):
            for xx in range(w):
                if img.getpixel((x0 + xx, y0 + yy))[3] > 22:
                    lowest = yy
                    break
            if lowest >= 0:
                break
        if lowest >= 0:
            lifts.append(float(h - 1 - lowest))
    if not lifts:
        return -1.0
    lifts.sort()
    return lifts[len(lifts) // 2]


def _scan_subject(subject_dir):
    """Measure one baked subject dir (<kind>__<native>/main)."""
    name = os.path.basename(os.path.dirname(subject_dir))
    kind, _, native = name.partition("__")
    clips = sorted(f[:-5] for f in os.listdir(subject_dir)
                   if f.endswith(".json"))
    if not clips:
        return {
            "subject": name, "kind": kind, "native": native,
            "confidence": "UNKNOWN", "clips": 0,
            "note": "no baked clips",
        }
    ref = _reference_clip(subject_dir, clips)
    meta = _clip_meta(subject_dir, ref) or {}
    union = meta.get("union_bounds", {}) or {}
    canvas = meta.get("canvas", {}) or {}
    pivot = meta.get("pivot", {}) or {}
    frames = meta.get("frames", []) or []
    # largest union across all clips = effect/path bounds proxy
    max_w = max_h = 0.0
    for c in clips:
        m = _clip_meta(subject_dir, c) or {}
        u = m.get("union_bounds", {}) or {}
        max_w = max(max_w, float(u.get("w", 0.0)))
        max_h = max(max_h, float(u.get("h", 0.0)))
    ref_h = float(union.get("h", 0.0))
    foot = _measure_foot_lift(subject_dir, ref, meta) \
        if ref else -1.0
    uw = float(union.get("w", 0.0))
    pw = float(pivot.get("x", uw * 0.5)) if uw > 0 else 0.0
    return {
        "subject": name,
        "kind": kind,
        "native": native,
        "confidence": "SOURCE_NATIVE",
        "reference_clip": ref,
        "clips": len(clips),
        "idle": {
            "union_w": uw, "union_h": ref_h,
            "canvas_w": float(canvas.get("w", 0.0)),
            "canvas_h": float(canvas.get("h", 0.0)),
            "pivot_x": pw,
            "pivot_y": float(pivot.get("y", 0.0)),
            "frames": len(frames),
            "extent_left_src": pw,
            "extent_right_src": max(uw - pw, 0.0),
            "foot_lift_src": foot,
        },
        "max_clip_union": {"w": max_w, "h": max_h},
        "runtime_scale_1080": {
            "px_per_src_base": round(BASE_PX_PER_SRC, 4),
            "idle_screen_h_px": round(ref_h * BASE_PX_PER_SRC, 1),
            "idle_screen_w_px": round(uw * BASE_PX_PER_SRC, 1),
        },
        "original_reference": None,
        "notes": "authored scale unverified against original "
                 "gameplay; SOURCE_NATIVE = measured from baked "
                 "source clips only",
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache-root", default="")
    ap.add_argument("--out", default=DEFAULT_OUT)
    ap.add_argument("--subjects", nargs="*", default=[])
    args = ap.parse_args()

    cache = args.cache_root
    if not cache:
        env = os.environ.get("FFBE_CACHE_ROOT", "")
        if env:
            cache = env
        else:
            import sys as _s
            _s.path.insert(0, os.path.join(REPO, "game", "v2",
                                           "battle", "presentation"))
            # read repo cache_config.json directly (no Godot needed)
            cc = os.path.join(REPO, "cache_config.json")
            if os.path.isfile(cc):
                cache = json.load(open(cc)).get("cache_root", "")
    baked = os.path.join(cache, "viewer", "baked")
    if not os.path.isdir(baked):
        print("baked root not found: %s" % baked, file=sys.stderr)
        return 2

    if args.subjects:
        dirs = [os.path.join(baked, s, "main") for s in args.subjects]
    else:
        dirs = sorted(
            os.path.join(baked, d, "main")
            for d in os.listdir(baked)
            if os.path.isdir(os.path.join(baked, d, "main"))
            and (d.startswith("unitform__") or d.startswith("enemy__")))

    subjects = []
    for d in dirs:
        if os.path.isdir(d):
            subjects.append(_scan_subject(d))

    units = [s for s in subjects if s["kind"] == "unitform"]
    enemies = [s for s in subjects if s["kind"] == "enemy"]
    doc = {
        "schema": "ffbe-scale-registry/1",
        "generated_by": "tools/assets/scale_registry.py",
        "reference_viewport": {"w": REF_VIEW_W, "h": REF_VIEW_H},
        "scale_constants": {
            "unit_h_frac": UNIT_H_FRAC,
            "ref_src_h": REF_SRC_H,
            "base_px_per_src": round(BASE_PX_PER_SRC, 4),
        },
        "confidence_legend": {
            "VERIFIED_ORIGINAL": "matched to original gameplay "
                "evidence — none assigned yet",
            "SOURCE_NATIVE": "measured from baked source clips",
            "APPROXIMATE": "derived/fallback data",
            "UNKNOWN": "no usable source data",
        },
        "summary": {
            "subjects": len(subjects),
            "unitforms": len(units),
            "enemies": len(enemies),
            "verified_original": 0,
            "source_native": sum(1 for s in subjects
                                 if s["confidence"] == "SOURCE_NATIVE"),
        },
        "subjects": subjects,
    }
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=1, sort_keys=True)
    print("wrote %s: %d subjects (%d unitform, %d enemy)"
          % (args.out, len(subjects), len(units), len(enemies)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
