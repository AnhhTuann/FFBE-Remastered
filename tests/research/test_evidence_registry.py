"""Tests for the V2.03 evidence registry tool and data."""

import json
import os
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "research"))

import evidence_registry  # noqa: E402

REGISTRY = os.path.join(
    ROOT, "docs", "v2", "research", "exvius-offline", "evidence_registry.json"
)


class RegistryDataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.doc = evidence_registry.load(REGISTRY)

    def test_registry_validates(self) -> None:
        self.assertEqual(evidence_registry.validate(self.doc), [])

    def test_ids_unique_and_prefixed(self) -> None:
        ids = [c["id"] for c in self.doc["claims"]]
        self.assertEqual(len(ids), len(set(ids)))
        for cid in ids:
            self.assertIn("-", cid)

    def test_revision_pinned(self) -> None:
        revs = {c["revision"] for c in self.doc["claims"]
                if c["revision"] != "n/a"}
        self.assertEqual(revs, {"34d9971"})

    def test_status_distribution_honest(self) -> None:
        statuses = {c["status"] for c in self.doc["claims"]}
        # Must not contain only confirmed statuses — gaps must be visible.
        self.assertTrue(statuses & {"UNVERIFIED", "HYPOTHESIS",
                                    "UNAVAILABLE"})

    def test_gacha_rates_not_claimed_original(self) -> None:
        gacha = [c for c in self.doc["claims"]
                 if c["subsystem"] == "gacha"]
        self.assertTrue(any("rates are ours" in c["summary"]
                            for c in gacha))
        # No claim may assert retail-accurate rates as confirmed.
        for c in gacha:
            if c["status"] == "SOURCE_CONFIRMED":
                self.assertNotIn("retail rate", c["summary"].lower())


class ValidatorTests(unittest.TestCase):
    def _claim(self, **over) -> dict:
        base = {
            "id": "X-01", "subsystem": "s", "source_url": "u",
            "revision": "r", "source_ref": "f", "summary": "sum",
            "origin": "original", "status": "DOCUMENTED",
            "uncertainty": "", "rights": "n/a",
        }
        base.update(over)
        return base

    def test_missing_field_flagged(self) -> None:
        doc = {"claims": [self._claim()]}
        del doc["claims"][0]["summary"]
        self.assertTrue(any("summary" in e
                            for e in evidence_registry.validate(doc)))

    def test_bad_status_flagged(self) -> None:
        doc = {"claims": [self._claim(status="PROBABLY_FINE")]}
        self.assertTrue(evidence_registry.validate(doc))

    def test_unverified_requires_uncertainty(self) -> None:
        doc = {"claims": [self._claim(status="UNVERIFIED", uncertainty="")]}
        self.assertTrue(any("uncertainty" in e
                            for e in evidence_registry.validate(doc)))

    def test_source_confirmed_requires_ref(self) -> None:
        doc = {"claims": [self._claim(status="SOURCE_CONFIRMED",
                                      source_ref="")]}
        self.assertTrue(any("source_ref" in e
                            for e in evidence_registry.validate(doc)))

    def test_duplicate_id_flagged(self) -> None:
        doc = {"claims": [self._claim(), self._claim()]}
        self.assertTrue(any("duplicate" in e
                            for e in evidence_registry.validate(doc)))


class QueryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.doc = evidence_registry.load(REGISTRY)

    def test_query_by_status(self) -> None:
        rows = evidence_registry.query(self.doc, "UNVERIFIED", None, None)
        self.assertEqual(len(rows), 4)
        self.assertTrue(all(r["status"] == "UNVERIFIED" for r in rows))

    def test_query_by_subsystem(self) -> None:
        rows = evidence_registry.query(self.doc, None, "gacha", None, 100)
        self.assertEqual(len(rows), 9)

    def test_query_bounded(self) -> None:
        rows = evidence_registry.query(self.doc, None, None, None, limit=5)
        self.assertEqual(len(rows), 5)

    def test_stats_shape(self) -> None:
        s = evidence_registry.stats(self.doc)
        self.assertEqual(s["total"], len(self.doc["claims"]))
        self.assertEqual(sum(s["by_status"].values()), s["total"])


if __name__ == "__main__":
    unittest.main()
