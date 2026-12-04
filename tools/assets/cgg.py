"""CGG/CGS frame-data parsing and sprite reconstruction for FFBE assets.

Format (verified against dsxragnarok/FFBE-sprite-sheet-assembler source):

CGG file (``unit_cgg_<id>.csv`` / ``monster_cgg_<id>.csv`` / ``vc_cgg_<id>.csv``):
    one row per composed frame:
        anchor,count,<count x 11 fields>
    part fields: xPos,yPos,nextType,blendMode,opacity,rotate,
                 imgX,imgY,imgWidth,imgHeight,pageID
    nextType flip bits: 1 = flipX, 2 = flipY, 3 = both.
    Parts are stored bottom-to-top? The reference tool reverses the part
    list before compositing, so file order is top-most first; we preserve
    file order in ``parts`` and let the baker reverse it.

CGS file (``<prefix>_<anim>_cgs_<id>.csv``):
    one row per animation frame:
        cggRowIndex,xOffset,yOffset,delayFrames
    delay is in 60 fps frames (FFBE native timing).

Only metadata and locally baked derived strips are produced. Raw source
files remain immutable.
"""

from __future__ import annotations

import csv
import hashlib
import io
import json
import os
import re

FPS = 60.0
CGG_PART_FIELDS = 11

_CGS_RE = re.compile(
    r"^(?P<prefix>[a-z]+(?:_[a-z]+)*?)"
    r"(?:_(?P<anim>[a-z0-9_]+?))?"
    r"_cgs_(?P<id>\d+)\.csv$", re.IGNORECASE)


class AssetFormatError(ValueError):
    """Raised when a CGG/CGS file cannot be parsed safely."""


def _rows(path):
    with open(path, "r", encoding="utf-8", newline="") as fh:
        for row in csv.reader(fh):
            if row and any(c.strip() for c in row):
                yield row


def parse_cgg(path):
    """Parse a CGG frame table -> list of frame dicts.

    Each frame: {"anchor": int, "parts": [part, ...]} where each part is
    {"x","y","next_type","blend_mode","opacity","rotate","img_x","img_y",
     "img_w","img_h","page"} in file order (first = top-most layer).
    """
    frames = []
    for lineno, row in enumerate(_rows(path), start=1):
        if len(row) < 2:
            continue
        try:
            anchor = int(row[0].strip())
            count = int(row[1].strip())
        except ValueError as exc:
            raise AssetFormatError(
                f"{path}:{lineno}: bad anchor/count") from exc
        rest = [c.strip() for c in row[2:] if c.strip() != ""]
        if count < 0 or len(rest) != count * CGG_PART_FIELDS:
            raise AssetFormatError(
                f"{path}:{lineno}: expected {count * CGG_PART_FIELDS} "
                f"part fields, got {len(rest)}")
        parts = []
        for i in range(count):
            chunk = rest[i * CGG_PART_FIELDS:(i + 1) * CGG_PART_FIELDS]
            try:
                vals = [int(c) for c in chunk]
            except ValueError as exc:
                raise AssetFormatError(
                    f"{path}:{lineno}: non-integer part field") from exc
            (x, y, next_type, blend, opacity, rotate,
             ix, iy, iw, ih, page) = vals
            if iw <= 0 or ih <= 0:
                raise AssetFormatError(
                    f"{path}:{lineno}: non-positive part size {iw}x{ih}")
            parts.append({
                "x": x, "y": y, "next_type": next_type,
                "blend_mode": blend, "opacity": opacity,
                "rotate": rotate, "img_x": ix, "img_y": iy,
                "img_w": iw, "img_h": ih, "page": page,
            })
        frames.append({"anchor": anchor, "parts": parts})
    if not frames:
        raise AssetFormatError(f"{path}: no frames")
    return frames


def parse_cgs(path):
    """Parse an animation timing file -> list of frame dicts.

    Each frame: {"cgg_frame": int, "x": int, "y": int, "delay": int}.
    """
    frames = []
    for lineno, row in enumerate(_rows(path), start=1):
        if len(row) < 4:
            continue
        try:
            frames.append({
                "cgg_frame": int(row[0].strip()),
                "x": int(row[1].strip()),
                "y": int(row[2].strip()),
                "delay": int(row[3].strip()),
            })
        except ValueError as exc:
            raise AssetFormatError(
                f"{path}:{lineno}: bad cgs row") from exc
    if not frames:
        raise AssetFormatError(f"{path}: no frames")
    return frames


def anim_name_from_path(path):
    """Extract animation name from a *_cgs_<id>.csv filename."""
    base = os.path.basename(path)
    m = _CGS_RE.match(base)
    if not m:
        return None
    # "<prefix>_cgs_<id>.csv" carries no anim segment -> implicit idle
    return (m.group("anim") or "idle").lower()


def validate_frame_bounds(frames, sheet_sizes):
    """Check every part rect lies inside its page's sheet.

    sheet_sizes: {page_id: (width, height)}. Returns list of violations.
    """
    violations = []
    for fi, frame in enumerate(frames):
        for pi, part in enumerate(frame["parts"]):
            size = sheet_sizes.get(part["page"])
            if size is None:
                violations.append(
                    {"frame": fi, "part": pi,
                     "error": f"unknown page {part['page']}"})
                continue
            w, h = size
            if (part["img_x"] < 0 or part["img_y"] < 0 or
                    part["img_x"] + part["img_w"] > w or
                    part["img_y"] + part["img_h"] > h):
                violations.append({
                    "frame": fi, "part": pi,
                    "error": (f"rect {part['img_x']},{part['img_y']} "
                              f"{part['img_w']}x{part['img_h']} outside "
                              f"{w}x{h}")})
    return violations


def animation_timing(cgs_frames):
    """Return (frame_count, total_duration_seconds) for parsed cgs frames."""
    total = sum(f["delay"] for f in cgs_frames)
    return len(cgs_frames), total / FPS if total else 0.0


def sha256_file(path, limit=1 << 20):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def bake_animation(cgg_frames, cgs_frames, sheets, out_png, out_json,
                   max_canvas=1024):
    """Composite one animation into a horizontal PNG strip + JSON atlas.

    sheets: {page_id: PIL.Image}. Frames are composited at native pixel
    size, then each is cropped to its opaque bounding box (plus a 1px
    margin is NOT added — bounds are exact) and packed left-to-right.
    Returns a manifest dict; writes out_png and out_json atomically.
    """
    from PIL import Image  # local import: optional dependency

    if not cgs_frames:
        raise AssetFormatError("empty animation")
    cgg_idx_max = max(f["cgg_frame"] for f in cgs_frames)
    if cgg_idx_max >= len(cgg_frames):
        raise AssetFormatError(
            f"cgs references cgg frame {cgg_idx_max} >= {len(cgg_frames)}")

    composed = []
    bounds = []
    for af in cgs_frames:
        cgg = cgg_frames[af["cgg_frame"]]
        # canvas large enough for all part offsets; offsets are relative
        # to the anchor which sits at canvas center per reference tool.
        canvas = Image.new("RGBA", (max_canvas, max_canvas), (0, 0, 0, 0))
        cx, cy = max_canvas // 2, max_canvas // 2
        for part in reversed(cgg["parts"]):  # file order is top-first
            sheet = sheets.get(part["page"])
            if sheet is None:
                raise AssetFormatError(
                    f"missing sheet for page {part['page']}")
            sprite = sheet.crop((part["img_x"], part["img_y"],
                                 part["img_x"] + part["img_w"],
                                 part["img_y"] + part["img_h"]))
            if part["next_type"] & 1:
                sprite = sprite.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            if part["next_type"] & 2:
                sprite = sprite.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            if part["opacity"] < 100:
                alpha = sprite.getchannel("A").point(
                    lambda a: int(a * part["opacity"] / 100))
                sprite.putalpha(alpha)
            px = cx + af["x"] + part["x"]
            py = cy + af["y"] + part["y"]
            # composite via alpha_composite on a temp tile to honour offsets
            tile = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
            tile.alpha_composite(sprite, (px, py))
            canvas.alpha_composite(tile)
        bbox = canvas.getbbox()
        if bbox is None:
            bbox = (cx, cy, cx + 1, cy + 1)  # fully transparent frame
        composed.append(canvas.crop(bbox))
        bounds.append(bbox)

    # pack strip
    heights = [im.height for im in composed]
    strip_h = max(heights)
    strip_w = sum(im.width for im in composed)
    strip = Image.new("RGBA", (strip_w, strip_h), (0, 0, 0, 0))
    x = 0
    frames_meta = []
    for im, af in zip(composed, cgs_frames):
        strip.alpha_composite(im, (x, 0))
        frames_meta.append({
            "x": x, "y": 0, "w": im.width, "h": im.height,
            "delay": af["delay"],
        })
        x += im.width
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    tmp_png = out_png + ".tmp"
    strip.save(tmp_png, format="PNG", optimize=False)
    os.replace(tmp_png, out_png)
    meta = {
        "format": "ffbe-strip-1",
        "fps": FPS,
        "frame_count": len(frames_meta),
        "total_duration": sum(f["delay"] for f in frames_meta) / FPS,
        "frames": frames_meta,
        "source_sha256_cgg": None,  # filled by caller
    }
    tmp_json = out_json + ".tmp"
    with open(tmp_json, "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    os.replace(tmp_json, out_json)
    return meta
