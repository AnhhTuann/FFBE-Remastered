"""V2.12A.2 — all-animation structural audit.

Scans every subject/variant animation slot in the viewer catalog and
classifies each CGS timing file WITHOUT baking:

  - row count (single-frame = valid static pose, NOT a defect)
  - parse errors (malformed rows, out-of-range cgg_frame, bad delay)
  - missing cgg/cgs/sheet (source availability)
  - CGG referenced-frame part stats for USED frames only
    (part count, blend_mode!=0, rotate!=0, next_type flips, opacity<100)

Output: JSON report (local-only) with per-anim-name aggregates and a
per-subject anomaly list. Structural validation only — it does NOT
assert visual correctness.

Usage:
  python3 -m tools.assets.anim_audit [--report PATH] [--limit N]
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import sys

sys.path.insert(0, os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..")))

from tools.assets import build_viewer as bv  # noqa: E402
from tools.assets import cgg as cggmod  # noqa: E402
from tools.assets import subjects as subjmod  # noqa: E402


def _cgs_stats(path, cgg_frame_count=None):
    """Return (rows, error, used_cgg_frames) for one CGS file."""
    try:
        frames = cggmod.parse_cgs(path, cgg_frame_count)
    except cggmod.AssetFormatError as exc:
        return 0, str(exc)[:200], set()
    return len(frames), None, {f["cgg_frame"] for f in frames}


def audit_subject(subject, variant):
    """Audit one subject variant; returns list of per-anim dicts."""
    varg = None if variant == "main" else variant
    try:
        discovered = bv.discover_anims(subject, varg)
    except Exception as exc:
        return [{"anim": "__scan_error__", "status": "scan_error",
                 "error": str(exc)[:200]}]
    cgg_path = subjmod.frame_data_path(subject, varg)
    cgg_frames = None
    cgg_error = None
    if cgg_path and os.path.isfile(cgg_path):
        try:
            cgg_frames = cggmod.parse_cgg(cgg_path)
        except cggmod.AssetFormatError as exc:
            cgg_error = str(exc)[:200]
    out = []
    for name, info in discovered.items():
        rec = {"anim": name, "status": info.get("status")}
        cgs = info.get("cgs")
        if info.get("status") != "ready" or not cgs:
            out.append(rec)
            continue
        if cgg_frames is None:
            rec["status"] = "cgg_parse_error"
            rec["error"] = cgg_error
            out.append(rec)
            continue
        rows, err, used = _cgs_stats(cgs, len(cgg_frames))
        rec["rows"] = rows
        if err:
            rec["status"] = "cgs_parse_error"
            rec["error"] = err
            out.append(rec)
            continue
        rec["static_pose"] = rows == 1
        # part stats over USED cgg frames only
        parts = blends = rots = flips = ops = 0
        for fi in used:
            if fi >= len(cgg_frames):
                continue
            for p in cgg_frames[fi]["parts"]:
                parts += 1
                if p["blend_mode"] == 1:
                    blends += 1
                elif p["blend_mode"] != 0:
                    rec.setdefault("blend_mode_unsupported", 0)
                    rec["blend_mode_unsupported"] += 1
                if p["rotate"] != 0:
                    rots += 1
                if p["next_type"]:
                    flips += 1
                if p["opacity"] < 100:
                    ops += 1
        rec.update({"parts": parts, "blend1_parts": blends,
                    "rotate_parts": rots, "flip_parts": flips,
                    "opacity_parts": ops})
        out.append(rec)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(prog="anim_audit")
    ap.add_argument("--report", default="")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args(argv)

    subjects = bv.all_subjects()
    if args.limit:
        subjects = subjects[:args.limit]

    by_anim = collections.defaultdict(
        lambda: {"slots": 0, "static_pose": 0, "parse_errors": 0,
                 "missing": collections.Counter(),
                 "blend1_parts": 0, "rotate_parts": 0})
    anomalies = []
    total_slots = 0
    for si, s in enumerate(subjects):
        variants = ([vs.get("variant") or "main"
                     for vs in s.get("animation_sets") or []]
                    or ["main"])
        if s.get("kind") == "battlebg":
            variants = []
        for v in variants:
            for rec in audit_subject(s, v):
                total_slots += 1
                name = rec["anim"]
                a = by_anim[name]
                a["slots"] += 1
                st = rec.get("status")
                if st in ("ready", "baked", "stale_cache",
                          "corrupt_cache", "valid_cache"):
                    pass
                elif st in ("missing_cgs", "missing_cgg",
                            "missing_sheet", "no_timing_data",
                            "unsupported_variant", "not_applicable"):
                    a["missing"][st] += 1
                elif st in ("cgs_parse_error", "cgg_parse_error",
                            "scan_error", "invalid_frame_bounds"):
                    a["parse_errors"] += 1
                    anomalies.append({
                        "key": s["key"], "variant": v,
                        "anim": name, "status": st,
                        "error": rec.get("error", "")[:160]})
                if rec.get("static_pose"):
                    a["static_pose"] += 1
                a["blend1_parts"] += rec.get("blend1_parts", 0)
                a["rotate_parts"] += rec.get("rotate_parts", 0)
        if si % 500 == 0:
            print(f"audit {si}/{len(subjects)}", file=sys.stderr)

    report = {
        "subjects": len(subjects),
        "total_anim_slots": total_slots,
        "by_anim": {k: {**v,
                        "missing": dict(v["missing"])}
                    for k, v in sorted(by_anim.items())},
        "anomalies": anomalies[:5000],
        "anomaly_count": len(anomalies),
    }
    out = args.report or os.path.join(
        subjmod.CL, "reports", "v2.12a2", "anim_audit.json")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1)
    print(json.dumps({"report": out, "slots": total_slots,
                      "anims": len(by_anim),
                      "anomalies": len(anomalies)}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
