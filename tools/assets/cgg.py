"""CGG/CGS frame-data parsing and sprite reconstruction for FFBE assets.

Format (verified against dsxragnarok/FFBE-sprite-sheet-assembler source):

CGG file (``unit_cgg_<id>.csv`` / ``monster_cgg_<id>.csv`` / ``vc_cgg_<id>.csv``):
    one row per composed frame:
        anchor,count,<count x 11 fields>
    part fields: xPos,yPos,nextType,blendMode,opacity,rotate,
                 imgX,imgY,imgWidth,imgHeight,pageID
    nextType flip bits: 1 = flipX, 2 = flipY, 3 = both.
    Parts are stored top-most first; the baker composites bottom-to-top
    (reversed file order) per the reference tool.

    rotate: PROVISIONAL semantics — treated as centi-degrees
    (rotate/100 = degrees, counter-clockwise in image space). Non-zero
    values are rare; flagged via meta["provisional_fields"].
    blend_mode: 0 = normal alpha. Other values are reported unsupported
    and composited as normal (never silently "enhanced").
    anchor: recorded per frame; used as the pivot reference. Exact pivot
    semantics are not fully evidenced — pivot is preserved as metadata.

CGS file (``<prefix>_<anim>_cgs_<id>.csv``):
    one row per animation frame:
        cggRowIndex,xOffset,yOffset,delayFrames
    delay is in 60 fps frames (FFBE native timing). delay must be > 0.

ALGO_VERSION participates in cache keys: bump when compositing changes.
"""

from __future__ import annotations

import csv
import hashlib
import json
import math
import os
import re

FPS = 60.0
CGG_PART_FIELDS = 11
ALGO_VERSION = 2
MAX_STRIP_WIDTH = 4096       # conservative GPU-safe page width
MAX_CANVAS = 2048            # hard bound on composition canvas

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
            raise AssetFormatError(
                f"{path}:{lineno}: short row (<2 fields)")
        try:
            anchor = int(row[0].strip())
            count = int(row[1].strip())
        except ValueError as exc:
            raise AssetFormatError(
                f"{path}:{lineno}: bad anchor/count") from exc
        if count < 0:
            raise AssetFormatError(f"{path}:{lineno}: negative count")
        rest = [c.strip() for c in row[2:] if c.strip() != ""]
        if len(rest) != count * CGG_PART_FIELDS:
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
            if not (0 <= opacity <= 100):
                raise AssetFormatError(
                    f"{path}:{lineno}: opacity {opacity} out of range")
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


def parse_cgs(path, cgg_frame_count=None):
    """Parse an animation timing file -> list of frame dicts.

    Strict: every non-empty row must have exactly 4 integer fields,
    cgg_frame must be a valid non-negative index (when the CGG frame
    count is known), delay must be > 0.
    """
    frames = []
    for lineno, row in enumerate(_rows(path), start=1):
        row = list(row)
        while row and row[-1].strip() == "":
            row.pop()  # tolerate trailing commas
        if len(row) != 4:
            raise AssetFormatError(
                f"{path}:{lineno}: expected 4 fields, got {len(row)}")
        try:
            fr = {"cgg_frame": int(row[0].strip()),
                  "x": int(row[1].strip()),
                  "y": int(row[2].strip()),
                  "delay": int(row[3].strip())}
        except ValueError as exc:
            raise AssetFormatError(
                f"{path}:{lineno}: bad cgs row") from exc
        if fr["cgg_frame"] < 0:
            raise AssetFormatError(
                f"{path}:{lineno}: negative cgg_frame "
                f"{fr['cgg_frame']}")
        if cgg_frame_count is not None and \
                fr["cgg_frame"] >= cgg_frame_count:
            raise AssetFormatError(
                f"{path}:{lineno}: cgg_frame {fr['cgg_frame']} >= "
                f"{cgg_frame_count}")
        if fr["delay"] <= 0:
            raise AssetFormatError(
                f"{path}:{lineno}: non-positive delay {fr['delay']}")
        frames.append(fr)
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


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _prepare_part(part, sheet, provisional):
    """Crop + flip + opacity + provisional rotation for one part."""
    from PIL import Image
    sprite = sheet.crop((part["img_x"], part["img_y"],
                         part["img_x"] + part["img_w"],
                         part["img_y"] + part["img_h"]))
    if part["next_type"] & 1:
        sprite = sprite.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    if part["next_type"] & 2:
        sprite = sprite.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    if part["rotate"] != 0:
        # PROVISIONAL: rotate = centi-degrees, PIL rotates CCW in image
        # space; sign convention not fully evidenced — recorded in meta.
        angle = -part["rotate"] / 100.0
        sprite = sprite.rotate(angle, resample=Image.Resampling.NEAREST,
                               expand=True)
        provisional.add("rotate")
    if part["opacity"] < 100:
        alpha = sprite.getchannel("A").point(
            lambda a: int(a * part["opacity"] / 100))
        sprite.putalpha(alpha)
    if part["blend_mode"] != 0:
        provisional.add("blend_mode")
    return sprite


def _frame_placements(cgg_frames, cgs_frames):
    """Global pixel bounds of all part placements across the animation.

    Returns (min_x, min_y, max_x, max_y, canvas_w, canvas_h, ox, oy)
    where (ox,oy) is the canvas offset applied so placements land inside.
    """
    min_x = min_y = 1 << 30
    max_x = max_y = -(1 << 30)
    for af in cgs_frames:
        cgg = cgg_frames[af["cgg_frame"]]
        for part in cgg["parts"]:
            px = af["x"] + part["x"]
            py = af["y"] + part["y"]
            if part["rotate"] != 0:
                # rotated sprite may expand; bound by diagonal
                diag = int(math.hypot(part["img_w"], part["img_h"])) + 8
                min_x = min(min_x, px - diag)
                min_y = min(min_y, py - diag)
                max_x = max(max_x, px + diag)
                max_y = max(max_y, py + diag)
            else:
                min_x = min(min_x, px)
                min_y = min(min_y, py)
                max_x = max(max_x, px + part["img_w"])
                max_y = max(max_y, py + part["img_h"])
    w = max_x - min_x
    h = max_y - min_y
    if w <= 0 or h <= 0 or w > MAX_CANVAS or h > MAX_CANVAS:
        raise AssetFormatError(
            f"unsafe canvas bounds {w}x{h} (max {MAX_CANVAS})")
    # anchor at canvas bottom-center-ish: keep consistent ground pivot
    ox = -min_x + 8
    oy = -min_y + 8
    return min_x, min_y, max_x, max_y, w + 16, h + 16, ox, oy


def bake_animation(cgg_frames, cgs_frames, sheets, out_png,
                   out_json, source_hashes=None):
    """Composite one animation into page PNG strips + JSON atlas.

    sheets: {page_id: PIL.Image}. All frames share ONE composition canvas
    (sized to the animation's global bounds) so CGS offsets, anchors and
    per-part positions keep characters aligned — no per-frame re-crop
    drift. The shared canvas is then cropped to the union opaque bbox;
    per-frame pivot (canvas center-bottom) is recorded in metadata.

    Output format "ffbe-strip-2": horizontal pages <= MAX_STRIP_WIDTH,
    JSON records page index + per-frame pivot/bounds. Writes atomically.
    Returns the manifest dict.
    """
    from PIL import Image

    if not cgs_frames:
        raise AssetFormatError("empty animation")
    # strict index validation (negative indices rejected upstream, but
    # double-check bounds here so Python negative indexing can never wrap)
    for i, af in enumerate(cgs_frames):
        if not (0 <= af["cgg_frame"] < len(cgg_frames)):
            raise AssetFormatError(
                f"cgs frame {i}: cgg_frame {af['cgg_frame']} out of "
                f"range [0,{len(cgg_frames)})")
        if af["delay"] <= 0:
            raise AssetFormatError(f"cgs frame {i}: delay <= 0")

    provisional = set()
    _, _, _, _, cw, ch, ox, oy = _frame_placements(cgg_frames, cgs_frames)

    composed = []
    for af in cgs_frames:
        cgg = cgg_frames[af["cgg_frame"]]
        canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        for part in reversed(cgg["parts"]):  # file order is top-first
            sheet = sheets.get(part["page"])
            if sheet is None:
                raise AssetFormatError(
                    f"missing sheet for page {part['page']}")
            sprite = _prepare_part(part, sheet, provisional)
            px = ox + af["x"] + part["x"]
            py = oy + af["y"] + part["y"]
            # sprite may have grown after rotation; center it on the part
            # origin so pivots stay consistent
            px -= (sprite.width - part["img_w"]) // 2
            py -= (sprite.height - part["img_h"]) // 2
            canvas.alpha_composite(sprite, (px, py))
        composed.append(canvas)

    # union opaque bbox across ALL frames -> shared crop, stable pivot
    union = None
    for im in composed:
        bb = im.getbbox()
        if bb is not None:
            union = bb if union is None else (
                min(union[0], bb[0]), min(union[1], bb[1]),
                max(union[2], bb[2]), max(union[3], bb[3]))
    if union is None:
        union = (cw // 2 - 1, ch - 2, cw // 2 + 1, ch - 1)
    cropped = [im.crop(union) for im in composed]
    # pivot: bottom-center of the shared canvas in cropped coords —
    # represents the ground/contact point for consistent alignment
    pivot_x = cw // 2 - union[0]
    pivot_y = ch - union[1]  # bottom edge of canvas

    # pack into pages of bounded width
    pages = []          # list of (png_path, [frame metas])
    cur = Image.new("RGBA", (0, cropped[0].height), (0, 0, 0, 0))
    cur_frames = []
    x = 0
    frame_global = []
    for idx, (im, af) in enumerate(zip(cropped, cgs_frames)):
        if x + im.width > MAX_STRIP_WIDTH and x > 0:
            pages.append((cur, cur_frames))
            cur = Image.new("RGBA", (0, im.height), (0, 0, 0, 0))
            cur_frames = []
            x = 0
        if cur.width < x + im.width:
            nw = Image.new("RGBA", (x + im.width, im.height),
                           (0, 0, 0, 0))
            nw.alpha_composite(cur, (0, 0))
            cur = nw
        cur.alpha_composite(im, (x, 0))
        cur_frames.append({
            "x": x, "y": 0, "w": im.width, "h": im.height,
            "delay": af["delay"], "page": len(pages),
            "pivot_x": pivot_x - x, "pivot_y": pivot_y,
        })
        frame_global.append(cur_frames[-1])
        x += im.width
    if cur.width > 0:
        pages.append((cur, cur_frames))

    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    stem = out_png[:-4] if out_png.endswith(".png") else out_png
    page_files = []
    for pi, (img, _f) in enumerate(pages):
        p = f"{stem}_p{pi}.png" if len(pages) > 1 else out_png
        tmp = p + ".tmp"
        img.save(tmp, format="PNG", optimize=False)
        os.replace(tmp, p)
        page_files.append(os.path.basename(p))

    meta = {
        "format": "ffbe-strip-2",
        "algo_version": ALGO_VERSION,
        "fps": FPS,
        "frame_count": len(frame_global),
        "total_duration": sum(f["delay"] for f in frame_global) / FPS,
        "canvas": {"w": cw, "h": ch},
        "union_bounds": {"x": union[0], "y": union[1],
                         "w": union[2] - union[0],
                         "h": union[3] - union[1]},
        "pivot": {"x": pivot_x, "y": pivot_y},
        "page_files": page_files,
        "frames": frame_global,
        "provisional_fields": sorted(provisional),
        "source_sha256_cgg": (source_hashes or {}).get("cgg"),
        "source_sha256_cgs": (source_hashes or {}).get("cgs"),
        "source_sha256_sheets": (source_hashes or {}).get("sheets"),
    }
    tmp_json = out_json + ".tmp"
    with open(tmp_json, "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    os.replace(tmp_json, out_json)
    return meta
