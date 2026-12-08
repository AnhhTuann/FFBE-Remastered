#!/usr/bin/env python3
"""V2.11.2 — Selective rebake of legacy ffbe-strip-1 clips.

strip-1 clips were baked by the pre-V2.11 pipeline: fixed 1024px canvas,
per-frame opaque-bbox cropping (pivot/anchor drift), no rotation, single
page, no algo_version marker. They are structurally valid but
algorithmically stale — this tool rebakes exactly those clips with the
current algo_version=2 pipeline.

Safety:
  - bake_anim commits atomically; a failed rebake keeps the old strip-1.
  - Only clips whose manifest entry is status=="baked" AND
    format=="ffbe-strip-1" (or missing algo_version) are touched.
  - Read-only on sources; writes only into viewer_dir/baked.
  - Does NOT rebuild the manifest — run build_viewer manifest after.

Usage:
  python3 -m tools.assets.rebake_legacy \
      --manifest <abs manifest.json> [--viewer-dir <dir>] \
      [--report <path.json>] [--dry-run] [--limit N]
"""

import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..")))

from tools.assets import build_viewer as bv  # noqa: E402


def is_legacy(info):
    fmt = str(info.get("format", ""))
    return fmt == "ffbe-strip-1" or (
        fmt != "ffbe-strip-2" and "://" not in fmt)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="rebake_legacy")
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--viewer-dir", default="")
    ap.add_argument("--report", default="")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args(argv)

    with open(args.manifest, encoding="utf-8") as fh:
        manifest = json.load(fh)

    # collect legacy baked clips: (subject_key, variant, anim_name, info)
    targets = []
    for s in manifest.get("subjects", []):
        for akey, info in (s.get("anims") or {}).items():
            if str(info.get("status", "")) != "baked":
                continue
            if not is_legacy(info):
                continue
            if ":" not in akey:
                continue
            variant, anim = akey.split(":", 1)
            targets.append((s["key"], variant, anim))
    if args.limit:
        targets = targets[:args.limit]
    print(f"legacy strip-1 clips to rebake: {len(targets)}", flush=True)
    if args.dry_run:
        for t in targets[:20]:
            print("  ", t)
        return 0

    viewer_dir = args.viewer_dir or bv.VIEWER_DIR
    subjects = {s["key"]: s for s in bv.all_subjects()}

    results = []
    t0 = time.time()
    for i, (key, variant, anim) in enumerate(targets, 1):
        subject = subjects.get(key)
        if subject is None:
            results.append({"key": key, "variant": variant,
                            "anim": anim, "status": "error",
                            "error": "subject not in catalog"})
            continue
        job = bv._bake_one(subject, variant, anim, viewer_dir)
        job["key"] = key
        results.append(job)
        if i % 50 == 0 or job.get("status") != "ok":
            print(f"  {i}/{len(targets)} {key} {variant}:{anim} "
                  f"-> {job.get('status')} "
                  f"{job.get('error_message') or ''}"[:160], flush=True)

    ok = sum(1 for r in results if r.get("status") == "ok")
    failed = [r for r in results if r.get("status") != "ok"]
    report = {
        "generated_at": time.time(),
        "targets": len(targets),
        "rebaked_ok": ok,
        "kept_legacy_or_failed": len(failed),
        "elapsed_sec": round(time.time() - t0, 1),
        "failures": failed,
        "results": results,
    }
    out = args.report or os.path.join(
        viewer_dir, "rebake_legacy_report.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1, ensure_ascii=False)
    print(json.dumps({k: report[k] for k in
                      ("targets", "rebaked_ok",
                       "kept_legacy_or_failed", "elapsed_sec")},
                     indent=1))
    print(f"report: {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
