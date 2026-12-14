#!/usr/bin/env python3
"""V2.12D.1 battle background inventory.

Scans the daddyraegen FFBE-Data ``battle_bg`` directory and classifies
every background stem:

  - ``battle_bg_NNNN_VV``            canonical stem (group_variant)
  - ``battle_bg_NNNN_VV_L[_L]``       extra RGBA texture layers
                                       (SSBP animation pages — NOT
                                       standalone backgrounds)
  - ``<stem>.jpg``                   flattened opaque composite
                                       (~960x1024 canonical canvas)
  - ``<stem>.png``                   base PNG (opaque composite or a
                                       layer — classified by alpha)
  - ``<stem>.ssbp``                  sprite/animation metadata

Outputs (local-only, never committed):
  content-local/reports/v2.12d1/battle_bg_inventory.json
  content-local/reports/v2.12d1/BATTLE_BG_INVENTORY.md
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
from collections import Counter, defaultdict

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
sys.path.insert(0, REPO)
from tools.assets import subjects  # noqa: E402

BG_DIR = os.path.join(subjects.ARCH, "battle_bg")
REPORT_DIR = os.path.join(REPO, "content-local", "reports", "v2.12d1")

STEM_RE = re.compile(r"^(battle_bg_\d+_\d+)(?:_(\d+))?$")
IMG_EXTS = (".png", ".jpg", ".jpeg")


def sha256(path: str, limit: int = 1 << 22) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read(limit))
    return h.hexdigest()


def image_info(path: str) -> dict:
    """Dimensions + alpha coverage via Pillow; {} on failure."""
    try:
        from PIL import Image
        im = Image.open(path)
        info = {"size": list(im.size), "format": im.format}
        has_alpha = im.mode in ("RGBA", "LA") or (
            im.mode == "P" and "transparency" in im.info)
        if has_alpha:
            im = im.convert("RGBA")
            a = im.getchannel("A")
            hist = a.histogram()
            total = im.size[0] * im.size[1]
            transp = sum(hist[:16])
            opaque = sum(hist[240:])
            info["alpha"] = {
                "transparent_px": transp,
                "opaque_px": opaque,
                "transparent_ratio": round(transp / total, 4),
                "opaque_ratio": round(opaque / total, 4),
            }
        else:
            info["alpha"] = None
        return info
    except Exception as e:  # noqa: BLE001
        return {"error": str(e)}


def main() -> int:
    if not os.path.isdir(BG_DIR):
        print("battle_bg dir not found: %s" % BG_DIR, file=sys.stderr)
        return 1

    files = sorted(os.listdir(BG_DIR))
    stems = defaultdict(lambda: {"files": [], "layers": [],
                                 "has_jpg": False, "has_base_png": False,
                                 "has_ssbp": False, "other": []})
    unmatched = []

    for fn in files:
        low = fn.lower()
        stem, layer = None, None
        base = os.path.splitext(fn)[0]
        m = STEM_RE.match(base)
        if m:
            stem, layer = m.group(1), m.group(2)
        elif base != "list":
            # named specials (forest.jpg, ice.jpg, road.jpg,
            # rankingbattle_bg.jpg, battle_bg_black.png, chocobo…)
            # and battle_bg_9001_* event variants — outside the
            # NNNN_VV scheme each file is its own stem (no layer
            # suffix semantics)
            stem, layer = base, None
        else:
            unmatched.append(fn)
            continue
        rec = stems[stem]
        rec["files"].append(fn)
        ext = os.path.splitext(low)[1]
        if layer is not None and ext in IMG_EXTS:
            rec["layers"].append(fn)
        elif ext in (".jpg", ".jpeg"):
            rec["has_jpg"] = True
        elif ext == ".png":
            rec["has_base_png"] = True
        elif ext == ".ssbp":
            rec["has_ssbp"] = True
        else:
            rec["other"].append(fn)

    entries = []
    class_counts = Counter()
    for stem in sorted(stems):
        rec = stems[stem]
        jpg = next((f for f in rec["files"]
                    if f.lower().endswith((".jpg", ".jpeg"))), None)
        base_png = (stem + ".png") if (stem + ".png") in rec["files"] \
            else None
        # classify the preferred display composite
        composite = None
        composite_kind = None
        if jpg:
            composite, composite_kind = jpg, "jpg"
        elif base_png:
            info = image_info(os.path.join(BG_DIR, base_png))
            alpha = info.get("alpha")
            if alpha is None or alpha["transparent_ratio"] < 0.5:
                composite, composite_kind = base_png, "png_opaque"
        if composite is None:
            cls = "layers_only" if rec["layers"] else "no_image"
        elif composite_kind == "jpg":
            cls = "composite_jpg"
        else:
            cls = "composite_png"
        if rec["has_ssbp"]:
            cls += "+ssbp"
        class_counts[cls] += 1

        dims = {}
        for label, fn in (("jpg", jpg), ("base_png", base_png)):
            if fn:
                dims[label] = image_info(os.path.join(BG_DIR, fn))
        layer_dims = [
            {"file": f, **image_info(os.path.join(BG_DIR, f))}
            for f in rec["layers"][:8]]

        entries.append({
            "stem": stem,
            "class": cls,
            "composite": composite,
            "composite_kind": composite_kind,
            "n_files": len(rec["files"]),
            "n_layers": len(rec["layers"]),
            "has_ssbp": rec["has_ssbp"],
            "dims": dims,
            "layer_dims": layer_dims,
            "sha256_1m": sha256(os.path.join(BG_DIR, composite))
            if composite else None,
        })

    report = {
        "source": BG_DIR,
        "total_files": len(files),
        "unique_stems": len(entries),
        "unmatched_files": unmatched,
        "class_counts": dict(class_counts),
        "entries": entries,
    }

    os.makedirs(REPORT_DIR, exist_ok=True)
    jpath = os.path.join(REPORT_DIR, "battle_bg_inventory.json")
    with open(jpath, "w") as f:
        json.dump(report, f, indent=1)

    # markdown summary
    lines = [
        "# V2.12D.1 Battle Background Inventory",
        "",
        "Source: `%s`" % BG_DIR,
        "",
        "- Total files: %d" % len(files),
        "- Unique background stems: %d" % len(entries),
        "- Unmatched files: %d" % len(unmatched),
        "",
        "## Classification",
        "",
        "| class | count |",
        "|---|---|",
    ]
    for k, v in sorted(class_counts.items()):
        lines.append("| %s | %d |" % (k, v))
    lines += [
        "",
        "`composite_jpg` = flattened opaque composite (~960x1024).",
        "`_N` suffixed PNGs are RGBA SSBP texture layers, not",
        "standalone backgrounds. `+ssbp` marks animated-overlay",
        "metadata (composition offsets unverified — not yet",
        "reconstructed).",
        "",
        "Full per-stem data: `battle_bg_inventory.json`",
    ]
    mpath = os.path.join(REPORT_DIR, "BATTLE_BG_INVENTORY.md")
    with open(mpath, "w") as f:
        f.write("\n".join(lines) + "\n")

    print(json.dumps({"stems": len(entries), "files": len(files),
                      "classes": dict(class_counts),
                      "json": jpath, "md": mpath}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
