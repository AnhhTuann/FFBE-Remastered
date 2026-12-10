"""Cache-isolation regression for destructive Asset Viewer test drivers.

V2.11.2 incident: ``bake_regression_test.gd`` ran without an isolated
cache root, so its fixture cleanup deleted baked clips inside the real
SSD viewer cache. These tests enforce — structurally — that every
destructive test driver:

* computes production content roots (config.json content_root +
  ``content-local/viewer``),
* fails closed (``quit(1)``) when the effective cache dir or
  ``--viewer-dir`` overlaps a production root,
* clears an inherited ``FFBE_CACHE_ROOT`` so ``FFBE_VIEWER_DIR`` wins.
"""
import os
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
VIEWER_TESTS = os.path.join(ROOT, "game", "dev", "asset_viewer")

DESTRUCTIVE_DRIVERS = [
    "bake_regression_test.gd",
    "asset_manager_test.gd",
]


def _src(name):
    with open(os.path.join(VIEWER_TESTS, name), encoding="utf8") as fh:
        return fh.read()


class TestCacheIsolation(unittest.TestCase):
    def test_destructive_drivers_have_production_guard(self):
        for name in DESTRUCTIVE_DRIVERS:
            src = _src(name)
            self.assertIn("_production_roots", src, name)
            self.assertIn("_is_production", src, name)
            self.assertIn("content-local/viewer", src, name)
            self.assertIn("quit(1)", src, name)

    def test_destructive_drivers_isolate_cache_root(self):
        for name in DESTRUCTIVE_DRIVERS:
            src = _src(name)
            self.assertIn("FFBE_VIEWER_DIR", src, name)
            self.assertIn('OS.set_environment("FFBE_CACHE_ROOT", "")',
                          src, name)

    def test_bake_regression_defaults_to_tmp(self):
        src = _src("bake_regression_test.gd")
        self.assertIn("/tmp/ffbe_bake_regression", src)
        self.assertIn("--viewer-dir=", src)


if __name__ == "__main__":
    unittest.main()
