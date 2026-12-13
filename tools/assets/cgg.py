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

    rotate: DEGREES (V2.12A.2 evidence: observed values are only
    ±90/180/270 across the full catalog — centi-degree interpretation
    was wrong). Positive = counter-clockwise visually, matching both
    Jimp ``rotate()`` (reference tool) and PIL ``rotate()``.
    Composited via :func:`_jimp_rotate`, which reproduces the
    reference tool's expand-to-bounds + center-crop canvas padding.

    blend_mode: 0 = normal alpha. 1 = additive-style transform per
    dsxragnarok/FFBE-sprite-sheet-assembler ``blend()`` — premultiplied
    RGB with alpha = mean(R,G,B) (COMMUNITY_DERIVED, V2.12A.2).
    Other values are reported unsupported and composited as normal
    (never silently "enhanced").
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
ALGO_VERSION = 3
MAX_STRIP_WIDTH = 4096       # conservative GPU-safe page width
MAX_CANVAS = 4096            # hard bound on composition canvas;
                             # bake is two-pass/streamed so canvas size
                             # does not scale with frame count memory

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
    count is known), delay must be >= 0. Rows with delay == 0 display
    their CGG frame for zero 60 fps frames — i.e. never — so they are
    skipped rather than rejected (V2.11.1d: ~40 real animations carry
    a single zero-delay row). Negative delays remain a hard error.
    """
    frames = []
    skipped_zero = 0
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
        if fr["delay"] < 0:
            raise AssetFormatError(
                f"{path}:{lineno}: negative delay {fr['delay']}")
        if fr["delay"] == 0:
            skipped_zero += 1
            continue
        frames.append(fr)
    if not frames:
        if skipped_zero:
            raise AssetFormatError(
                f"{path}: no displayable frames "
                f"({skipped_zero} zero-delay rows)")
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


def _apply_blend_mode_1(sprite):
    """dsxragnarok FFBE-sprite-sheet-assembler ``blend()`` semantics
    (COMMUNITY_DERIVED — V2.12A.2).

    Per pixel with alpha != 0::

        out_rgb = rgb * alpha / 255        (premultiplied)
        out_a   = (r + g + b) / 3           (mean of source RGB)

    Pixels with alpha == 0 become fully transparent. Implemented with
    ImageChops (no numpy dependency): ``multiply`` floors instead of
    rounding and the /3 sum uses per-channel rounding, so results can
    differ from the reference by <=1 LSB — visually negligible and
    deterministic.
    """
    from PIL import Image, ImageChops
    r, g, b, a = sprite.split()
    # reference skips a==0 pixels entirely; zeroing RGB there makes the
    # mean-alpha compute to 0 with identical visual output
    nz = a.point(lambda v: 255 if v else 0)
    black = Image.new("L", sprite.size, 0)
    r = Image.composite(r, black, nz)
    g = Image.composite(g, black, nz)
    b = Image.composite(b, black, nz)
    third = [(v + 1) // 3 for v in range(256)]
    na = ImageChops.add(
        ImageChops.add(r.point(third), g.point(third)), b.point(third))
    nr = ImageChops.multiply(r, a)
    ng = ImageChops.multiply(g, a)
    nb = ImageChops.multiply(b, a)
    return Image.merge("RGBA", (nr, ng, nb, na))


def _jimp_rotate(sprite, deg):
    """Reproduce Jimp ``rotate(deg, true)`` canvas behavior used by the
    reference sprite assembler (COMMUNITY_DERIVED — V2.12A.2).

    Jimp expands to the rotated bounding box (+1px, even-padded),
    rotates about the center, then center-crops — i.e. the result keeps
    ~1px transparent padding rather than PIL's tight ``expand`` bounds.
    Source rotate values are quarter turns (±90/180/270); the formula
    handles arbitrary degrees. Positive degrees rotate counter-clockwise
    visually, matching PIL ``rotate()`` (verified empirically against
    Jimp 0.22).
    """
    import math
    from PIL import Image
    norm = deg % 360
    if norm == 0:
        return sprite
    w, h = sprite.size
    rad = math.radians(norm)
    c = abs(math.cos(rad))
    s = abs(math.sin(rad))
    jw = math.ceil(w * c + h * s) + 1
    jh = math.ceil(w * s + h * c) + 1
    if jw % 2:
        jw += 1
    if jh % 2:
        jh += 1
    rot = sprite.rotate(deg, resample=Image.Resampling.NEAREST,
                        expand=True)
    canvas = Image.new("RGBA", (jw, jh), (0, 0, 0, 0))
    canvas.alpha_composite(
        rot, ((jw - rot.width) // 2, (jh - rot.height) // 2))
    return canvas


def _prepare_part(part, sheet, provisional):
    """Crop + blend + flip + rotate + opacity for one part.

    Order matches the reference assembler: blend -> flip -> rotate ->
    opacity (blend is pixel-local so it commutes with the geometric
    ops, but opacity MUST come after blend because blend derives the
    output alpha from the pre-opacity alpha).
    """
    from PIL import Image
    sprite = sheet.crop((part["img_x"], part["img_y"],
                         part["img_x"] + part["img_w"],
                         part["img_y"] + part["img_h"]))
    if part["blend_mode"] == 1:
        sprite = _apply_blend_mode_1(sprite)
        provisional.add("blend_mode")
    elif part["blend_mode"] != 0:
        provisional.add("blend_mode")
    if part["next_type"] & 1:
        sprite = sprite.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    if part["next_type"] & 2:
        sprite = sprite.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    if part["rotate"] != 0:
        sprite = _jimp_rotate(sprite, part["rotate"])
        provisional.add("rotate")
    if part["opacity"] < 100:
        alpha = sprite.getchannel("A").point(
            lambda a: int(a * part["opacity"] / 100))
        sprite.putalpha(alpha)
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
    if min_x == (1 << 30):
        raise AssetFormatError(
            "animation references only empty CGG frames "
            "(no displayable parts)")
    w = max_x - min_x
    h = max_y - min_y
    if w <= 0 or h <= 0 or w > MAX_CANVAS or h > MAX_CANVAS:
        raise AssetFormatError(
            f"unsafe canvas bounds {w}x{h} (max {MAX_CANVAS})")
    # anchor at canvas bottom-center-ish: keep consistent ground pivot
    ox = -min_x + 8
    oy = -min_y + 8
    return min_x, min_y, max_x, max_y, w + 16, h + 16, ox, oy


def _compose_canvas(af, cgg_frames, sheets, cw, ch, ox, oy,
                    provisional):
    """Composite one CGS timing row onto the shared canvas."""
    from PIL import Image
    cgg = cgg_frames[af["cgg_frame"]]
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    for part in reversed(cgg["parts"]):  # file order is top-first
        sheet = sheets.get(part["page"])
        if sheet is None:
            raise AssetFormatError(
                f"missing sheet for page {part['page']}")
        sprite = _prepare_part(part, sheet, provisional)
        # reference assembler anchors the (possibly rotate-expanded)
        # bitmap's TOP-LEFT at the part position — no re-centering
        px = ox + af["x"] + part["x"]
        py = oy + af["y"] + part["y"]
        canvas.alpha_composite(sprite, (px, py))
    return canvas


def _bake_invisible(cgs_frames, out_png, out_json, source_hashes=None):
    """Write a fully-transparent ffbe-strip-2 clip for an animation
    whose every CGG frame has zero parts (V2.12A.3).

    The strip is a single 1x1 transparent page; every CGS timing row
    becomes a frame pointing at it with ``empty: true`` and its
    original delay. ``all_frames_invisible`` marks the clip so the
    viewer/audit can classify it VERIFIED_INVISIBLE rather than
    playable content.
    """
    import hashlib
    from PIL import Image
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    page_name = os.path.basename(out_png)
    tmp_png = out_png + ".tmp"
    Image.new("RGBA", (1, 1), (0, 0, 0, 0)).save(tmp_png, format="PNG")
    os.replace(tmp_png, out_png)
    frames_meta = [{
        "x": 0, "y": 0, "w": 1, "h": 1,
        "delay": af["delay"], "page": 0,
        "pivot_x": 0, "pivot_y": 1,
        "empty": True,
    } for af in cgs_frames]
    strip_hash = hashlib.sha256(
        sha256_file(out_png).encode()).hexdigest()
    meta = {
        "format": "ffbe-strip-2",
        "algo_version": ALGO_VERSION,
        "fps": FPS,
        "frame_count": len(frames_meta),
        "total_duration": sum(f["delay"] for f in frames_meta) / FPS,
        "canvas": {"w": 1, "h": 1},
        "union_bounds": {"x": 0, "y": 0, "w": 1, "h": 1},
        "pivot": {"x": 0, "y": 1},
        "page_files": [page_name],
        "frames": frames_meta,
        "all_frames_invisible": True,
        "provisional_fields": [],
        "source_sha256_cgg": (source_hashes or {}).get("cgg"),
        "source_sha256_cgs": (source_hashes or {}).get("cgs"),
        "source_sha256_sheets": (source_hashes or {}).get("sheets"),
    }
    meta["strip_sha256"] = strip_hash
    tmp_json = out_json + ".tmp"
    with open(tmp_json, "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    os.replace(tmp_json, out_json)
    return meta


def bake_animation(cgg_frames, cgs_frames, sheets, out_png,
                   out_json, source_hashes=None):
    """Composite one animation into page PNG strips + JSON atlas.

    sheets: {page_id: PIL.Image}. All frames share ONE composition canvas
    (sized to the animation's global bounds) so CGS offsets, anchors and
    per-part positions keep characters aligned — no per-frame re-crop
    drift. The shared canvas is then cropped to the union opaque bbox;
    per-frame pivot (canvas center-bottom) is recorded in metadata.

    Two-pass, memory-bounded: pass 1 composites each frame only to
    accumulate the union opaque bbox (frame discarded immediately);
    pass 2 recomposites, crops and packs frames into strip pages that
    are written to disk as soon as they fill. Peak memory stays
    O(canvas + one page) regardless of frame count or canvas size
    (V2.11.1d — large limit-attack canvases previously exceeded
    MAX_CANVAS and holding every composed frame was unbounded).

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

    # V2.12A.3: an animation whose CGS rows ALL reference part-less
    # CGG frames is a source-faithful INVISIBLE animation (e.g. Aria
    # 100024605-607 jump, Gabranth -Neo Vision- 212002217 dead — the
    # provider ships no GIF for these either). Bake an explicit
    # transparent clip instead of failing, so consumers distinguish
    # 'invisible' from 'missing'. CGS delays are preserved as-is;
    # no timing is invented.
    if all(not cgg_frames[af["cgg_frame"]]["parts"]
           for af in cgs_frames):
        return _bake_invisible(cgs_frames, out_png, out_json,
                               source_hashes)

    provisional = set()
    min_x, min_y, _, _, cw, ch, ox, oy = _frame_placements(
        cgg_frames, cgs_frames)

    # pass 1: union opaque bbox across ALL frames -> shared crop
    union = None
    for af in cgs_frames:
        bb = _compose_canvas(af, cgg_frames, sheets, cw, ch, ox, oy,
                             provisional).getbbox()
        if bb is not None:
            union = bb if union is None else (
                min(union[0], bb[0]), min(union[1], bb[1]),
                max(union[2], bb[2]), max(union[3], bb[3]))
    if union is None:
        union = (cw // 2 - 1, ch - 2, cw // 2 + 1, ch - 1)

    # pivot: bottom-center of the shared canvas in cropped coords —
    # represents the ground/contact point for consistent alignment
    pivot_x = cw // 2 - union[0]
    pivot_y = ch - union[1]  # bottom edge of canvas

    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    stem = out_png[:-4] if out_png.endswith(".png") else out_png

    # pass 2: recompose, crop, pack into pages written as they fill.
    # Pages are staged as <stem>_p<i>.png and renamed at the end: a
    # single-page strip keeps the canonical <anim>.png name.
    page_files = []
    frame_global = []
    cur = None
    cur_frames = []
    x = 0
    page_h = union[3] - union[1]

    def _flush_page():
        nonlocal cur, cur_frames, x
        if cur is None or cur.width == 0:
            return
        p = f"{stem}_p{len(page_files)}.png"
        tmp = p + ".tmp"
        cur.save(tmp, format="PNG", optimize=False)
        os.replace(tmp, p)
        page_files.append(os.path.basename(p))
        cur = None
        cur_frames = []
        x = 0

    for af in cgs_frames:
        im = _compose_canvas(af, cgg_frames, sheets, cw, ch, ox, oy,
                             provisional).crop(union)
        # V2.12A.2: flag fully-transparent (invisible) frames so the
        # viewer/audit can label them instead of implying motion
        frame_empty = im.getchannel("A").getbbox() is None
        if x + im.width > MAX_STRIP_WIDTH and x > 0:
            _flush_page()
        if cur is None:
            cur = Image.new("RGBA", (0, page_h), (0, 0, 0, 0))
        if cur.width < x + im.width:
            nw = Image.new("RGBA", (x + im.width, page_h),
                           (0, 0, 0, 0))
            nw.alpha_composite(cur, (0, 0))
            cur = nw
        cur.alpha_composite(im, (x, 0))
        cur_frames.append({
            "x": x, "y": 0, "w": im.width, "h": im.height,
            "delay": af["delay"], "page": len(page_files),
            "pivot_x": pivot_x - x, "pivot_y": pivot_y,
            "empty": frame_empty,
        })
        frame_global.append(cur_frames[-1])
        x += im.width
    _flush_page()
    if len(page_files) == 1:
        # single-page strip: canonical name is <anim>.png
        p0 = os.path.join(os.path.dirname(out_png), page_files[0])
        os.replace(p0, out_png)
        page_files = [os.path.basename(out_png)]
        # the flushed page index was 0 -> already correct in frames
    elif not page_files:
        raise AssetFormatError("no frames composited")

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
        # placement-bounds minimum in SOURCE coordinates. Each clip's
        # canvas is content-fit, so canvas space differs per animation;
        # src_min lets consumers (e.g. sprite+effect composites)
        # reconstruct the shared source coordinate space:
        #   orig = canvas_point + src_min - 8
        "src_min": {"x": min_x, "y": min_y},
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
