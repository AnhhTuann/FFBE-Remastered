"""Tests for the V2.04 mechanics registry tool and data."""

import os
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "research"))

import mechanics_registry as mr  # noqa: E402

REGISTRY = os.path.join(
    ROOT, "docs", "v2", "research", "original-ffbe",
    "mechanics_registry.json",
)


class RegistryDataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.doc = mr.load(REGISTRY)

    def test_registry_validates(self) -> None:
        self.assertEqual(mr.validate(self.doc), [])

    def test_ids_unique(self) -> None:
        ids = [m["id"] for m in self.doc["mechanics"]]
        self.assertEqual(len(ids), len(set(ids)))

    def test_origin_verification_separation(self) -> None:
        # Adaptations/extensions must never masquerade as original rules.
        for m in self.doc["mechanics"]:
            if m["origin"] != "ORIGINAL_RULE":
                self.assertNotEqual(
                    m["verification"], "VERIFIED",
                    f"{m['id']} non-original marked VERIFIED")

    def test_elvlin_rates_not_verified_retail(self) -> None:
        gacha = [m for m in self.doc["mechanics"]
                 if m["subsystem"] == "gacha"]
        self.assertTrue(gacha)
        self.assertTrue(all(m["verification"] != "VERIFIED"
                            for m in gacha))

    def test_sm_ev_requirements_covered(self) -> None:
        subs = {m["subsystem"] for m in self.doc["mechanics"]}
        self.assertIn("gacha", subs)
        self.assertIn("events", subs)


class ValidatorTests(unittest.TestCase):
    def _m(self, **over):
        base = {k: "x" for k in mr.REQUIRED}
        base.update({"sources": [{"ref": "s", "class": "shipped_data"}],
                     "origin": "ORIGINAL_RULE",
                     "verification": "PARTIAL"})
        base.update(over)
        return base

    def test_missing_field(self):
        m = self._m()
        del m["formula_or_rule"]
        self.assertTrue(any("formula_or_rule" in e
                            for e in mr.validate({"mechanics": [m]})))

    def test_bad_origin(self):
        self.assertTrue(mr.validate({"mechanics": [self._m(
            origin="KIND_OF_ORIGINAL")]}))

    def test_unverified_needs_unresolved(self):
        errs = mr.validate({"mechanics": [self._m(
            verification="UNVERIFIED", unresolved="")]})
        self.assertTrue(any("unresolved" in e for e in errs))

    def test_generic_source_string_rejected(self):
        errs = mr.validate({"mechanics": [self._m(sources=["s"])]})
        self.assertTrue(any("sources[0]" in e for e in errs))

    def test_bad_source_class_rejected(self):
        errs = mr.validate({"mechanics": [self._m(sources=[
            {"ref": "x", "class": "vibes"}])]})
        self.assertTrue(any("sources[0]" in e for e in errs))

    def test_verified_fails_closed(self):
        # VERIFIED with only community evidence must fail.
        errs = mr.validate({"mechanics": [self._m(
            verification="VERIFIED",
            sources=[{"ref": "wiki", "class": "community_wiki"}])]})
        self.assertTrue(any("VERIFIED lacks direct-evidence" in e
                            for e in errs))
        # VERIFIED with shipped data passes.
        self.assertEqual(mr.validate({"mechanics": [self._m(
            verification="VERIFIED")]}, ), [])

    def test_duplicate_id(self):
        errs = mr.validate({"mechanics": [self._m(), self._m()]})
        self.assertTrue(any("duplicate" in e for e in errs))


class QueryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.doc = mr.load(REGISTRY)

    def test_stats_shape(self):
        s = mr.stats(self.doc)
        self.assertEqual(s["total"], len(self.doc["mechanics"]))
        self.assertEqual(sum(s["by_verification"].values()), s["total"])

    def test_query_bounded(self):
        rows = mr.query(self.doc, limit=3)
        self.assertEqual(len(rows), 3)

    def test_query_unverified(self):
        rows = mr.query(self.doc, verification="UNVERIFIED")
        self.assertTrue(rows)
        self.assertTrue(all(m["verification"] == "UNVERIFIED"
                            for m in rows))


if __name__ == "__main__":
    unittest.main()
