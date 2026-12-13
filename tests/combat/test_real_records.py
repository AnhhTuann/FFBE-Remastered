"""V2.12A real-record validation (CKR, Brave Shift, enemies, multihit).

Skipped when the local canonical combat output is absent (CI has no
restricted data). Uses only already-converted canonical JSONL.
"""

import json
import os
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, ROOT)

from tools.combat import schema

CANON = os.path.join(ROOT, "content-local", "combat", "canonical")
CKR_IDS = ("unitform:GL:100044807@base", "unitform:GL:100044817@base")
CKR_UNIT = "unit:GL:100044807@base"


def _exists(name):
    return os.path.exists(os.path.join(CANON, name))


def _find(entity_file, pred, limit=5):
    out = []
    path = os.path.join(CANON, entity_file)
    if not os.path.exists(path):
        return out
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            r = json.loads(line)
            if pred(r):
                out.append(r)
                if len(out) >= limit:
                    break
    return out


@unittest.skipUnless(_exists("CombatUnitForm.jsonl"),
                     "canonical combat output not built")
class TestRealRecords(unittest.TestCase):
    def test_ckr_unitform_brave_shift_and_lb(self):
        forms = _find("CombatUnitForm.jsonl",
                      lambda r: r["id"] in CKR_IDS)
        self.assertEqual(len(forms), 2)
        for f in forms:
            c = f["combat"]
            self.assertEqual(c.get("brave_shift_ref"),
                             "braveshift:GL:41@base")
            self.assertTrue(c.get("limitburst_ref", "")
                            .startswith("limitburst:GL:"))
            # CKR basic attack: 6 hits
            hs = (c.get("attack") or {}).get("hit_sequence") or {}
            self.assertEqual(hs.get("hit_count"), 6)
            self.assertEqual(hs.get("confidence"), "PROVISIONAL")
            self.assertEqual(schema.validate_record(
                "CombatUnitForm", f), [])

    def test_ckr_unit_record(self):
        units = _find("CombatUnit.jsonl",
                      lambda r: r["id"] == CKR_UNIT)
        self.assertEqual(len(units), 1)
        self.assertEqual(schema.validate_record("CombatUnit", units[0]),
                         [])
        # provenance must point at aenigmatic GL source
        self.assertEqual(units[0]["provenance"]["provider"],
                         "aenigmatic-gl")

    def test_multihit_ability_real(self):
        # find any GL active ability with hit_count > 1
        def _hits(r):
            hc = ((r.get("combat", {}).get("damage", {})
                   .get("hit_sequence", {}) or {}).get("hit_count"))
            return hc if isinstance(hc, int) else 0
        hits = _find("CombatAbility.jsonl", lambda r: _hits(r) > 3,
                     limit=3)
        self.assertGreaterEqual(len(hits), 1)
        for h in hits:
            self.assertEqual(schema.validate_record(
                "CombatAbility", h), [])
            dec = h.get("decoder", {}).get("effects", {})
            # raw params always preserved for every decoded effect
            for e in dec.get("effects", []):
                self.assertIn("raw", e)
                self.assertIn("params", e)

    def test_enemy_records_have_skillsets(self):
        enemies = _find("CombatEnemy.jsonl",
                        lambda r: r.get("combat", {}).get("skillset_refs"),
                        limit=3)
        self.assertGreaterEqual(len(enemies), 1)
        for e in enemies:
            for ref in e["combat"]["skillset_refs"]:
                self.assertTrue(ref.startswith("enemyskill:"))

    def test_no_cross_provider_id_collision_in_output(self):
        # A canonical id may repeat only for true duplicate rows from the
        # SAME (provider, source); different providers must never share
        # an id. Sample first 20k CombatUnit rows.
        by_id = {}
        path = os.path.join(CANON, "CombatUnit.jsonl")
        with open(path, encoding="utf-8") as fh:
            for i, line in enumerate(fh):
                r = json.loads(line)
                by_id.setdefault(r["id"], set()).add(
                    (r["provenance"]["provider"],
                     r["provenance"]["source"]))
                if i > 20000:
                    break
        bad = {k: v for k, v in by_id.items() if len(v) > 1}
        self.assertEqual(bad, {})

    def test_elvlin_opaque_records_marked(self):
        recs = _find("CombatChainFamily.jsonl",
                     lambda r: r.get("record_class") == "research",
                     limit=3)
        self.assertGreaterEqual(len(recs), 1)
        for r in recs:
            self.assertEqual(r["decoder"]["status"], "opaque_preserved")
            self.assertTrue(r["native_fields"])  # raw tokens kept


ENGINE = os.path.join(ROOT, "content-local", "combat", "engine")


@unittest.skipUnless(_exists("CombatUnitForm.jsonl"),
                     "canonical combat output not built")
class TestV212A1RealRecords(unittest.TestCase):
    def test_registered_opcode_semantics_real(self):
        # find a real ability using registered opcode 1,1,41 (fixed dmg)
        found = _find("CombatAbility.jsonl", lambda r: any(
            e.get("opcode_key") == "1,1,41"
            for e in ((r.get("decoder") or {}).get("effects") or {})
            .get("effects") or []), limit=1)
        self.assertEqual(len(found), 1)
        e = [e for e in found[0]["decoder"]["effects"]["effects"]
             if e.get("opcode_key") == "1,1,41"][0]
        self.assertIn("fixed damage", e["semantics"])
        self.assertEqual(e["confidence"], "VERIFIED_CROSS_SOURCE")
        self.assertIn("raw", e)  # params preserved

    def test_slayer_opcode_real(self):
        # slayer (killer) opcodes appear on passive records
        found = _find("CombatPassive.jsonl", lambda r: any(
            e.get("opcode_key") == "0,3,11"
            for e in ((r.get("decoder") or {}).get("effects") or {})
            .get("effects") or []), limit=1)
        self.assertEqual(len(found), 1)
        e = [e for e in found[0]["decoder"]["effects"]["effects"]
             if e.get("opcode_key") == "0,3,11"][0]
        self.assertIn("slayer atk damage%", e["semantics"])

    def test_line_composite_ids_present(self):
        # elvlin collapsed rows now carry stable __lineN ids
        n = 0
        path = os.path.join(CANON, "CombatLimitBurst.jsonl")
        with open(path, encoding="utf-8") as fh:
            for i, line in enumerate(fh):
                if "__line" in line:
                    n += 1
                    if n >= 3:
                        break
                if i > 400000:
                    break
        self.assertGreaterEqual(n, 1)

    def test_provenance_line_preserved(self):
        recs = _find("CombatLimitBurst.jsonl",
                     lambda r: "__line" in r["id"], limit=1)
        self.assertEqual(len(recs), 1)
        self.assertIsInstance(
            recs[0]["provenance"].get("line"), int)


@unittest.skipUnless(os.path.exists(
    os.path.join(ENGINE, "summary.json")),
    "engine profile not built")
class TestEngineProfileReal(unittest.TestCase):
    def test_summary_exists_and_counts(self):
        s = json.load(open(os.path.join(ENGINE, "summary.json")))
        self.assertGreater(s["records"], 1000000)
        self.assertGreater(s["eligible"], 0)
        self.assertEqual(s["eligible"] + s["rejected"], s["records"])

    def test_ckr_engine_eligible(self):
        path = os.path.join(ENGINE, "CombatUnitForm.jsonl")
        hits = []
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                r = json.loads(line)
                if r["id"] in CKR_IDS:
                    hits.append(r)
        self.assertEqual(len(hits), 2)
        for h in hits:
            self.assertTrue(h["engine"]["eligible"])
            self.assertEqual(h["engine"]["rejection_reasons"], [])

    def test_no_research_in_engine_files(self):
        # all chainfamily records are elvlin research-class -> the
        # engine profile must contain zero of them
        path = os.path.join(ENGINE, "CombatChainFamily.jsonl")
        if not os.path.exists(path):
            self.skipTest("no chainfamily engine file")
        n = sum(1 for _ in open(path, encoding="utf-8"))
        self.assertEqual(n, 0)

    def test_coverage_report(self):
        cov = json.load(open(os.path.join(ENGINE, "coverage.json")))
        self.assertGreater(cov["unique_opcode_triples"], 300)
        self.assertGreater(cov["total_opcode_occurrences"], 100000)
        # registered opcodes carry semantics
        top = cov["opcodes"].get("1,1,41")
        if top:
            self.assertIn("fixed damage", top["semantics"])


if __name__ == "__main__":
    unittest.main()
