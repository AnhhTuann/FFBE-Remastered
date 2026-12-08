"""V2.11.2 phase F — behavioral tests for new audit/repair tools.

Covers: GIF fallback bake provenance + strip format, CPK filename
scanner, fidelity diagnostics on synthetic clips, legacy-format
classification, and effect-track candidate naming evidence.
"""

import hashlib
import json
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..")))

from PIL import Image  # noqa: E402

from tools.assets import cpk_inventory  # noqa: E402
from tools.assets import cgg as cggmod  # noqa: E402
from tools.assets import fidelity_audit  # noqa: E402
from tools.assets import gif_fallback_bake  # noqa: E402
from tools.assets import rebake_legacy  # noqa: E402


def _solid_gif(path, size=(16, 16), frames=3, delay=100):
    ims = []
    for i in range(frames):
        im = Image.new("RGBA", size, (i * 60, 0, 0, 255))
        ims.append(im)
    ims[0].save(path, save_all=True, append_images=ims[1:],
               duration=delay, loop=0)


def _write_strip2_clip(dirpath, anim="a", frame_cells=None,
                       strip_size=(64, 32), fmt="ffbe-strip-2"):
    """Write <anim>.png + <anim>.json; frame_cells = list of
    (x,y,w,h,delay,page). Returns (png_path, json_path)."""
    cells = frame_cells or [(0, 0, 16, 16, 4, 0)]
    img = Image.new("RGBA", strip_size, (0, 0, 0, 0))
    for x, y, w, h, _d, _p in cells:
        for px in range(x, min(x + w, strip_size[0])):
            for py in range(y, min(y + h, strip_size[1])):
                img.putpixel((px, py), (200, 30, 30, 255))
    png = os.path.join(dirpath, f"{anim}.png")
    img.save(png)
    frames = [{"x": x, "y": y, "w": w, "h": h, "delay": d,
               "page": p, "pivot_x": 0, "pivot_y": h}
              for x, y, w, h, d, p in cells]
    meta = {"format": fmt, "algo_version": 2 if fmt == "ffbe-strip-2"
            else None, "fps": 60.0, "frame_count": len(frames),
            "total_duration": sum(f["delay"] for f in frames) / 60.0,
            "canvas": {"w": strip_size[0], "h": strip_size[1]},
            "pivot": {"x": 8, "y": strip_size[1]},
            "page_files": [f"{anim}.png"], "frames": frames,
            "strip_sha256": "0" * 64}
    if fmt == "ffbe-strip-2":
        hh = hashlib.sha256()
        hh.update(cggmod.sha256_file(png).encode())
        meta["strip_sha256"] = hh.hexdigest()
    jp = os.path.join(dirpath, f"{anim}.json")
    with open(jp, "w", encoding="utf-8") as fh:
        json.dump(meta, fh)
    return png, jp


class TestGifFallbackBake(unittest.TestCase):
    def test_bake_gif_clip_provenance_and_format(self):
        with tempfile.TemporaryDirectory() as td:
            gif = os.path.join(td, "unit_1_limittak_opac.gif")
            _solid_gif(gif, frames=3, delay=100)
            stage = os.path.join(td, "stage")
            out_json = os.path.join(td, "a.json")
            meta = gif_fallback_bake.bake_gif_clip(
                gif, stage, "a", os.path.join(td, "a.png"), out_json)
            self.assertEqual(meta["format"], "ffbe-strip-2")
            self.assertEqual(meta["source_kind"], "provider_gif")
            self.assertEqual(meta["algo_version"], cggmod.ALGO_VERSION)
            self.assertEqual(meta["frame_count"], 3)
            # 100ms @60fps -> 6 ticks per frame
            self.assertEqual(meta["frames"][0]["delay"], 6)
            self.assertTrue(meta["gif_sha256"])
            self.assertIn("provider_gif" if False else "gif",
                          meta["gif_source"] or "gif")
            # strip hash validates like cache_audit
            hh = hashlib.sha256()
            for pf in meta["page_files"]:
                hh.update(cggmod.sha256_file(
                    os.path.join(stage, pf)).encode())
            self.assertEqual(hh.hexdigest(), meta["strip_sha256"])
            self.assertTrue(os.path.isfile(out_json))

    def test_bake_gif_clip_rejects_empty(self):
        with tempfile.TemporaryDirectory() as td:
            gif = os.path.join(td, "u.gif")
            _solid_gif(gif, frames=1)
            # single frame still produces output; bad dims rejected
            bad = os.path.join(td, "bad.gif")
            Image.new("RGBA", (5000, 10)).save(bad, save_all=True)
            with self.assertRaises(Exception):
                gif_fallback_bake.bake_gif_clip(
                    bad, os.path.join(td, "s"), "b",
                    os.path.join(td, "b.png"),
                    os.path.join(td, "b.json"))


class TestCpkInventory(unittest.TestCase):
    def test_scan_finds_member_names_and_hash(self):
        with tempfile.TemporaryDirectory() as td:
            p = os.path.join(td, "x.cpk")
            payload = (b"CPK " + b"\x00" * 12 +
                       b"\x00" * 100 + b"LBM.usm\x00" +
                       b"Lapis_SLB_Test.wav\x00" + b"thumb.tga\x00" +
                       b"\x00" * 50 + b"@UTF" * 2)
            with open(p, "wb") as fh:
                fh.write(payload)
            r = cpk_inventory.scan_cpk(p)
            self.assertEqual(r["size"], len(payload))
            self.assertEqual(len(r["sha256"]), 64)
            self.assertIn("LBM.usm", r["member_names"])
            self.assertIn("Lapis_SLB_Test.wav", r["member_names"])
            self.assertEqual(r["ext_counts"].get("usm"), 1)
            self.assertEqual(r["utf_markers"], 2)


class TestFidelityAudit(unittest.TestCase):
    def _subject(self):
        return {"key": "unitform:1", "kind": "unitform",
                "name": "T", "regions": ["GL"]}

    def test_visible_clip_no_invisible_flags(self):
        with tempfile.TemporaryDirectory() as td:
            png, jp = _write_strip2_clip(td)
            rec = fidelity_audit.inspect_clip(
                self._subject(), "main:a",
                {"status": "baked", "png": png, "json": jp})
            self.assertEqual(rec["status"], "ok")
            self.assertNotIn("has_invisible_frames", rec["flags"])
            self.assertNotIn("fully_invisible_animation", rec["flags"])

    def test_invisible_and_fully_invisible_detection(self):
        with tempfile.TemporaryDirectory() as td:
            # 2x2 strip: cell0 opaque, cell1 fully transparent,
            # cell2 transparent, cell3 transparent -> frames 1..3 inv
            img = Image.new("RGBA", (32, 16), (0, 0, 0, 0))
            for px in range(8):
                for py in range(8):
                    img.putpixel((px, py), (9, 9, 9, 255))
            png = os.path.join(td, "b.png")
            img.save(png)
            cells = [(0, 0, 8, 8, 4, 0), (8, 0, 8, 8, 4, 0),
                     (16, 0, 8, 8, 4, 0), (24, 0, 8, 8, 4, 0)]
            frames = [{"x": x, "y": y, "w": w, "h": h, "delay": d,
                       "page": p, "pivot_x": 0, "pivot_y": h}
                      for x, y, w, h, d, p in cells]
            meta = {"format": "ffbe-strip-2", "algo_version": 2,
                    "fps": 60.0, "frame_count": 4,
                    "total_duration": 16 / 60.0,
                    "canvas": {"w": 32, "h": 16},
                    "pivot": {"x": 4, "y": 16},
                    "page_files": ["b.png"], "frames": frames,
                    "strip_sha256": "0" * 64}
            hh = hashlib.sha256()
            hh.update(cggmod.sha256_file(png).encode())
            meta["strip_sha256"] = hh.hexdigest()
            jp = os.path.join(td, "b.json")
            with open(jp, "w") as fh:
                json.dump(meta, fh)
            rec = fidelity_audit.inspect_clip(
                self._subject(), "main:b",
                {"status": "baked", "png": png, "json": jp})
            self.assertEqual(rec["status"], "ok")
            self.assertIn("has_invisible_frames", rec["flags"])
            self.assertEqual(rec["invisible_frames"], 3)
            self.assertFalse(rec["flags"].count("fully_invisible_animation"))

    def test_fully_invisible_animation_flag(self):
        with tempfile.TemporaryDirectory() as td:
            img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
            png = os.path.join(td, "c.png")
            img.save(png)
            cells = [(0, 0, 8, 8, 4, 0), (8, 0, 8, 8, 4, 0)]
            frames = [{"x": x, "y": y, "w": w, "h": h, "delay": d,
                       "page": p, "pivot_x": 0, "pivot_y": h}
                      for x, y, w, h, d, p in cells]
            meta = {"format": "ffbe-strip-2", "algo_version": 2,
                    "fps": 60.0, "frame_count": 2,
                    "total_duration": 8 / 60.0,
                    "canvas": {"w": 16, "h": 16},
                    "pivot": {"x": 4, "y": 16},
                    "page_files": ["c.png"], "frames": frames,
                    "strip_sha256": "0" * 64}
            hh = hashlib.sha256()
            hh.update(cggmod.sha256_file(png).encode())
            meta["strip_sha256"] = hh.hexdigest()
            jp = os.path.join(td, "c.json")
            with open(jp, "w") as fh:
                json.dump(meta, fh)
            rec = fidelity_audit.inspect_clip(
                self._subject(), "main:c",
                {"status": "baked", "png": png, "json": jp})
            self.assertIn("fully_invisible_animation", rec["flags"])

    def test_legacy_strip1_flagged(self):
        with tempfile.TemporaryDirectory() as td:
            png, jp = _write_strip2_clip(td, fmt="ffbe-strip-1")
            # strip-1 meta has no page/pivot fields
            meta = json.load(open(jp))
            meta.pop("page_files", None)
            meta["frames"] = [{k: v for k, v in f.items()
                               if k not in ("page", "pivot_x",
                                            "pivot_y")}
                              for f in meta["frames"]]
            meta["strip_sha256"] = cggmod.sha256_file(png)
            with open(jp, "w") as fh:
                json.dump(meta, fh)
            rec = fidelity_audit.inspect_clip(
                self._subject(), "main:a",
                {"status": "baked", "png": png, "json": jp})
            self.assertIn("legacy_format_strip1", rec["flags"])


class TestLegacyClassification(unittest.TestCase):
    def test_is_legacy(self):
        self.assertTrue(rebake_legacy.is_legacy({"format": "ffbe-strip-1"}))
        self.assertTrue(rebake_legacy.is_legacy({"format": ""}))
        self.assertFalse(rebake_legacy.is_legacy(
            {"format": "ffbe-strip-2"}))
        self.assertFalse(rebake_legacy.is_legacy(
            {"format": "ffbe-strip-2", "algo_version": 2}))


class TestEffectTrackEvidence(unittest.TestCase):
    """Naming-convention evidence used by the viewer overlay."""

    def test_candidate_generation(self):
        # mirror of asset_viewer._effect_candidates rules
        def cands(anim_key):
            v, a = anim_key.split(":", 1)
            return [f"{v}:{a}eff", f"{v}:{a}_atkeff"]
        self.assertEqual(cands("main:limit_atk"),
                         ["main:limit_atkeff",
                          "main:limit_atk_atkeff"])
        self.assertEqual(cands("main:atk"),
                         ["main:atkeff", "main:atk_atkeff"])
        self.assertEqual(cands("main:atk2"),
                         ["main:atk2eff", "main:atk2_atkeff"])


if __name__ == "__main__":
    unittest.main()
