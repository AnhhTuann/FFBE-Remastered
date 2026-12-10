#!/usr/bin/env python3
"""Render sprite+effect composite previews from baked viewer clips.

V2.11.2 fidelity diagnostics: reproduces the Asset Viewer's composite
math OUTSIDE Godot so sprite-only / effect-only / composite outputs can
be inspected frame-by-frame without launching the GUI.

Coordinate model (matches game/dev/asset_viewer/asset_viewer.gd):
    frame-local px -> shared source coords via
        orig = union_origin + src_min - 8   (per clip)
    sprite drawn letterboxed at scale s; effect drawn at the SAME
    scale with top-left offset
        pos = sprite_tl + (Ue+me - Us-ms) * s
    where U = union_bounds origin, m = src_min.

When either clip lacks src_min the tool falls back to the legacy
centered approximation and says so.

Outputs (all local-only, restricted-derived — never commit):
    <out>/frames/f_XXXX.png   per-sample composite frames
    <out>/sprite_only.png / effect_only.png / composite.png
        representative mid-animation samples
    <out>/contact_sheet.png   timeline grid (sprite|effect|composite)
    <out>/composite.gif       optional animation

Usage:
    python3 -m tools.assets.composite_preview \
        --viewer-dir DIR --subject unitform:100044837 \
        --anim main:limit_atk --out DIR [--samples N] [--gif]
"""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(
    os.path.dirname(os.path.abspath(__file__)))))

from PIL import Image, ImageDraw                          # noqa: E402

FPS_DEFAULT = 12.0  # baked clips store delays in 1/12s ticks? see meta fps


def _safe_key(key):
    return key.replace(":", "__")


def _clip_paths(viewer_dir, subject, anim_key):
    """anim_key like 'main:limit_atk' or 'limit_atk'."""
    variant, _, anim = anim_key.partition(":")
    if not anim:
        variant, anim = "main", variant
    base = os.path.join(viewer_dir, "baked", _safe_key(subject),
                        variant)
    return (os.path.join(base, anim + ".json"),
            os.path.join(base, anim + ".png"))


def _load_clip(json_path):
    with open(json_path, encoding="utf8") as fh:
        meta = json.load(fh)
    # page textures live next to the json; page_files names may point
    # at <anim>.png or <anim>_pN.png
    jdir = os.path.dirname(json_path)
    pages = []
    for pf in meta.get("page_files", []):
        pages.append(Image.open(os.path.join(jdir, pf)).convert("RGBA"))
    return meta, pages


def _frame_at(meta, t):
    """Frame index active at time t (seconds), looping."""
    fps = float(meta.get("fps", FPS_DEFAULT))
    delays = [f["delay"] for f in meta["frames"]]
    total = sum(delays) / fps
    if total <= 0:
        return 0
    t = t % total
    acc = 0.0
    for i, d in enumerate(delays):
        acc += d / fps
        if t < acc:
            return i
    return len(delays) - 1


def _frame_img(meta, pages, i):
    fr = meta["frames"][i]
    pg = int(fr.get("page", 0))
    return pages[pg].crop((fr["x"], fr["y"],
                           fr["x"] + fr["w"], fr["y"] + fr["h"]))


def _src_origin(meta):
    u = meta.get("union_bounds", {})
    m = meta.get("src_min")
    if m is None:
        return None
    return (u.get("x", 0) + m["x"], u.get("y", 0) + m["y"])


def render(viewer_dir, subject, sprite_anim, eff_anim, out_dir,
           samples=16, gif=False, legacy=False):
    sj, _sp = _clip_paths(viewer_dir, subject, sprite_anim)
    ej, _ep = _clip_paths(viewer_dir, subject, eff_anim)
    smeta, spages = _load_clip(sj)
    emeta, epages = _load_clip(ej)
    aligned = (not legacy
               and _src_origin(smeta) is not None
               and _src_origin(emeta) is not None)

    # output canvas: fit sprite into ~512px tall, wide enough for the
    # effect's source-space extent on both sides
    s_w = smeta["frames"][0]["w"]
    s_h = smeta["frames"][0]["h"]
    e_w = emeta["frames"][0]["w"]
    e_h = emeta["frames"][0]["h"]
    target_h = 512
    scale = target_h / s_h
    # source-space extents relative to sprite frame origin
    su = _src_origin(smeta)
    eu = _src_origin(emeta)
    if aligned:
        # effect frame-local px -> source offset vs sprite frame-local
        dx = (eu[0] - su[0]) if eu and su else 0.0
        dy = (eu[1] - su[1]) if eu and su else 0.0
        # canvas must cover sprite + effect extents in source space
        # (approx: use union+frame sizes at source scale = clip scale)
        min_x = min(0.0, dx)
        min_y = min(0.0, dy)
        max_x = max(float(s_w), dx + e_w)
        max_y = max(float(s_h), dy + e_h)
    else:
        min_x = min_y = 0.0
        max_x = max(float(s_w), float(e_w))
        max_y = max(float(s_h), float(e_h))
    cw = int((max_x - min_x) * scale) + 8
    ch = int((max_y - min_y) * scale) + 8

    os.makedirs(os.path.join(out_dir, "frames"), exist_ok=True)

    s_dur = sum(f["delay"] for f in smeta["frames"]) / smeta["fps"]
    e_dur = sum(f["delay"] for f in emeta["frames"]) / emeta["fps"]
    dur = max(s_dur, e_dur)

    def composite_at(t, mode):
        """mode: 'sprite' | 'effect' | 'composite'."""
        canvas = Image.new("RGBA", (cw, ch), (30, 30, 40, 255))
        if mode in ("sprite", "composite"):
            si = _frame_at(smeta, t)
            simg = _frame_img(smeta, spages, si)
            # sprite frame-local (0,0) -> canvas offset (-min_x,-min_y)*s
            ox = int((-min_x) * scale)
            oy = int((-min_y) * scale)
            tmp = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
            tmp.alpha_composite(simg.resize(
                (max(1, int(s_w * scale)),
                 max(1, int(s_h * scale))),
                Image.NEAREST), (ox, oy))
            canvas.alpha_composite(tmp)
        if mode in ("effect", "composite"):
            ei = _frame_at(emeta, t)
            eimg = _frame_img(emeta, epages, ei)
            if aligned:
                # effect frame-local px maps to source coords offset by
                # (eu - su) relative to sprite frame-local origin
                ex = int((dx - min_x) * scale)
                ey = int((dy - min_y) * scale)
                es = scale
            else:
                # legacy approx (matches viewer fallback): fit the
                # whole effect frame into the canvas, centered
                es = min(cw / e_w, ch / e_h)
                ex = int((cw - e_w * es) / 2)
                ey = int((ch - e_h * es) / 2)
            tmp = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
            tmp.alpha_composite(eimg.resize(
                (max(1, int(e_w * es)),
                 max(1, int(e_h * es))),
                Image.NEAREST), (ex, ey))
            canvas.alpha_composite(tmp)
        return canvas

    # representative samples + full frame dumps
    times = [dur * i / max(1, samples - 1) for i in range(samples)]
    sheet_rows = []
    gif_frames = []
    for n, t in enumerate(times):
        comp = composite_at(t, "composite")
        comp.save(os.path.join(out_dir, "frames",
                               "f_%04d.png" % n))
        sheet_rows.append((t, comp))
    # single-mode references at mid time
    tm = dur * 0.5
    for mode in ("sprite", "effect", "composite"):
        composite_at(tm, mode).save(
            os.path.join(out_dir, mode + "_only.png"
                         if mode != "composite" else "composite.png"))
    # contact sheet: rows = samples, cols = sprite|effect|composite.
    # Cells are downscaled to fit a sane sheet size — full-resolution
    # frames are already in frames/.
    labels = ["sprite", "effect", "composite"]
    cell_max_w, cell_max_h = 560, 360
    cell_scale = min(1.0, cell_max_w / cw, cell_max_h / ch)
    cell_w = max(1, int(cw * cell_scale))
    cell_h = max(1, int(ch * cell_scale))
    sheet = Image.new("RGBA",
                      (cell_w * 3 + 24, cell_h * len(times) + 24 *
                       (len(times) + 1)),
                      (20, 20, 26, 255))
    dr = ImageDraw.Draw(sheet)
    y = 24
    for t, _comp in sheet_rows:
        dr.text((4, y + 4), "t=%.2fs" % t, fill=(240, 240, 240, 255))
        x = 24
        for mode in labels:
            img = composite_at(t, mode)
            if cell_scale < 1.0:
                img = img.resize((cell_w, cell_h), Image.NEAREST)
            sheet.alpha_composite(img, (x, y))
            x += cell_w
        y += cell_h
    sheet.save(os.path.join(out_dir, "contact_sheet.png"))
    if gif:
        # ~12fps, capped frames for size
        step = max(1, int(round(smeta["fps"] / 12)))
        acc = 0.0
        idx = 0
        while acc < dur:
            gif_frames.append(composite_at(acc, "composite"))
            acc += step / smeta["fps"]
            idx += 1
            if idx > 600:
                break
        gif_frames[0].save(
            os.path.join(out_dir, "composite.gif"),
            save_all=True, append_images=gif_frames[1:],
            duration=int(1000 * step / smeta["fps"]), loop=0)
    meta_out = {
        "subject": subject,
        "sprite_anim": sprite_anim,
        "effect_anim": eff_anim,
        "source_aligned": aligned,
        "sprite_duration": s_dur,
        "effect_duration": e_dur,
        "canvas": [cw, ch],
        "scale": scale,
    }
    with open(os.path.join(out_dir, "render_meta.json"), "w") as fh:
        json.dump(meta_out, fh, indent=2)
    print("wrote %s (%s, aligned=%s, %.2fs)" % (
        out_dir, "composite" if aligned else "approx-center",
        aligned, dur))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--viewer-dir", required=True)
    ap.add_argument("--subject", required=True)
    ap.add_argument("--anim", default="main:limit_atk",
                    help="sprite anim key, e.g. main:limit_atk")
    ap.add_argument("--eff", default=None,
                    help="effect anim key (default: <anim>eff sibling)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--samples", type=int, default=16)
    ap.add_argument("--gif", action="store_true")
    ap.add_argument("--legacy", action="store_true",
                    help="force the pre-fix centered composite")
    args = ap.parse_args(argv)

    eff = args.eff
    if eff is None:
        variant, _, anim = args.anim.partition(":")
        eff = "%s:%s" % (variant or "main", anim + "eff") \
            if anim else anim + "eff"
    return render(args.viewer_dir, args.subject, args.anim, eff,
                  args.out, args.samples, args.gif, args.legacy)


if __name__ == "__main__":
    sys.exit(main())
