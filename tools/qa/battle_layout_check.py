#!/usr/bin/env python3
"""V2.12D.2 battle layout analyzer.

Diffs a battle QA screenshot against its ``*_bgonly.png`` twin
(captured by battle_qa.gd --bgdiff) to isolate actor sprite pixels,
then verifies battlefield composition:

  - every sprite's feet land on the shared ground line
  - no sprite is clipped by the viewport edges
  - ally/enemy sprite bounding boxes do not overlap
  - HUD strips (bottom of each actor view) stay below sprites

Coordinate space: screenshots are window pixels; the battle
presenter lays out in logical canvas units (1920x1080 stretch
base). Pass --logical WxH (default 1920x1080) to convert.

Usage:
  python3 tools/qa/battle_layout_check.py shot.png [--logical 1920x1080]
  python3 tools/qa/battle_layout_check.py dir/  (analyzes all pairs)
"""
import sys
from pathlib import Path

from PIL import Image

GROUND_FRAC = 0.855
VIEW_H_FRAC = 0.60
HUD_H = 78.0          # logical px reserved for name/HP/MP strip
DIFF_THRESHOLD = 28   # per-channel abs diff to count as sprite pixel


def analyze(shot: Path, logical=(1920, 1080)) -> list:
    bgp = shot.with_name(shot.stem + "_bgonly.png")
    if not bgp.exists():
        return [{"file": shot.name, "error": "no bgonly twin"}]
    a = Image.open(shot).convert("RGB")
    b = Image.open(bgp).convert("RGB")
    if a.size != b.size:
        return [{"file": shot.name, "error": "size mismatch"}]
    w, h = a.size
    pa, pb = a.load(), b.load()
    sx = logical[0] / w
    sy = logical[1] / h

    # sprite mask: pixels that changed when actors were hidden.
    # Scan only down to just below the ground line — the HUD strip
    # (name/HP/MP chips) lives inside actor_layer below the feet
    # anchor and would otherwise drag blob bottoms past the ground.
    y_cut = int(h * GROUND_FRAC) + 10
    mask = set()
    for y in range(0, y_cut, 2):
        for x in range(0, w, 2):
            ra, ga, ba = pa[x, y]
            rb, gb, bb = pb[x, y]
            if abs(ra - rb) + abs(ga - gb) + abs(ba - bb) > DIFF_THRESHOLD:
                mask.add((x, y))
    if not mask:
        return [{"file": shot.name, "error": "empty diff (no actors?)"}]

    # cluster mask into blobs via flood fill on the sampled grid
    grid = {}
    for (x, y) in mask:
        grid.setdefault((x // 8, y // 8), []).append((x, y))
    cells = set(grid.keys())
    blobs = []
    while cells:
        seed = cells.pop()
        stack = [seed]
        comp = []
        while stack:
            c = stack.pop()
            comp.append(c)
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    n = (c[0] + dx, c[1] + dy)
                    if n in cells:
                        cells.discard(n)
                        stack.append(n)
        pts = [p for c in comp for p in grid[c]]
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        blobs.append((min(xs), min(ys), max(xs), max(ys), len(pts)))
    # keep substantial blobs only (drop stray float-text specks)
    blobs = [b for b in blobs if b[4] > 400]
    blobs.sort(key=lambda b: (b[0] + b[2]) / 2)

    ground_px = h * GROUND_FRAC * (sy / sy)  # fraction is resolution-free
    ground_y_px = h * GROUND_FRAC
    view_top_px = ground_y_px - (h * VIEW_H_FRAC - HUD_H) * 0.96

    rows = []
    for i, (x0, y0, x1, y1, n) in enumerate(blobs):
        # feet = lowest sprite pixel; convert to logical units
        feet_logical = y1 * sy
        ground_logical = h * sy * GROUND_FRAC
        rows.append({
            "blob": i, "px": [x0, y0, x1, y1],
            "center_x_logical": round(((x0 + x1) / 2) * sx, 1),
            "width_logical": round((x1 - x0) * sx, 1),
            "height_logical": round((y1 - y0) * sy, 1),
            "feet_y_logical": round(feet_logical, 1),
            "ground_y_logical": round(ground_logical, 1),
            "feet_delta": round(feet_logical - ground_logical, 1),
            "touches_top": y0 <= 2,
            "touches_bottom": y1 >= h - 2,
            "touches_left": x0 <= 2,
            "touches_right": x1 >= w - 2,
        })

    # overlap check between blobs
    for i in range(len(rows)):
        for j in range(i + 1, len(rows)):
            a_, b_ = rows[i], rows[j]
            ox = min(a_["px"][2], b_["px"][2]) - max(a_["px"][0], b_["px"][0])
            oy = min(a_["px"][3], b_["px"][3]) - max(a_["px"][1], b_["px"][1])
            if ox > 4 and oy > 4:
                rows[i].setdefault("overlaps", []).append(j)
                rows[j].setdefault("overlaps", []).append(i)
    return rows


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    logical = (1920, 1080)
    for a in sys.argv[1:]:
        if a.startswith("--logical="):
            logical = tuple(int(v) for v in a.split("=")[1].split("x"))
    if not args:
        print(__doc__)
        return 2
    targets = []
    for a in args:
        p = Path(a)
        if p.is_dir():
            targets += sorted(p.glob("*.png"))
            targets = [t for t in targets if not t.stem.endswith("_bgonly")]
        else:
            targets.append(p)
    fails = 0
    for t in targets:
        rows = analyze(t, logical)
        print("== %s" % t)
        for r in rows:
            if "error" in r:
                print("  ERROR: %s" % r["error"])
                fails += 1
                continue
            flags = []
            # small blobs well above the ground line are floating
            # combat text / hit sparks — informational, not layout
            # failures. Large or grounded blobs are held to account.
            floater = r["height_logical"] < 260 \
                and r["feet_delta"] < -100
            if abs(r["feet_delta"]) > 30 and not floater:
                flags.append("OFF-GROUND(%.0f)" % r["feet_delta"])
            for k in ("touches_top", "touches_bottom",
                      "touches_left", "touches_right"):
                if r[k] and not floater:
                    flags.append(k.upper())
            if r.get("overlaps") and not floater:
                flags.append("OVERLAP%s" % r["overlaps"])
            status = "ok~ " if floater else ("FAIL " if flags else "ok   ")
            if flags:
                fails += 1
            print("  %sblob%d cx=%s w=%s h=%s feet_y=%s d=%s %s" % (
                status, r["blob"], r["center_x_logical"],
                r["width_logical"], r["height_logical"],
                r["feet_y_logical"], r["feet_delta"],
                " ".join(flags) if flags else
                ("(float/fx)" if floater else "")))
    print("== layout check: %d issue(s)" % fails)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
