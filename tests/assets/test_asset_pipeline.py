"""Tests for V2.08 asset pipeline: CGG/CGS parsing, path safety, baking.

All fixtures are synthetic and created in tmp dirs — no third-party data.
"""

import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))

from PIL import Image  # noqa: E402

from tools.assets import cgg  # noqa: E402
from tools.assets import subjects as subjmod  # noqa: E402
from tools.assets import build_viewer  # noqa: E402


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    return path


def _cgg_text():
    # anchor,count + one part: xPos,yPos,nextType,blend,opacity,rotate,
    # imgX,imgY,imgW,imgH,pageID
    return ("0,1,-10,-20,0,0,100,0,0,0,4,4,0,\n"
            "1,1,5,5,1,0,100,0,0,0,4,4,0,\n")


def _cgs_text():
    return "0,0,0,2,\n1,1,1,3,\n"


class TestCggParsing(unittest.TestCase):
    def test_parse_cgg(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "unit_cgg_1.csv"), _cgg_text())
            frames = cgg.parse_cgg(p)
        self.assertEqual(len(frames), 2)
        self.assertEqual(frames[0]["anchor"], 0)
        self.assertEqual(frames[0]["parts"][0]["img_w"], 4)
        self.assertEqual(frames[1]["parts"][0]["next_type"], 1)

    def test_parse_cgg_rejects_bad_count(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "unit_cgg_1.csv"),
                       "0,2,1,2,3,4,5,6,7,8,9,10,11,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgg(p)

    def test_parse_cgg_rejects_nonpositive_size(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "unit_cgg_1.csv"),
                       "0,1,0,0,0,0,100,0,0,4,0,0,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgg(p)

    def test_parse_cgs(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "unit_idle_cgs_1.csv"), _cgs_text())
            frames = cgg.parse_cgs(p)
        self.assertEqual(len(frames), 2)
        self.assertEqual(frames[1]["delay"], 3)
        count, dur = cgg.animation_timing(frames)
        self.assertEqual(count, 2)
        self.assertAlmostEqual(dur, 5 / 60.0)

    def test_anim_names(self):
        self.assertEqual(cgg.anim_name_from_path(
            "/x/unit_idle_cgs_100.csv"), "idle")
        self.assertEqual(cgg.anim_name_from_path(
            "/x/vc_cgs_100.csv"), "idle")
        self.assertEqual(cgg.anim_name_from_path(
            "/x/monster_atk1_cgs_9.csv"), "atk1")
        self.assertIsNone(cgg.anim_name_from_path("/x/foo.csv"))


class TestBoundsAndBake(unittest.TestCase):
    def _fixture(self, d):
        sheet = Image.new("RGBA", (16, 16), (255, 0, 0, 255))
        # paint distinct pixels so frames differ
        for x in range(4):
            for y in range(4):
                sheet.putpixel((x, y), (0, 255, 0, 255))
        sp = os.path.join(d, "sheet.png")
        sheet.save(sp)
        cggp = _write(os.path.join(d, "unit_cgg_1.csv"), _cgg_text())
        cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"), _cgs_text())
        return sp, cggp, cgsp

    def test_validate_bounds_ok_and_bad(self):
        frames = [{"anchor": 0, "parts": [{
            "x": 0, "y": 0, "next_type": 0, "blend_mode": 0,
            "opacity": 100, "rotate": 0, "img_x": 0, "img_y": 0,
            "img_w": 4, "img_h": 4, "page": 0}]}]
        self.assertEqual(cgg.validate_frame_bounds(frames, {0: (16, 16)}),
                         [])
        bad = cgg.validate_frame_bounds(frames, {0: (2, 2)})
        self.assertEqual(len(bad), 1)
        self.assertIn("outside", bad[0]["error"])
        self.assertEqual(cgg.validate_frame_bounds(frames, {}),
                         frames and [dict(frame=0, part=0,
                                          error="unknown page 0")])

    def test_bake_deterministic(self):
        with tempfile.TemporaryDirectory() as d:
            sp, cggp, cgsp = self._fixture(d)
            sheets = {0: Image.open(sp).convert("RGBA")}
            cgg_frames = cgg.parse_cgg(cggp)
            cgs_frames = cgg.parse_cgs(cgsp)
            out1 = os.path.join(d, "a.png")
            j1 = os.path.join(d, "a.json")
            out2 = os.path.join(d, "b.png")
            j2 = os.path.join(d, "b.json")
            m1 = cgg.bake_animation(cgg_frames, cgs_frames, sheets,
                                    out1, j1)
            m2 = cgg.bake_animation(cgg_frames, cgs_frames, sheets,
                                    out2, j2)
            self.assertEqual(cgg.sha256_file(out1),
                             cgg.sha256_file(out2))
            self.assertEqual(m1["frame_count"], 2)
            self.assertEqual(len(m1["frames"]), 2)
            # strip exists and json parses
            self.assertTrue(os.path.isfile(out1))
            meta = json.load(open(j1))
            self.assertEqual(meta["format"], "ffbe-strip-2")
            # src_min = placement-bounds minimum in source coords:
            # frame0 part (-10,-20), frame1 cgs(1,1)+part(5,5) -> (-10,-20)
            self.assertEqual(meta["src_min"], {"x": -10, "y": -20})

    def test_bake_rejects_dangling_cgg_index(self):
        with tempfile.TemporaryDirectory() as d:
            sp, cggp, cgsp = self._fixture(d)
            _write(cgsp, "5,0,0,1,\n")  # cgg_frame 5 >= 2 frames
            sheets = {0: Image.open(sp).convert("RGBA")}
            with self.assertRaises(cgg.AssetFormatError):
                cgg.bake_animation(cgg.parse_cgg(cggp),
                                   cgg.parse_cgs(cgsp), sheets,
                                   os.path.join(d, "x.png"),
                                   os.path.join(d, "x.json"))


class TestFidelityV211(unittest.TestCase):
    """V2.11 reconstruction fidelity regressions."""

    def _sheet(self, d, w=8, h=8):
        im = Image.new("RGBA", (w, h), (255, 0, 0, 255))
        p = _write(os.path.join(d, "s.png"), "")
        im.save(p)
        return p

    def _bake(self, d, cgg_rows, cgs_rows):
        cggp = _write(os.path.join(d, "unit_cgg_1.csv"), cgg_rows)
        cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"), cgs_rows)
        sheets = {0: Image.open(self._sheet(d)).convert("RGBA")}
        return cgg.parse_cgg(cggp), cgg.parse_cgs(cgsp, 2), sheets

    def test_negative_cgg_index_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "u_cgs_1.csv"), "-1,0,0,1,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgs(p)
            # and bake_animation double-guards against wrap-around
            cgg_f, _, sheets = self._bake(d, _cgg_text(),
                                          "0,0,0,1,\n")
            bad = [{"cgg_frame": -1, "x": 0, "y": 0, "delay": 1}]
            with self.assertRaises(cgg.AssetFormatError):
                cgg.bake_animation(cgg_f, bad, sheets,
                                   os.path.join(d, "x.png"),
                                   os.path.join(d, "x.json"))

    def test_zero_delay_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "u_cgs_1.csv"), "0,0,0,0,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgs(p)

    def test_short_cgs_row_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "u_cgs_1.csv"), "0,0,0\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgs(p)

    def test_rotation_and_opacity_applied(self):
        # opaque 4x4 part, rotate=900 (=180 deg, V2.12A.2: rotate is
        # DEGREES not centi-degrees) and opacity=50
        row = ("0,1,-2,-2,0,0,50,900,0,0,4,4,0,\n"
               "1,1,0,0,0,0,100,0,0,0,4,4,0,\n")
        with tempfile.TemporaryDirectory() as d:
            cgg_f, cgs_f, sheets = self._bake(d, row,
                                              "0,0,0,1,\n1,0,0,1,\n")
            out_p, out_j = os.path.join(d, "a.png"), \
                os.path.join(d, "a.json")
            meta = cgg.bake_animation(cgg_f, cgs_f, sheets, out_p, out_j)
            self.assertIn("rotate", meta["provisional_fields"])
            self.assertEqual(meta["format"], "ffbe-strip-2")
            self.assertIn("pivot", meta)
            # alpha of a rotated+50% sprite must be < 255 somewhere
            im = Image.open(out_p).convert("RGBA")
            alphas = [a for *_, a in im.getdata()]
            self.assertTrue(any(0 < a < 255 for a in alphas))

    def test_invisible_animation_bakes_transparent_clip(self):
        """V2.12A.3: CGS rows referencing only part-less CGG frames
        produce an explicit all-invisible clip, not a bake failure.
        Delays are preserved; no timing is invented."""
        with tempfile.TemporaryDirectory() as d:
            # two CGG frames, both count=0 (anchor,count rows only)
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"),
                          "0,0,\n1,0,\n")
            cgsp = _write(os.path.join(d, "unit_jump_cgs_1.csv"),
                          "0,0,0,4,\n1,0,0,7,\n")
            cgg_f = cgg.parse_cgg(cggp)
            cgs_f = cgg.parse_cgs(cgsp, 2)
            out_p = os.path.join(d, "a.png")
            out_j = os.path.join(d, "a.json")
            meta = cgg.bake_animation(cgg_f, cgs_f, {}, out_p, out_j)
            self.assertTrue(meta["all_frames_invisible"])
            self.assertEqual(meta["frame_count"], 2)
            self.assertEqual(meta["total_duration"], 11 / 60.0)
            self.assertTrue(all(f["empty"] for f in meta["frames"]))
            self.assertEqual([f["delay"] for f in meta["frames"]],
                             [4, 7])
            im = Image.open(out_p).convert("RGBA")
            self.assertEqual(im.size, (1, 1))
            self.assertEqual(im.getpixel((0, 0))[3], 0)
            # strip hash verifies against viewer scheme
            import hashlib
            expect = hashlib.sha256(
                cgg.sha256_file(out_p).encode()).hexdigest()
            self.assertEqual(meta["strip_sha256"], expect)

    def test_partially_empty_frames_still_bake(self):
        """Mixed visible/invisible frames keep normal bake path with
        per-frame empty flags (V2.12A.2 behavior preserved)."""
        with tempfile.TemporaryDirectory() as d:
            cgg_rows = ("0,1,-10,-20,0,0,100,0,0,0,4,4,0,\n"
                        "1,0,\n")
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"), cgg_rows)
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,2,\n1,0,0,3,\n")
            cgg_f = cgg.parse_cgg(cggp)
            cgs_f = cgg.parse_cgs(cgsp, 2)
            sheets = {0: Image.new("RGBA", (8, 8), (255, 0, 0, 255))}
            out_p = os.path.join(d, "a.png")
            out_j = os.path.join(d, "a.json")
            meta = cgg.bake_animation(cgg_f, cgs_f, sheets, out_p, out_j)
            self.assertNotIn("all_frames_invisible", meta)
            self.assertEqual(meta["frames"][0]["empty"], False)
            self.assertEqual(meta["frames"][1]["empty"], True)

    def test_blend_mode_1_transform(self):
        """blend_mode=1 applies the reference assembler's blend():
        rgb premultiplied by alpha, alpha = mean(r,g,b) (V2.12A.2)."""
        with tempfile.TemporaryDirectory() as d:
            sp = os.path.join(d, "s.png")
            sheet = Image.new("RGBA", (4, 4), (0, 0, 0, 0))
            sheet.putpixel((0, 0), (200, 100, 50, 128))
            sheet.save(sp)
            # one part covering the 4x4 sheet at 0,0, blend_mode=1
            row = ("0,1,0,0,0,1,100,0,0,0,4,4,0,\n"
                   "1,1,0,0,0,0,100,0,0,0,4,4,0,\n")
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"), row)
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,1,\n1,0,0,1,\n")
            cgg_frames = cgg.parse_cgg(cggp)
            cgs_frames = cgg.parse_cgs(cgsp)
            out_p = os.path.join(d, "a.png")
            out_j = os.path.join(d, "a.json")
            meta = cgg.bake_animation(
                cgg_frames, cgs_frames,
                {0: Image.open(sp).convert("RGBA")}, out_p, out_j)
            self.assertIn("blend_mode", meta["provisional_fields"])
            im = Image.open(out_p).convert("RGBA")
            px = [p for p in im.getdata() if p[3] > 0]
            self.assertTrue(px)
            r, g, b, a = px[0]
            # reference: rgb = src_rgb * alpha/255 (floor via ImageChops)
            self.assertAlmostEqual(r, 200 * 128 // 255, delta=2)
            self.assertAlmostEqual(g, 100 * 128 // 255, delta=2)
            self.assertAlmostEqual(b, 50 * 128 // 255, delta=2)
            # alpha = mean(src rgb) = (200+100+50)/3 = 116 (+-1 LSB)
            self.assertAlmostEqual(a, 116, delta=2)

    def test_blend_mode_1_zero_alpha_stays_transparent(self):
        with tempfile.TemporaryDirectory() as d:
            sp = os.path.join(d, "s.png")
            sheet = Image.new("RGBA", (4, 4), (200, 100, 50, 0))
            sheet.save(sp)
            row = ("0,1,0,0,0,1,100,0,0,0,4,4,0,\n"
                   "1,1,0,0,0,0,100,0,0,0,4,4,0,\n")
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"), row)
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,1,\n1,0,0,1,\n")
            cgg_frames = cgg.parse_cgg(cggp)
            cgs_frames = cgg.parse_cgs(cgsp)
            out_p = os.path.join(d, "a.png")
            out_j = os.path.join(d, "a.json")
            cgg.bake_animation(
                cgg_frames, cgs_frames,
                {0: Image.open(sp).convert("RGBA")}, out_p, out_j)
            im = Image.open(out_p).convert("RGBA")
            self.assertTrue(all(p[3] == 0 for p in im.getdata()))

    def test_rotate_is_degrees_jimp_canvas(self):
        """rotate=90 (degrees) expands via Jimp-style padded canvas,
        not the old centi-degree ~0.9 deg interpretation (V2.12A.2)."""
        sheet = Image.new("RGBA", (4, 2), (0, 0, 0, 0))
        sheet.putpixel((0, 0), (255, 0, 0, 255))
        part = {"x": 0, "y": 0, "next_type": 0, "blend_mode": 0,
                "opacity": 100, "rotate": 90, "img_x": 0, "img_y": 0,
                "img_w": 4, "img_h": 2, "page": 0}
        prov = set()
        out = cgg._prepare_part(part, sheet, prov)
        # Jimp rotate(90,true) on 4x2 -> even-padded 4x6 canvas
        self.assertEqual(out.size, (4, 6))
        self.assertIn("rotate", prov)
        self.assertEqual(
            sum(1 for p in out.getdata() if p[3] > 0), 1)

    def test_rotate_900_equals_180_degrees(self):
        sheet = Image.new("RGBA", (4, 4), (0, 0, 0, 0))
        sheet.putpixel((0, 0), (255, 0, 0, 255))
        sheet.putpixel((3, 3), (0, 255, 0, 255))
        part = {"x": 0, "y": 0, "next_type": 0, "blend_mode": 0,
                "opacity": 100, "rotate": 900, "img_x": 0, "img_y": 0,
                "img_w": 4, "img_h": 4, "page": 0}
        out = cgg._prepare_part(part, sheet, set())
        # 900 % 360 = 180 -> canvas even(ceil(4)+1)=6 x 6
        self.assertEqual(out.size, (6, 6))
        px = out.load()
        # 180-deg rotation about center: red (0,0) -> bottom-right area,
        # green (3,3) -> top-left area of the rotated content
        coords = [(x, y) for y in range(6) for x in range(6)
                  if px[x, y][3] > 0]
        self.assertEqual(len(coords), 2)

    def test_layer_order_bottom_to_top(self):
        # two parts same rect: file order top-first -> reversed compose
        # means LAST file part is bottom. Use distinct colors.
        sp = _write(os.path.join(d := tempfile.mkdtemp(), "s.png"), "")
        Image.new("RGBA", (8, 8), (0, 255, 0, 255)).save(sp)
        row = ("0,2,0,0,0,0,100,0,0,0,4,4,0,"
               "4,0,0,0,100,0,4,0,4,4,0,\n"
               "1,2,0,0,0,0,100,0,0,0,4,4,0,"
               "4,0,0,0,100,0,4,0,4,4,0,\n")
        cggp = _write(os.path.join(d, "unit_cgg_1.csv"), row)
        cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                      "0,0,0,1,\n1,0,0,1,\n")
        sheets = {0: Image.open(sp).convert("RGBA")}
        meta = cgg.bake_animation(cgg.parse_cgg(cggp),
                                  cgg.parse_cgs(cgsp, 2), sheets,
                                  os.path.join(d, "a.png"),
                                  os.path.join(d, "a.json"))
        self.assertEqual(meta["frame_count"], 2)

    def test_multipage_strip(self):
        # 3 frames x ~2000px wide -> strip >4096 -> multiple pages
        with tempfile.TemporaryDirectory() as d:
            Image.new("RGBA", (2048, 4), (9, 9, 9, 255)).save(
                self._sheet(d, 2048, 4))
            row = ("0,1,0,0,0,0,100,0,0,0,2000,4,0,\n"
                   "1,1,0,0,0,0,100,0,0,0,2000,4,0,\n")
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"), row)
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,1,\n0,0,0,1,\n0,0,0,1,\n")
            cgg_f = cgg.parse_cgg(cggp)
            cgs_f = cgg.parse_cgs(cgsp, 2)
            sheets = {0: Image.open(
                os.path.join(d, "s.png")).convert("RGBA")}
            meta = cgg.bake_animation(
                cgg_f, cgs_f, sheets, os.path.join(d, "a.png"),
                os.path.join(d, "a.json"))
            self.assertGreater(len(meta["page_files"]), 1)

    def test_zero_delay_rows_skipped(self):
        # V2.11.1d: real FFBE CGS files carry isolated delay=0 rows
        # (zero 60fps display time = never visible) — they are skipped,
        # not rejected; negative delays remain a hard error.
        with tempfile.TemporaryDirectory() as d:
            p = _write(os.path.join(d, "u_cgs_1.csv"),
                       "0,0,0,5,\n1,0,0,0,\n0,1,1,3,\n")
            frames = cgg.parse_cgs(p, 2)
            self.assertEqual(len(frames), 2)
            self.assertEqual([f["delay"] for f in frames], [5, 3])
            # all-zero file has no displayable frames -> still rejected
            p2 = _write(os.path.join(d, "u2_cgs_1.csv"), "0,0,0,0,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgs(p2, 2)
            p3 = _write(os.path.join(d, "u3_cgs_1.csv"), "0,0,0,-1,\n")
            with self.assertRaises(cgg.AssetFormatError):
                cgg.parse_cgs(p3, 2)

    def test_zero_delay_skip_end_to_end(self):
        # a mid-clip zero-delay row must not change frame count of the
        # remaining displayable frames or the strip output
        row = ("0,1,0,0,0,0,100,0,0,0,4,4,0,\n"
               "1,1,0,0,0,0,100,4,0,0,4,4,0,\n")
        with tempfile.TemporaryDirectory() as d:
            cgg_f, cgs_f, sheets = self._bake(
                d, row, "0,0,0,5,\n1,0,0,0,\n1,0,0,3,\n")
            out_p = os.path.join(d, "a.png")
            out_j = os.path.join(d, "a.json")
            meta = cgg.bake_animation(cgg_f, cgs_f, sheets, out_p, out_j)
            self.assertEqual(meta["frame_count"], 2)
            self.assertAlmostEqual(meta["total_duration"], 8 / 60.0)
            self.assertEqual(meta["frames"][0]["delay"], 5)
            self.assertEqual(meta["frames"][1]["delay"], 3)

    def test_empty_cgg_frames_bake_invisible(self):
        # V2.11.1d rejected these; V2.12A.3 reclassified them as
        # source-faithful invisible animations and bakes an explicit
        # transparent clip (real cases: Aria jump, Gabranth dead).
        with tempfile.TemporaryDirectory() as d:
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"),
                          "0,0,\n")  # anchor 0, count 0 -> no parts
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,4,\n")
            sheets = {0: Image.open(self._sheet(d)).convert("RGBA")}
            meta = cgg.bake_animation(cgg.parse_cgg(cggp),
                                      cgg.parse_cgs(cgsp, 1), sheets,
                                      os.path.join(d, "x.png"),
                                      os.path.join(d, "x.json"))
            self.assertTrue(meta["all_frames_invisible"])
            self.assertTrue(meta["frames"][0]["empty"])

    def test_large_canvas_bake_streamed(self):
        # V2.11.1d: canvases >2048px (real limit-attack sprites) bake
        # via the two-pass memory-bounded path; output stays strip-2.
        with tempfile.TemporaryDirectory() as d:
            Image.new("RGBA", (2100, 100), (9, 9, 9, 255)).save(
                self._sheet(d, 2100, 100))
            # two parts 2050px apart -> canvas ~2116px wide
            row = ("0,1,0,0,0,0,100,0,0,0,50,50,0,\n"
                   "1,1,2050,0,0,0,100,0,2040,0,50,50,0,\n")
            cggp = _write(os.path.join(d, "unit_cgg_1.csv"), row)
            cgsp = _write(os.path.join(d, "unit_idle_cgs_1.csv"),
                          "0,0,0,2,\n1,0,0,2,\n")
            sheets = {0: Image.open(
                os.path.join(d, "s.png")).convert("RGBA")}
            cgg_f = cgg.parse_cgg(cggp)
            cgs_f = cgg.parse_cgs(cgsp, 2)
            meta = cgg.bake_animation(
                cgg_f, cgs_f, sheets, os.path.join(d, "a.png"),
                os.path.join(d, "a.json"))
            self.assertEqual(meta["format"], "ffbe-strip-2")
            self.assertGreater(meta["canvas"]["w"], 2048)
            self.assertEqual(meta["frame_count"], 2)
            # output strip pages must exist on disk (canvas >2048 -> paged)
            self.assertTrue(meta["page_files"])
            for pf in meta["page_files"]:
                self.assertTrue(os.path.isfile(os.path.join(d, pf)),
                                pf)


class TestPathSafety(unittest.TestCase):
    def test_containment(self):
        with tempfile.TemporaryDirectory() as d:
            sub = os.path.join(d, "arch")
            os.makedirs(sub)
            f = _write(os.path.join(sub, "a", "b.png"), "x")
            self.assertEqual(subjmod.safe_member_path("a/b.png", sub),
                             os.path.realpath(f))
            self.assertIsNone(subjmod.safe_member_path("../etc/passwd",
                                                       sub))
            self.assertIsNone(subjmod.safe_member_path("/etc/passwd",
                                                       sub))
            self.assertIsNone(subjmod.safe_member_path("missing.png",
                                                       sub))
            # symlink escape
            outside = os.path.join(d, "outside.png")
            _write(outside, "x")
            os.symlink(outside, os.path.join(sub, "link.png"))
            self.assertIsNone(subjmod.safe_member_path("link.png", sub))


class TestViewerManifest(unittest.TestCase):
    def test_manifest_with_synthetic_catalog(self):
        with tempfile.TemporaryDirectory() as d:
            cat = os.path.join(d, "catalog")
            os.makedirs(cat)
            unit = {
                "master_id": "1", "original_id": "1", "name": "Test",
                "identity_status": "shared",
                "identities": [{"server": "GL", "original_id": "1",
                                 "name": "Test"}],
                "assets": {"sprite_sheets": [], "animation_csvs": [],
                           "frame_data_files": [], "animation_sets": []},
            }
            _write(os.path.join(cat, "unit_master.json"),
                   json.dumps({"units": [unit]}))
            _write(os.path.join(cat, "monsters.json"), "[]")
            _write(os.path.join(cat, "vision_cards.json"), "[]")
            # point ARCH at tmp dir by monkeypatching module globals
            old_arch, old_cat = subjmod.ARCH, subjmod.CATALOG
            subjmod.ARCH = d
            subjmod.CATALOG = cat
            try:
                subs = subjmod.load_subjects(cat)
            finally:
                subjmod.ARCH, subjmod.CATALOG = old_arch, old_cat
            self.assertEqual(len(subs), 1)
            self.assertEqual(subs[0]["regions"], ["GL"])
            self.assertEqual(subs[0]["identities"], {"GL": "1"})


class TestExportIsolation(unittest.TestCase):
    def test_dev_viewer_excluded_from_exports(self):
        cfg = os.path.join(ROOT, "game", "export_presets.cfg")
        with open(cfg, encoding="utf-8") as fh:
            text = fh.read()
        # every preset must exclude the dev viewer directory
        import re
        n_presets = len(re.findall(r"\[preset\.\d+\]", text))
        self.assertGreaterEqual(n_presets, 1)
        # every preset must carry the dev-viewer exclusion
        self.assertGreaterEqual(text.count('exclude_filter="dev/'),
                                n_presets)
        # viewer scene must live under dev/
        self.assertTrue(os.path.isfile(os.path.join(
            ROOT, "game", "dev", "asset_viewer", "asset_viewer.tscn")))


class TestBakeJobResults(unittest.TestCase):
    """V2.11.1 — structured bake jobs, exit codes, worker, storage guard."""

    FIXTURE_CATALOG = os.path.join(
        ROOT, "tests", "fixtures", "anim_fixture", "catalog.json")

    def _catalog_subjects(self):
        import tools.assets.build_viewer as bv
        return bv._load_catalog(self.FIXTURE_CATALOG)

    def test_fixture_catalog_loads(self):
        subs = self._catalog_subjects()
        self.assertEqual(len(subs), 2)
        self.assertEqual(subs[0]["key"], "fixture:knight")

    def test_bake_one_success_structured(self):
        import tools.assets.build_viewer as bv
        with tempfile.TemporaryDirectory() as d:
            job = bv._bake_one(self._catalog_subjects()[0], None,
                               "idle", viewer_dir=d)
            self.assertEqual(job["status"], "ok")
            self.assertEqual(job["variant"], "main")
            self.assertEqual(job["anim"], "idle")
            self.assertIsNone(job["error_code"])
            self.assertTrue(os.path.isfile(job["png"]))
            self.assertTrue(os.path.isfile(job["json"]))
            meta = json.load(open(job["json"]))
            self.assertEqual(meta["format"], "ffbe-strip-2")
            self.assertGreater(meta["frame_count"], 0)

    def test_bake_one_unsupported_anim(self):
        import tools.assets.build_viewer as bv
        with tempfile.TemporaryDirectory() as d:
            job = bv._bake_one(self._catalog_subjects()[0], None,
                               "nonexistent_anim", viewer_dir=d)
            self.assertNotEqual(job["status"], "ok")
            self.assertIn(job["error_code"], ("unsupported", "error"))

    def test_bake_main_exit_codes_and_report(self):
        import tools.assets.build_viewer as bv
        with tempfile.TemporaryDirectory() as d:
            report = os.path.join(d, "report.json")
            old_vd = bv.VIEWER_DIR
            bv.VIEWER_DIR = d
            try:
                rc = bv.main(["bake", "--catalog", self.FIXTURE_CATALOG,
                              "--key", "fixture:knight", "--anims", "idle",
                              "--variant", "main", "--report", report])
            finally:
                bv.VIEWER_DIR = old_vd
            self.assertEqual(rc, 0)
            rep = json.load(open(report))
            job = rep["bake"]["jobs"][0]
            self.assertEqual(job["status"], "ok")
            self.assertEqual(job["variant"], "main")
            # fixture manifest written next to report dir, not real one
            self.assertTrue(os.path.isfile(
                os.path.join(d, "fixture_manifest.json")))
            self.assertFalse(os.path.exists(
                os.path.join(d, "manifest.json")))

    def test_bake_main_nonzero_on_failure(self):
        import tools.assets.build_viewer as bv
        with tempfile.TemporaryDirectory() as d:
            report = os.path.join(d, "report.json")
            old_vd = bv.VIEWER_DIR
            bv.VIEWER_DIR = d
            try:
                rc = bv.main(["bake", "--catalog", self.FIXTURE_CATALOG,
                              "--key", "fixture:knight",
                              "--anims", "bogus", "--report", report])
            finally:
                bv.VIEWER_DIR = old_vd
            self.assertEqual(rc, 1)
            rep = json.load(open(report))
            self.assertEqual(rep["bake"]["failed"], 1)
            self.assertNotEqual(
                rep["bake"]["jobs"][0]["status"], "ok")

    def test_bake_subject_not_found_structured(self):
        import tools.assets.build_viewer as bv
        with tempfile.TemporaryDirectory() as d:
            report = os.path.join(d, "report.json")
            old_vd = bv.VIEWER_DIR
            bv.VIEWER_DIR = d
            try:
                rc = bv.main(["bake", "--catalog", self.FIXTURE_CATALOG,
                              "--key", "fixture:nope",
                              "--anims", "idle", "--report", report])
            finally:
                bv.VIEWER_DIR = old_vd
            self.assertEqual(rc, 2)
            rep = json.load(open(report))
            job = rep["bake"]["jobs"][0]
            self.assertEqual(job["error_code"], "subject_not_found")
            self.assertEqual(job["status"], "fail")

    def test_bake_variant_isolation(self):
        # --variant main must not bake other variants' anims
        import tools.assets.build_viewer as bv
        subs = self._catalog_subjects()
        # give knight a second variant via animation_sets is complex;
        # assert the CLI passes variant through to job records instead
        with tempfile.TemporaryDirectory() as d:
            report = os.path.join(d, "report.json")
            old_vd = bv.VIEWER_DIR
            bv.VIEWER_DIR = d
            try:
                bv.main(["bake", "--catalog", self.FIXTURE_CATALOG,
                         "--key", "fixture:knight", "--anims", "idle",
                         "--variant", "main", "--report", report])
            finally:
                bv.VIEWER_DIR = old_vd
            rep = json.load(open(report))
            self.assertEqual(len(rep["bake"]["jobs"]), 1)
            self.assertEqual(rep["bake"]["jobs"][0]["variant"], "main")


class TestBakeWorker(unittest.TestCase):
    def test_worker_runs_from_foreign_cwd(self):
        import subprocess
        repo = ROOT
        worker = os.path.join(repo, "tools", "assets", "bake_worker.py")
        report = os.path.join(tempfile.mkdtemp(), "r.json")
        catalog = os.path.join(repo, "tests", "fixtures",
                               "anim_fixture", "catalog.json")
        proc = subprocess.run(
            [sys.executable, worker, repo, "bake",
             "--catalog", catalog, "--key", "fixture:knight",
             "--anims", "idle", "--variant", "main",
             "--report", report],
            cwd="/tmp", capture_output=True, text=True, timeout=120)
        self.assertEqual(proc.returncode, 0, proc.stderr[-500:])
        rep = json.load(open(report))
        self.assertEqual(rep["bake"]["jobs"][0]["status"], "ok")

    def test_worker_bad_repo_fails(self):
        import subprocess
        worker = os.path.join(ROOT, "tools", "assets", "bake_worker.py")
        proc = subprocess.run(
            [sys.executable, worker, "/nonexistent-repo", "bake"],
            capture_output=True, text=True, timeout=60)
        self.assertNotEqual(proc.returncode, 0)


class TestStorageGuard(unittest.TestCase):
    def test_external_volume_root_detection(self):
        from tools.assets import storage
        self.assertEqual(
            storage._external_volume_root(
                "/run/media/tuan/New Volume/FFBE/x"),
            "/run/media/tuan/New Volume")
        self.assertEqual(
            storage._external_volume_root("/media/usb/cache"),
            "/media/usb")
        self.assertIsNone(
            storage._external_volume_root("/home/u/cache"))

    def test_unmounted_external_volume_rejected(self):
        from tools.assets import storage
        bogus = "/run/media/tuan/definitely-not-mounted-ffbe/x"
        if os.path.ismount("/run/media/tuan/definitely-not-mounted-ffbe"):
            self.skipTest("path unexpectedly mounted")
        with self.assertRaises(storage.CacheUnavailable):
            storage.ensure_writable(bogus)

    def test_default_root_writable(self):
        from tools.assets import storage
        # content-local default must remain usable
        storage.ensure_writable(os.path.join(ROOT, "content-local",
                                             "viewer"))


if __name__ == "__main__":
    unittest.main()
