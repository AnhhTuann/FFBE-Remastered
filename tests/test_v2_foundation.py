"""V2.09 foundation regression tests (project-owned files only)."""

import hashlib
import json
import os
import re
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GAME = os.path.join(ROOT, "game")
V2 = os.path.join(GAME, "v2")


class TestProjectConfig(unittest.TestCase):
    def setUp(self):
        self.proj = open(os.path.join(GAME, "project.godot")).read()

    def test_main_scene_is_v2(self):
        self.assertIn('run/main_scene="res://v2/app/v2_boot.tscn"',
                      self.proj)
        self.assertNotIn('run/main_scene="res://scenes/boot/boot.tscn"',
                         self.proj)

    def test_v2_autoload_registered(self):
        self.assertIn('V2="*res://v2/core/v2_app.gd"', self.proj)

    def test_reference_resolution_1080p(self):
        self.assertIn("window/size/viewport_width=1920", self.proj)
        self.assertIn("window/size/viewport_height=1080", self.proj)


class TestCrimsonTheme(unittest.TestCase):
    def test_palette_tokens(self):
        src = open(os.path.join(V2, "ui", "crimson_theme.gd")).read()
        for token in ["160F13", "291A21", "572735", "CD8E6C", "F4E5DF"]:
            self.assertIn(token, src)
        # no blue/navy primary tokens
        self.assertNotIn("1E3A8A", src)
        self.assertNotIn("0B1B3F", src)

    def test_fonts_bundled(self):
        for f in ["NotoSans-Regular.ttf", "NotoSans-Bold.ttf",
                  "NotoSerif-Regular.ttf", "NotoSerif-Bold.ttf"]:
            p = os.path.join(V2, "ui", f)
            self.assertTrue(os.path.isfile(p), f)
            self.assertGreater(os.path.getsize(p), 100_000)


class TestScreensExist(unittest.TestCase):
    def test_required_screens(self):
        for s in ["title_screen", "home_screen", "settings_screen",
                  "save_select_screen"]:
            self.assertTrue(os.path.isfile(
                os.path.join(V2, "screens", s + ".gd")), s)

    def test_v1_boot_preserved(self):
        self.assertTrue(os.path.isfile(
            os.path.join(GAME, "scenes", "boot", "boot.tscn")))


class TestSyntheticPack(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.join(V2, "data", "synthetic_pack")
        self.manifest = json.load(
            open(os.path.join(self.dir, "manifest.json")))
        self.pack = json.load(open(os.path.join(self.dir, "pack.json")))

    def test_manifest_contract(self):
        self.assertEqual(self.manifest["schema_version"], 1)
        self.assertEqual(
            self.manifest["rights"]["owner"], "project_owned")

    def test_checksum_matches(self):
        raw = open(os.path.join(self.dir, "pack.json"), "rb").read()
        # sha256 is the integrity contract (V2.10)
        self.assertEqual(
            self.manifest["pack_sha256"],
            hashlib.sha256(raw).hexdigest())
        self.assertEqual(self.manifest["pack_md5"],
                         hashlib.md5(raw).hexdigest())

    def test_references_resolve(self):
        ids = set()
        for section in ["units", "unitforms", "abilities",
                        "equipment", "items"]:
            for row in self.pack.get(section, []):
                ids.add(row["id"])
        for u in self.pack["units"]:
            for ref in u.get("abilities", []) + \
                    [u.get("leader_skill", "")]:
                if ref:
                    self.assertIn(ref, ids, ref)
            for icon in [u.get("icon", "")]:
                if icon:
                    self.assertTrue(os.path.isfile(
                        os.path.join(self.dir, icon)), icon)

    def test_no_third_party_content(self):
        # synthetic ids must not collide with real FFBE native ids
        # canonical ids kind:REGION:native[@form] with CUSTOM region
        import re
        pat = re.compile(
            r"^(unit|unitform|ability|equipment|item):CUSTOM:[A-Za-z0-9_.\-]+"
            r"(@[A-Za-z0-9_.\-]+)?$")
        for section in ["units", "unitforms", "abilities",
                        "equipment", "items"]:
            for row in self.pack.get(section, []):
                self.assertRegex(str(row["id"]), pat)


class TestStatContract(unittest.TestCase):
    def setUp(self):
        self.pack = json.load(open(os.path.join(
            V2, "data", "synthetic_pack", "pack.json")))

    def test_six_core_stats(self):
        for f in self.pack["unitforms"]:
            self.assertEqual(
                sorted(f["stats"].keys()),
                ["atk", "def", "hp", "mag", "mp", "spr"])
            self.assertIn("growth", f)

    def test_form_relationships(self):
        kinds = {f["id"]: f.get("form_kind", "")
                 for f in self.pack["unitforms"]}
        self.assertIn("neo_vision", kinds.values())
        self.assertIn("brave_shift", kinds.values())
        for f in self.pack["unitforms"]:
            if f.get("awakening_of"):
                self.assertIn(f["awakening_of"], kinds)


class TestExportIsolation(unittest.TestCase):
    def test_dev_viewer_still_excluded(self):
        cfg = open(os.path.join(GAME, "export_presets.cfg")).read()
        n = len(re.findall(r"\[preset\.\d+\]", cfg))
        self.assertGreaterEqual(
            cfg.count('exclude_filter="dev/'), n)


if __name__ == "__main__":
    unittest.main()
