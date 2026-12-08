#!/usr/bin/env python3
"""V2.11.2 — GIF fallback bake for invalid_frame_bounds slots.

Some units' CGG part rectangles reference atlas regions absent from the
shipped unit_anime PNG (provider CSV/PNG layout mismatch). The same
provider ships pre-rendered per-animation GIFs
(``animated_gifs/unit_<id>_<anim>_opac.gif``) — an alternate lawful
local source representation of the SAME animation.

This tool converts those GIFs into ffbe-strip-2 clips (shared canvas =
GIF logical screen, constant bottom-center pivot, per-frame delay from
GIF durations at 60fps) and marks them honestly:

  meta["source_kind"] = "provider_gif"
  meta["gif_sha256"]   = sha256 of the source GIF
  meta["algo_version"] = 2

They are NOT CGG reconstructions — reports must classify them as
alternate-source clips. Atomic write; existing clips are replaced only
after the new strip validates. Does not rebuild the manifest.

Usage:
  python3 -m tools.assets.gif_fallback_bake \
      --manifest <abs manifest.json> [--viewer-dir <dir>] \
      --slots <json list of {key,variant,anim}> [--dry-run] [--report p]
"""

import argparse
import hashlib
import json
import os
import sys
import time

sys.path.insert(0, os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..")))

from tools.assets import build_viewer as bv  # noqa: E402
from tools.assets import cgg as cggmod  # noqa: E402
from tools.assets import subjects as subjmod  # noqa: E402

GIF_DIR = os.path.join(subjmod.ARCH, "animated_gifs")

# manifest anim name -> GIF anim token (verified against animated_gifs/)
ANIM_TO_GIF = {
    "idle": "1idle", "move": "2move", "atk": "3atk",
    "magic_standby": "magic", "magic_atk": "magicatk",
    "magic": "magic", "standby": "standby", "dead": "dead",
    "dying": "dying", "jump": "jump", "win": "win",
    "win_before": "winbefore", "limit_atk": "limitatk",
    "limit_move": "limitmove", "limit": "limit",
    "limit_atkeff": "limitatkeff", "atkeff": "atkeff",
    "limit_move_before": "limitmovebefore", "escape": "escape",
    "dance": "dance", "brave_shift": "brave", "deadx": "deadx",
    "atk1": "atk1", "atk2": "atk2", "atk3": "atk3",
    "super_limit_atk_before": "super", "magicstandby": "magicstandby",
    "standby_before": "standby", "limit_atk_before": "limitatk",
}


def gif_path_for(subject, anim):
    """Locate the provider GIF for (subject, anim); None if absent."""
    oid = str(subject.get("master_id") or
              (subject.get("identities") or {}).get("GL", ""))
    token = ANIM_TO_GIF.get(anim)
    if not oid or not token:
        return None
    # master_id may be non-numeric for some subjects; GIF names use the
    # numeric original unit id — try identities then master_id digits
    candidates = [oid]
    for v in (subject.get("identities") or {}).values():
        candidates.append(str(v))
    for cand in candidates:
        digits = "".join(ch for ch in cand if ch.isdigit())
        if len(digits) < 6:
            continue
        p = os.path.join(GIF_DIR, f"unit_{digits}_{token}_opac.gif")
        if os.path.isfile(p):
            return p
    return None


def bake_gif_clip(gif_path, stage_dir, anim, out_png, out_json):
    """Convert one GIF to an ffbe-strip-2 clip staged in ``stage_dir``.

    Page strips are written as ``<anim>.png`` (single page) or
    ``<anim>_p<i>.png`` inside ``stage_dir``; the caller atomically moves
    them next to ``out_png``. Returns the meta dict.
    """
    from PIL import Image
    im = Image.open(gif_path)
    n = getattr(im, "n_frames", 1)
    w, h = im.size
    if w <= 0 or h <= 0 or w > 4096 or h > 4096:
        raise cggmod.AssetFormatError(f"bad gif dims {w}x{h}")
    os.makedirs(stage_dir, exist_ok=True)
    stem = os.path.join(stage_dir, anim)
    page_files = []
    frames_meta = []
    x = 0
    cur = None
    delays = []
    for i in range(n):
        im.seek(i)
        fr = im.convert("RGBA")
        d = int(im.info.get("duration", 100) or 100)
        delays.append(max(1, round(d * cggmod.FPS / 1000.0)))
        if x + w > cggmod.MAX_STRIP_WIDTH and x > 0:
            p = f"{stem}_p{len(page_files)}.png"
            cur.save(p + ".tmp", format="PNG")
            os.replace(p + ".tmp", p)
            page_files.append(os.path.basename(p))
            cur = None
            x = 0
        if cur is None:
            cur = Image.new("RGBA", (0, h), (0, 0, 0, 0))
        if cur.width < x + w:
            nw = Image.new("RGBA", (x + w, h), (0, 0, 0, 0))
            nw.alpha_composite(cur, (0, 0))
            cur = nw
        cur.alpha_composite(fr, (x, 0))
        frames_meta.append({
            "x": x, "y": 0, "w": w, "h": h,
            "delay": delays[-1], "page": len(page_files),
            "pivot_x": w // 2 - x, "pivot_y": h,
        })
        x += w
    if cur is not None and cur.width:
        p = f"{stem}_p{len(page_files)}.png"
        cur.save(p + ".tmp", format="PNG")
        os.replace(p + ".tmp", p)
        page_files.append(os.path.basename(p))
    if not page_files:
        raise cggmod.AssetFormatError("gif produced no frames")
    if len(page_files) == 1:
        # single page: publish under the canonical <anim>.png name
        os.replace(os.path.join(stage_dir, page_files[0]),
                   os.path.join(stage_dir, anim + ".png"))
        page_files = [anim + ".png"]
    strip_hash = hashlib.sha256()
    for pf in page_files:
        strip_hash.update(cggmod.sha256_file(
            os.path.join(stage_dir, pf)).encode())
    meta = {
        "format": "ffbe-strip-2",
        "algo_version": cggmod.ALGO_VERSION,
        "source_kind": "provider_gif",
        "gif_sha256": cggmod.sha256_file(gif_path),
        "gif_source": os.path.relpath(gif_path, subjmod.ARCH),
        "fps": cggmod.FPS,
        "frame_count": len(frames_meta),
        "total_duration": sum(delays) / cggmod.FPS,
        "canvas": {"w": w, "h": h},
        "pivot": {"x": w // 2, "y": h},
        "page_files": page_files,
        "frames": frames_meta,
        "provisional_fields": [],
        "note": "baked from provider animated_gifs render — "
                "alternate source, NOT a CGG reconstruction",
    }
    meta["strip_sha256"] = strip_hash.hexdigest()
    with open(out_json + ".tmp", "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    os.replace(out_json + ".tmp", out_json)
    return meta


def main(argv=None):
    ap = argparse.ArgumentParser(prog="gif_fallback_bake")
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--viewer-dir", default="")
    ap.add_argument("--slots", required=True,
                    help="JSON file: list of {key,variant,anim}")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--report", default="")
    args = ap.parse_args(argv)

    with open(args.slots, encoding="utf-8") as fh:
        slots = json.load(fh)
    with open(args.manifest, encoding="utf-8") as fh:
        manifest = json.load(fh)
    subjects = {s["key"]: s for s in manifest.get("subjects", [])}
    viewer_dir = args.viewer_dir or bv.VIEWER_DIR

    results = []
    t0 = time.time()
    for i, slot in enumerate(slots, 1):
        key, variant, anim = slot["key"], slot.get("variant", "main"), \
            slot["anim"]
        rec = {"key": key, "variant": variant, "anim": anim}
        s = subjects.get(key)
        gp = gif_path_for(s, anim) if s else None
        if gp is None:
            rec["status"] = "no_gif"
            results.append(rec)
            continue
        if args.dry_run:
            rec["status"] = "would_bake"
            rec["gif"] = gp
            results.append(rec)
            continue
        out_dir = os.path.join(viewer_dir, "baked",
                               bv._safe_key(key), variant or "main")
        os.makedirs(out_dir, exist_ok=True)
        png_path = os.path.join(out_dir, f"{anim}.png")
        json_path = os.path.join(out_dir, f"{anim}.json")
        tmp_json = json_path + ".tmp"
        stage = os.path.join(out_dir, f".stage_{anim}_{os.getpid()}")
        try:
            meta = bake_gif_clip(gp, stage, anim, png_path, tmp_json)
            # commit: move staged strips into place, json last
            for pf in meta["page_files"]:
                os.replace(os.path.join(stage, pf),
                           os.path.join(out_dir, pf))
            os.replace(tmp_json, json_path)
            import shutil
            shutil.rmtree(stage, ignore_errors=True)
            rec["status"] = "ok"
            rec["frames"] = meta["frame_count"]
            rec["duration"] = round(meta["total_duration"], 3)
        except Exception as exc:  # noqa: BLE001
            rec["status"] = "error"
            rec["error"] = str(exc)[:200]
            import shutil
            shutil.rmtree(stage, ignore_errors=True)
            try:
                os.remove(tmp_json)
            except OSError:
                pass
        results.append(rec)
        print(f"  {i}/{len(slots)} {key} {variant}:{anim} -> "
              f"{rec['status']}", flush=True)

    ok = sum(1 for r in results if r["status"] in ("ok", "would_bake"))
    report = {"generated_at": time.time(), "slots": len(slots),
              "ok": ok, "elapsed_sec": round(time.time() - t0, 1),
              "results": results}
    out = args.report or os.path.join(viewer_dir,
                                      "gif_fallback_report.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1, ensure_ascii=False)
    print(json.dumps({k: report[k] for k in ("slots", "ok",
                                             "elapsed_sec")}, indent=1))
    print("no_gif:", [r["key"] + ":" + r["anim"] for r in results
                       if r["status"] == "no_gif"])
    print(f"report: {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
