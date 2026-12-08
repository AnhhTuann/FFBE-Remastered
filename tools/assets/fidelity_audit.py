#!/usr/bin/env python3
"""V2.11.2 — Full-catalog animation fidelity diagnostic.

Inspects EVERY baked clip referenced by the viewer manifest — not a
sample — and emits a machine-readable per-clip report plus a grouped
summary. Read-only: never rebakes, never modifies cache or manifest.

Per clip it checks (JSON metadata level):
  - frame count / delays / total duration consistency
  - page references and cell rectangles inside page bounds
  - legacy strip-1 vs strip-2 / algo_version presence
  - extreme canvas / cell sizes

Per frame it measures (PNG alpha analysis, pages decoded once each):
  - opaque-pixel coverage (fraction of cell area with alpha > 0)
  - fully transparent frames
  - consecutive invisible runs (frames + 60fps ticks)
  - visible->invisible->visible transitions
  - opaque-bbox center movement between consecutive visible frames
  - runs of identical frame metrics (possible duplicate frames)

Diagnostics are SIGNALS, not verdicts: intentional invisible frames
(e.g. opacity-0 CGG parts, effect-layer handoffs) are reported with
their evidence and classified, not auto-condemned.

Usage:
  python3 -m tools.assets.fidelity_audit \
      --manifest <abs manifest.json> --out <report dir> [--workers N]

Outputs (local-only, may contain restricted-asset diagnostics):
  <out>/fidelity_clips.jsonl   one record per inspected clip
  <out>/fidelity_summary.json  grouped counts + flag histogram
"""

import argparse
import json
import os
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..")))

FPS = 60.0
# a frame is "invisible" when opaque coverage is below this fraction;
# 1x1 placeholder cells always qualify
INVISIBLE_COVERAGE = 0.0005
# consecutive identical-metric frames at/above this run length are
# flagged as suspected duplicates (idle holds are usually shorter or
# have varying delays, which we record separately)
DUP_RUN_FLAG = 4
# normalized center movement is ALWAYS recorded; the flag threshold is
# deliberately high — dash/lunge Limit Burst animations legitimately
# move the sprite several cell-widths per frame, so only extreme
# teleports are flagged as suspects
JUMP_FLAG_RATIO = 1.0
# invisible run flag thresholds (ticks at 60fps)
LONG_INVISIBLE_TICKS = 90       # >=1.5 s of invisible frames mid-clip
TRAILING_INVISIBLE_TICKS = 30   # clip ends invisible


def _frame_metrics(cell):
    """Alpha coverage + opaque bbox for one strip cell (PIL image)."""
    w, h = cell.size
    if w <= 0 or h <= 0:
        return {"coverage": 0.0, "opaque": 0, "bbox": None}
    alpha = cell.getchannel("A")
    hist = alpha.histogram()
    opaque = sum(hist[1:])
    coverage = opaque / float(w * h)
    bbox = alpha.getbbox()
    return {"coverage": round(coverage, 5), "opaque": opaque,
            "bbox": bbox}


def _clip_dir(json_path):
    return os.path.dirname(json_path)


def inspect_clip(subject, anim_key, info):
    """Return the diagnostic record for one baked clip."""
    from PIL import Image

    rec = {
        "key": subject.get("key", "?"),
        "kind": subject.get("kind", "?"),
        "name": subject.get("name", ""),
        "regions": subject.get("regions", []),
        "anim": anim_key,
        "variant": anim_key.split(":", 1)[0] if ":" in anim_key else "",
        "anim_name": anim_key.split(":", 1)[-1],
        "status": "error",
        "flags": [],
        "notes": [],
    }
    js = info.get("json", "")
    if not js or not os.path.isfile(js):
        rec["notes"].append("json missing")
        return rec
    try:
        with open(js, "r", encoding="utf-8") as fh:
            meta = json.load(fh)
    except Exception as exc:  # noqa: BLE001 - report, don't crash batch
        rec["notes"].append(f"json parse error: {exc}")
        return rec

    fmt = str(meta.get("format", ""))
    frames = meta.get("frames") or []
    rec.update({
        "format": fmt,
        "algo_version": meta.get("algo_version"),
        "frame_count_meta": meta.get("frame_count"),
        "frames_len": len(frames),
        "total_duration": meta.get("total_duration"),
        "canvas": meta.get("canvas"),
        "pivot": meta.get("pivot"),
        "page_files": meta.get("page_files"),
        "sheet_pages": meta.get("sheet_pages"),
        "provisional_fields": meta.get("provisional_fields", []),
    })
    if fmt == "ffbe-strip-1" or (
            fmt != "ffbe-strip-2" and not meta.get("algo_version")):
        rec["flags"].append("legacy_format_strip1")
    if meta.get("algo_version") is None and fmt == "ffbe-strip-2":
        rec["flags"].append("missing_algo_version")

    # ---- JSON-level consistency -------------------------------------
    delays = [int(f.get("delay", 0)) for f in frames]
    if any(d <= 0 for d in delays):
        rec["flags"].append("nonpositive_delay")
    if meta.get("frame_count") is not None and \
            int(meta["frame_count"]) != len(frames):
        rec["flags"].append("frame_count_mismatch")
    total_ticks = sum(delays)
    rec["total_ticks"] = total_ticks
    rec["max_delay"] = max(delays) if delays else 0
    if rec["max_delay"] and rec["max_delay"] >= 120:
        rec["flags"].append("long_single_frame_hold")

    cdir = _clip_dir(js)
    page_files = meta.get("page_files") or []
    if fmt == "ffbe-strip-2" or page_files:
        # strip-2: frames carry "page" index into page_files
        page_paths = [os.path.join(cdir, str(pf)) for pf in page_files]
        single_png = None
    else:
        page_paths = [str(info.get("png") or "")]
        single_png = page_paths[0]

    # validate page files exist
    for p in page_paths:
        if not p or not os.path.isfile(p):
            rec["flags"].append("missing_page_file")
            rec["notes"].append(f"missing page: {p}")
            rec["status"] = "error"
            return rec

    # group frame indices by page for decode-once analysis
    by_page = defaultdict(list)
    for i, f in enumerate(frames):
        pg = int(f.get("page", 0)) if fmt == "ffbe-strip-2" or page_files \
            else 0
        by_page[pg].append(i)

    page_dims = {}
    metrics = [None] * len(frames)
    try:
        for pg, idxs in by_page.items():
            if pg >= len(page_paths):
                rec["flags"].append("bad_page_index")
                continue
            path = page_paths[pg]
            with Image.open(path) as im:
                im = im.convert("RGBA")
                page_dims[pg] = im.size
                for i in idxs:
                    f = frames[i]
                    x, y = int(f.get("x", 0)), int(f.get("y", 0))
                    w, h = int(f.get("w", 0)), int(f.get("h", 0))
                    if x < 0 or y < 0 or x + w > im.width or \
                            y + h > im.height:
                        rec["flags"].append("cell_out_of_bounds")
                        metrics[i] = {"coverage": -1.0, "opaque": 0,
                                      "bbox": None, "bad": True}
                        continue
                    cell = im.crop((x, y, x + w, y + h))
                    metrics[i] = _frame_metrics(cell)
    except Exception as exc:  # noqa: BLE001
        rec["flags"].append("decode_error")
        rec["notes"].append(f"png decode error: {exc}")
        rec["status"] = "error"
        return rec

    rec["page_dims"] = {str(k): list(v) for k, v in page_dims.items()}
    rec["status"] = "ok"

    # ---- per-frame aggregation --------------------------------------
    n = len(frames)
    invisible = [i for i, m in enumerate(metrics)
                 if m and m["coverage"] <= INVISIBLE_COVERAGE]
    rec["invisible_frames"] = len(invisible)
    rec["invisible_ticks"] = sum(delays[i] for i in invisible)

    # runs of consecutive invisible frames
    runs = []
    i = 0
    while i < n:
        if i in set(invisible):
            j = i
            while j + 1 < n and (j + 1) in set(invisible):
                j += 1
            runs.append((i, j, sum(delays[i:j + 1])))
            i = j + 1
        else:
            i += 1
    rec["invisible_runs"] = [
        {"start": a, "end": b, "frames": b - a + 1, "ticks": t}
        for a, b, t in runs]

    if invisible:
        rec["flags"].append("has_invisible_frames")
        if len(invisible) == n:
            rec["flags"].append("fully_invisible_animation")
        if runs and runs[0][0] == 0 and len(runs) == 1 and \
                runs[0][1] == n - 1:
            pass  # fully invisible already flagged
        elif runs:
            # leading / trailing / middle classification
            first_vis = next((i for i in range(n)
                              if i not in set(invisible)), None)
            last_vis = next((i for i in range(n - 1, -1, -1)
                             if i not in set(invisible)), None)
            if first_vis is not None and runs[0][0] == 0:
                rec["flags"].append("leading_invisible")
            if last_vis is not None and runs[-1][1] == n - 1:
                rec["flags"].append("trailing_invisible")
                if runs[-1][2] >= TRAILING_INVISIBLE_TICKS:
                    rec["flags"].append("long_trailing_invisible")
            for a, b, t in runs:
                if a > 0 and b < n - 1 and t >= LONG_INVISIBLE_TICKS:
                    rec["flags"].append("long_mid_invisible_run")
                    break
            if first_vis is not None and last_vis is not None and \
                    any(a > first_vis and b < last_vis
                        for a, b, _ in runs):
                rec["flags"].append("visible_invisible_visible")

    # 1x1 / degenerate cells
    tiny = [i for i, f in enumerate(frames)
            if int(f.get("w", 0)) * int(f.get("h", 0)) <= 4]
    if tiny:
        rec["flags"].append("degenerate_cell")
        rec["tiny_cells"] = len(tiny)

    # identical consecutive frame metrics (suspected duplicates)
    dup_runs = []
    i = 0
    inv_set = set(invisible)
    while i < n:
        m0 = metrics[i]
        if m0 is None or i in inv_set:
            i += 1
            continue
        j = i
        while j + 1 < n and (j + 1) not in inv_set and \
                metrics[j + 1] is not None and \
                metrics[j + 1].get("bbox") == m0.get("bbox") and \
                metrics[j + 1].get("coverage") == m0.get("coverage") and \
                frames[j + 1].get("w") == frames[i].get("w") and \
                frames[j + 1].get("h") == frames[i].get("h"):
            j += 1
        if j - i + 1 >= DUP_RUN_FLAG:
            dup_runs.append((i, j))
        i = j + 1
    if dup_runs:
        rec["flags"].append("suspect_duplicate_frames")
        rec["dup_runs"] = [{"start": a, "end": b, "frames": b - a + 1}
                           for a, b in dup_runs]

    # bbox center movement between consecutive visible frames.
    # strip-2: every cell is the SAME union-crop of the shared canvas,
    # so the opaque bbox position inside the cell is directly
    # comparable across frames. The stable scene anchor is the meta
    # pivot (constant, cell-relative) — NOT the per-frame pivot_x
    # field, which is pivot minus the strip-pack offset and would
    # inject packing position as a fake jump.
    # strip-1 crops each frame to its own opaque bbox -> absolute
    # position is meaningless; skip the jump metric there.
    meta_pivot = meta.get("pivot") or {}
    has_pivot = bool(meta_pivot) and "x" in meta_pivot
    centers = []
    if has_pivot:
        pvx = float(meta_pivot["x"])
        pvy = float(meta_pivot["y"])
        for i, f in enumerate(frames):
            if i in inv_set or metrics[i] is None or \
                    metrics[i].get("bbox") is None:
                centers.append(None)
                continue
            w, h = int(f["w"]), int(f["h"])
            bx, by, bw, bh = metrics[i]["bbox"]
            centers.append((bx + bw / 2.0 - pvx, by + bh / 2.0 - pvy,
                            max(w, h)))
    else:
        rec["notes"].append("no pivot metadata: position jump "
                            "metric not applicable (legacy format)")
    max_jump = 0.0
    prev = None
    for c in centers:
        if c is None:
            prev = None
            continue
        if prev is not None:
            d = ((c[0] - prev[0]) ** 2 + (c[1] - prev[1]) ** 2) ** 0.5
            denom = max(c[2], prev[2], 1.0)
            max_jump = max(max_jump, d / denom)
        prev = c
    rec["max_bbox_jump_ratio"] = round(max_jump, 3)
    if has_pivot and max_jump >= JUMP_FLAG_RATIO and n > 2:
        rec["flags"].append("suspect_bbox_jump")

    # extreme sizes
    for pg, (pw, ph) in page_dims.items():
        if pw > 8192 or ph > 8192:
            rec["flags"].append("extreme_page_size")
    if fmt == "ffbe-strip-2" and meta.get("canvas"):
        cw, ch = meta["canvas"].get("w", 0), meta["canvas"].get("h", 0)
        if cw > 4096 or ch > 4096:
            rec["flags"].append("extreme_canvas")

    rec["coverage_min"] = min(
        (m["coverage"] for m in metrics if m), default=0.0)
    rec["coverage_max"] = max(
        (m["coverage"] for m in metrics if m), default=0.0)
    return rec


def _worker(task):
    subject, anim_key, info = task
    try:
        return inspect_clip(subject, anim_key, info)
    except Exception as exc:  # noqa: BLE001 - one bad clip must not
        rec = {                    # kill the whole catalog audit
            "key": subject.get("key", "?"), "anim": anim_key,
            "status": "error",
            "flags": ["audit_exception"],
            "notes": [str(exc)[:300]],
        }
        return rec


def collect_tasks(manifest):
    """Yield (subject, anim_key, info) for every baked clip."""
    for s in manifest.get("subjects", []):
        anims = s.get("anims", {}) or {}
        for akey, info in anims.items():
            if str(info.get("status", "")) == "baked":
                yield s, str(akey), info


def summarize(records):
    flag_counts = Counter()
    by_kind = defaultdict(Counter)
    by_anim = defaultdict(Counter)
    by_format = Counter()
    status_counts = Counter()
    for r in records:
        status_counts[r.get("status", "?")] += 1
        by_format[r.get("format", "?")] += 1
        for fl in r.get("flags", []):
            flag_counts[fl] += 1
            by_kind[r.get("kind", "?")][fl] += 1
            by_anim[r.get("anim_name", "?")][fl] += 1
    return {
        "clips_inspected": len(records),
        "status": dict(status_counts),
        "formats": dict(by_format),
        "flag_counts": dict(flag_counts.most_common()),
        "by_kind": {k: dict(v) for k, v in by_kind.items()},
        "by_anim": {k: dict(v) for k, v in
                    sorted(by_anim.items())},
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--out", required=True,
                    help="local report directory (created)")
    ap.add_argument("--workers", type=int, default=1,
                    help="parallel workers (default 1; use >1 for full "
                         "catalog on fast storage)")
    ap.add_argument("--limit", type=int, default=0,
                    help="inspect at most N clips (0 = all)")
    args = ap.parse_args()

    with open(args.manifest, "r", encoding="utf-8") as fh:
        manifest = json.load(fh)
    tasks = list(collect_tasks(manifest))
    if args.limit:
        tasks = tasks[:args.limit]
    print(f"clips to inspect: {len(tasks)}", flush=True)

    os.makedirs(args.out, exist_ok=True)
    jsonl_path = os.path.join(args.out, "fidelity_clips.jsonl")
    summary_path = os.path.join(args.out, "fidelity_summary.json")

    records = []
    done = 0
    if args.workers > 1:
        import multiprocessing as mp
        with mp.Pool(args.workers) as pool:
            for rec in pool.imap_unordered(
                    _worker, tasks, chunksize=32):
                records.append(rec)
                done += 1
                if done % 2000 == 0:
                    print(f"  {done}/{len(tasks)}", flush=True)
    else:
        for t in tasks:
            records.append(_worker(t))
            done += 1
            if done % 2000 == 0:
                print(f"  {done}/{len(tasks)}", flush=True)

    with open(jsonl_path, "w", encoding="utf-8") as fh:
        for r in records:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")
    summary = summarize(records)
    summary["manifest"] = args.manifest
    summary["workers"] = args.workers
    with open(summary_path, "w", encoding="utf-8") as fh:
        json.dump(summary, fh, indent=1, ensure_ascii=False)
    print(json.dumps({k: summary[k] for k in
                      ("clips_inspected", "status", "formats")},
                     indent=1))
    print("flags:", json.dumps(summary["flag_counts"], indent=1))
    print(f"wrote {jsonl_path}\nwrote {summary_path}")


if __name__ == "__main__":
    main()
