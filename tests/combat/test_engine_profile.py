"""V2.12A.1 engine-ready profile tests (synthetic fixtures)."""

import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, ROOT)

from tools.combat import engine_profile, schema


def _rec(entity="CombatUnit", rid="unit:GL:1@base", region="GL",
         record_class="canonical", combat=None, decoder=None,
         provider="aenigmatic-gl"):
    return {
        "schema_version": schema.COMBAT_SCHEMA_VERSION,
        "entity": entity, "id": rid, "region": region,
        "record_class": record_class,
        "provenance": {"provider": provider, "revision": "1",
                       "source": "s", "record_class": record_class,
                       "original": True},
        "source_ids": {}, "combat": combat or {},
        "native_fields": {},
        "decoder": decoder or {"status": "structural"},
    }


class TestEvaluate(unittest.TestCase):
    def test_eligible_canonical(self):
        rec = _rec(combat={"rarity": 5})
        ok, reasons, eng = engine_profile.evaluate(rec, {rec["id"]})
        self.assertTrue(ok)
        self.assertEqual(reasons, [])
        self.assertTrue(eng["eligible"])
        self.assertEqual(eng["completeness"], 1.0)

    def test_rejects_research(self):
        rec = _rec(record_class="research")
        ok, reasons, eng = engine_profile.evaluate(rec, {rec["id"]})
        self.assertFalse(ok)
        self.assertIn("research_class", reasons)

    def test_rejects_opaque(self):
        rec = _rec(decoder={"status": "opaque_preserved"})
        ok, reasons, _ = engine_profile.evaluate(rec, {rec["id"]})
        self.assertFalse(ok)
        self.assertIn("opaque_decoder", reasons)

    def test_rejects_unresolved(self):
        rec = _rec(combat={"unit_ref": {"$unresolved": "no link"}})
        ok, reasons, _ = engine_profile.evaluate(rec, {rec["id"]})
        self.assertFalse(ok)
        self.assertTrue(any(r.startswith("unresolved_fields")
                            for r in reasons))

    def test_rejects_dangling_ref(self):
        rec = _rec(entity="CombatUnitForm",
                   rid="unitform:GL:1@base",
                   combat={"unit_ref": "unit:GL:999@base",
                           "form_kind": "base"})
        ok, reasons, _ = engine_profile.evaluate(rec, {rec["id"]})
        self.assertFalse(ok)
        self.assertTrue(any(r.startswith("dangling_refs")
                            for r in reasons))

    def test_ref_list_checked(self):
        rec = _rec(entity="CombatEnemy", rid="enemy:GL:1@base",
                   combat={"skillset_refs": ["enemyskill:GL:1@base",
                                              "enemyskill:GL:2@base"]})
        ok, reasons, _ = engine_profile.evaluate(
            rec, {rec["id"], "enemyskill:GL:1@base"})
        self.assertFalse(ok)
        self.assertTrue(any("dangling_refs" in r for r in reasons))

    def test_supported_mechanics_extracted(self):
        rec = _rec(decoder={"status": "partial", "effects": {
            "effects": [
                {"opcode": [1, 1, 41], "opcode_key": "1,1,41",
                 "params": [30], "raw": [1, 1, 41, [30]],
                 "semantics": ["fixed damage"],
                 "confidence": "VERIFIED_CROSS_SOURCE",
                 "status": "decoded"},
                {"opcode": [0, 3, 999], "opcode_key": "0,3,999",
                 "params": [1], "raw": [0, 3, 999, [1]],
                 "confidence": "UNKNOWN", "status": "unknown_opcode"}],
            "unknown_opcodes": ["0,3,999"]}})
        ok, _, eng = engine_profile.evaluate(rec, {rec["id"]})
        self.assertTrue(ok)
        self.assertIn("fixed damage", eng["mechanics"])
        self.assertEqual(eng["unknown_opcode_count"], 1)
        self.assertEqual(eng["confidence_histogram"]
                         ["VERIFIED_CROSS_SOURCE"], 1)


class TestBuild(unittest.TestCase):
    def test_build_writes_only_eligible(self):
        with tempfile.TemporaryDirectory() as tmp:
            canon = os.path.join(tmp, "canonical")
            os.makedirs(canon)
            good = _rec(combat={"rarity": 5})
            bad = _rec(rid="unit:GL:2@base", record_class="research")
            with open(os.path.join(canon, "CombatUnit.jsonl"), "w") as f:
                for r in (good, bad):
                    f.write(json.dumps(r) + "\n")
            eng_dir = os.path.join(tmp, "engine")
            summary = engine_profile.build(canon, eng_dir)
            self.assertEqual(summary["eligible"], 1)
            self.assertEqual(summary["rejected"], 1)
            ids = [json.loads(l)["id"] for l in open(
                os.path.join(eng_dir, "CombatUnit.jsonl"))]
            self.assertEqual(ids, ["unit:GL:1@base"])
            self.assertTrue(os.path.exists(
                os.path.join(eng_dir, "summary.json")))
            self.assertTrue(os.path.exists(
                os.path.join(eng_dir, "coverage.json")))


if __name__ == "__main__":
    unittest.main()
