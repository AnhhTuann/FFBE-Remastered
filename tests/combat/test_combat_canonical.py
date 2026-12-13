"""V2.12A combat canonicalization tests.

Synthetic fixtures only (explicitly labeled). Real-record validation is
in tests/combat/test_real_records.py and skips when local data absent.
"""

import gzip
import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, ROOT)

from tools.combat import convert, effects, integrity, schema


def _norm(entity, rid, region, record, record_class="canonical",
          provider="aenigmatic-gl", revision="9572737"):
    return {"entity": entity, "id": rid, "region": region,
            "provider": provider, "revision": revision,
            "source_path": f"archives/{provider}/{revision}/x.zip",
            "record": record, "record_class": record_class}


def _ability_record(rid="ability:GL:1@base", **nf):
    rec = {"id": rid, "kind": "active", "mp_cost": 10,
           "native_fields": {"attack_count": [2],
                             "attack_damage": [[50, 150]],
                             "attack_frames": [[3, 30]],
                             "effects_raw": [[0, 3, 130, [1, 2, 3]]],
                             "effects": ["Deal fire damage"],
                             **nf},
           "provenance": {"provider": "aenigmatic-gl",
                          "revision": "9572737",
                          "source": "x.zip", "original": True}}
    return _norm("ability", rid, "GL", rec)


class TestSchema(unittest.TestCase):
    def test_valid_minimal(self):
        rec = {
            "schema_version": schema.COMBAT_SCHEMA_VERSION,
            "entity": "CombatUnit",
            "id": "unit:GL:1@base", "region": "GL",
            "provenance": {"provider": "p", "revision": "1",
                           "source": "s", "record_class": "canonical",
                           "original": True},
            "native_fields": {}, "combat": {},
            "decoder": {"status": "structural"},
        }
        self.assertEqual(schema.validate_record("CombatUnit", rec), [])

    def test_missing_required(self):
        rec = {"schema_version": schema.COMBAT_SCHEMA_VERSION,
               "entity": "CombatUnit", "id": "unit:GL:1@base"}
        errs = schema.validate_record("CombatUnit", rec)
        self.assertTrue(any("provenance" in e for e in errs))
        self.assertTrue(any("native_fields" in e for e in errs))

    def test_wrong_schema_version(self):
        rec = {"schema_version": "0.0.0", "entity": "CombatUnit",
               "id": "unit:GL:1@base", "region": "GL",
               "provenance": {}, "native_fields": {}, "combat": {},
               "decoder": {}}
        errs = schema.validate_record("CombatUnit", rec)
        self.assertTrue(any("schema_version" in e for e in errs))

    def test_unknown_entity(self):
        self.assertTrue(schema.validate_record("Nope", {})
                        [0].startswith("unknown combat entity"))

    def test_deterministic_dumps(self):
        a = {"b": 1, "a": [2, 1]}
        self.assertEqual(schema.dumps(a), schema.dumps(dict(reversed(
            list(a.items())))))


class TestEffectsDecoder(unittest.TestCase):
    def test_format_verified_structure(self):
        out = effects.decode_effects_raw(
            [[0, 3, 130, [1, 2, 3]]], registry={"opcodes": {}})
        self.assertEqual(out["format"]["confidence"],
                         "VERIFIED_SOURCE")
        self.assertEqual(out["effects"][0]["opcode"], [0, 3, 130])
        self.assertEqual(out["effects"][0]["params"], [1, 2, 3])
        self.assertEqual(out["effects"][0]["confidence"], "UNKNOWN")
        self.assertEqual(out["unknown_opcodes"], ["0,3,130"])
        self.assertEqual(out["confidence"], "UNKNOWN")

    def test_registered_opcode_decodes(self):
        reg = {"opcodes": {"1,1,1": {
            "semantics": "test buff", "confidence": "PROVISIONAL",
            "param_names": ["a", "b"]}}}
        out = effects.decode_effects_raw([[1, 1, 1, [5, 6]]],
                                         registry=reg)
        e = out["effects"][0]
        self.assertEqual(e["confidence"], "PROVISIONAL")
        self.assertEqual(e["semantics"], "test buff")
        self.assertEqual(out["unknown_opcodes"], [])

    def test_malformed_entry_preserved(self):
        out = effects.decode_effects_raw([[1, 2], "junk", None],
                                         registry={"opcodes": {}})
        self.assertEqual(len(out["effects"]), 3)
        self.assertTrue(all(e["status"] == "malformed"
                            for e in out["effects"]))
        self.assertIn("junk", [e["raw"] for e in out["effects"]])

    def test_raw_always_preserved(self):
        raw = [[9, 9, 9, [1, 2, 3, 4, 5]]]
        out = effects.decode_effects_raw(raw, registry={"opcodes": {}})
        self.assertEqual(out["effects"][0]["raw"], raw[0])

    def test_text_evidence_flattened(self):
        out = effects.decode_effects_raw(
            [], texts=[["Increase HP by 10%"], "Gain ATK"])
        self.assertEqual(out["text_evidence"],
                         ["Increase HP by 10%", "Gain ATK"])

    def test_real_registry_fixed_damage(self):
        # 1,1,41 registered via danugore cross-source evidence
        out = effects.decode_effects_raw([[1, 1, 41, [30]]])
        e = out["effects"][0]
        self.assertIn("fixed damage", e["semantics"])
        self.assertEqual(e["confidence"], "VERIFIED_CROSS_SOURCE")
        self.assertEqual(e["status"], "decoded")
        self.assertEqual(out["unknown_opcodes"], [])

    def test_real_registry_slayers(self):
        out = effects.decode_effects_raw([[0, 3, 11, [11, 50, 0]]])
        e = out["effects"][0]
        self.assertIn("slayer atk damage%", e["semantics"])
        self.assertEqual(e["confidence"], "VERIFIED_CROSS_SOURCE")

    def test_real_registry_heal(self):
        out = effects.decode_effects_raw([[2, 2, 2, [100]]])
        e = out["effects"][0]
        self.assertIn("base heal", e["semantics"])

    def test_unregistered_still_unknown(self):
        out = effects.decode_effects_raw([[9, 9, 999, [1]]])
        self.assertEqual(out["effects"][0]["confidence"], "UNKNOWN")
        self.assertEqual(out["unknown_opcodes"], ["9,9,999"])


class TestConversion(unittest.TestCase):
    def test_ability_conversion(self):
        rec = convert.convert_record("ability", _ability_record())
        self.assertIsNotNone(rec)
        self.assertEqual(rec["entity"], "CombatAbility")
        self.assertEqual(rec["schema_version"],
                         schema.COMBAT_SCHEMA_VERSION)
        c = rec["combat"]
        self.assertEqual(c["kind"], "active")
        self.assertEqual(c["mp_cost"], 10)
        self.assertEqual(c["damage"]["hit_sequence"]["hit_count"], 2)
        self.assertEqual(c["damage"]["hit_sequence"]["confidence"],
                         "PROVISIONAL")
        dec = rec["decoder"]["effects"]
        self.assertEqual(dec["effects"][0]["opcode"], [0, 3, 130])
        self.assertIn("0,3,130", dec["unknown_opcodes"])
        self.assertEqual(schema.validate_record("CombatAbility", rec),
                         [])

    def test_missing_values_not_zero(self):
        rec = convert.convert_record("ability", _norm(
            "ability", "ability:GL:2@base", "GL",
            {"id": "ability:GL:2@base", "kind": "active",
             "native_fields": {}, "provenance": {}}))
        c = rec["combat"]
        self.assertNotIn("mp_cost", c)
        self.assertNotIn("damage", c)

    def test_gl_jp_no_collision(self):
        gl = convert.convert_record("unit", _norm(
            "unit", "unit:GL:100@base", "GL",
            {"id": "unit:GL:100@base", "rarity": 5,
             "native_fields": {}, "provenance": {}}))
        jp = convert.convert_record("unit", _norm(
            "unit", "unit:JP:100@base", "JP",
            {"id": "unit:JP:100@base", "rarity": 7,
             "native_fields": {}, "provenance": {}}))
        self.assertNotEqual(gl["id"], jp["id"])
        self.assertEqual(gl["combat"]["rarity"], 5)
        self.assertEqual(jp["combat"]["rarity"], 7)

    def test_provenance_preserved(self):
        rec = convert.convert_record("ability", _ability_record())
        p = rec["provenance"]
        self.assertEqual(p["provider"], "aenigmatic-gl")
        self.assertEqual(p["revision"], "9572737")
        self.assertEqual(p["record_class"], "canonical")
        self.assertTrue(p["original"])

    def test_native_fields_preserved(self):
        nf = {"weird_field": {"nested": [1, 2, {"x": "y"}]},
              "unknown_token": "abc123"}
        rec = convert.convert_record("passive", _norm(
            "passive", "passive:GL:9@base", "GL",
            {"id": "passive:GL:9@base", "trigger": "unknown",
             "native_fields": nf, "provenance": {}}))
        self.assertEqual(rec["native_fields"], nf)

    def test_elvlin_opaque_preserved(self):
        rec = convert.convert_record("chainfamily", _norm(
            "chainfamily", "chainfamily:JP:1@base", "JP",
            {"id": "chainfamily:JP:1@base",
             "native_fields": {"wNqUFdyn": "1", "G4L0YIB2": "Name"},
             "provenance": {"provider": "elvlin", "revision": "39",
                            "original": False}},
            record_class="research", provider="elvlin"))
        self.assertEqual(rec["entity"], "CombatChainFamily")
        self.assertEqual(rec["decoder"]["status"], "opaque_preserved")
        self.assertEqual(rec["native_fields"]["wNqUFdyn"], "1")
        self.assertFalse(rec["provenance"]["original"])

    def test_noncombat_skipped(self):
        self.assertIsNone(convert.convert_record(
            "mission", _norm("mission", "mission:GL:1@base", "GL",
                             {"id": "mission:GL:1@base",
                              "native_fields": {}})))

    def test_unitform_refs(self):
        rec = convert.convert_record("unitform", _norm(
            "unitform", "unitform:GL:5@base", "GL",
            {"id": "unitform:GL:5@base",
             "unit_ref": "unit:GL:5@base", "form_kind": "base",
             "leader_skill": "leaderskill:GL:9@base",
             "skills": ["ability:GL:3@base"],
             "native_fields": {}, "provenance": {}}))
        c = rec["combat"]
        self.assertEqual(c["unit_ref"], "unit:GL:5@base")
        self.assertEqual(c["leader_skill_ref"],
                         "leaderskill:GL:9@base")
        self.assertEqual(c["skill_refs"], ["ability:GL:3@base"])

    def test_enemy_skillsets(self):
        rec = convert.convert_record("enemy", _norm(
            "enemy", "enemy:GL:42@base", "GL",
            {"id": "enemy:GL:42@base",
             "skillsets": ["enemyskill:GL:7@base"],
             "native_fields": {"name": "Test Monster"},
             "provenance": {}}))
        self.assertEqual(rec["entity"], "CombatEnemy")
        self.assertEqual(rec["combat"]["skillset_refs"],
                         ["enemyskill:GL:7@base"])
        self.assertEqual(rec["combat"]["name"], "Test Monster")

    def test_limitburst_levels(self):
        rec = convert.convert_record("limitburst", _norm(
            "limitburst", "limitburst:GL:8@base", "GL",
            {"id": "limitburst:GL:8@base",
             "unit_ref": "unit:GL:8@base", "max_level": 3,
             "levels": ["limitburst:GL:8@lv1",
                        "limitburst:GL:8@lv2",
                        "limitburst:GL:8@lv3"],
             "native_fields": {"name": "LB"}, "provenance": {}}))
        c = rec["combat"]
        self.assertEqual(c["max_level"], 3)
        self.assertEqual(len(c["level_refs"]), 3)


class TestBuildAndIntegrity(unittest.TestCase):
    def _make_norm_dir(self, tmp):
        norm = os.path.join(tmp, "normalized")
        for d in ("unit", "unitform", "ability"):
            os.makedirs(os.path.join(norm, d))
        unit = _norm("unit", "unit:GL:1@base", "GL",
                     {"id": "unit:GL:1@base", "rarity": 5,
                      "native_fields": {}, "provenance": {}})
        form = _norm("unitform", "unitform:GL:1@base", "GL",
                     {"id": "unitform:GL:1@base",
                      "unit_ref": "unit:GL:1@base", "form_kind": "base",
                      "native_fields": {}, "provenance": {}})
        bad_form = _norm("unitform", "unitform:GL:999@base", "GL",
                         {"id": "unitform:GL:999@base",
                          "unit_ref": "unit:GL:999@base",
                          "native_fields": {}, "provenance": {}})
        for d, rows in (("unit", [unit]), ("unitform", [form, bad_form]),
                        ("ability", [_ability_record()])):
            with gzip.open(os.path.join(norm, d, "r.jsonl.gz"), "wt") \
                    as fh:
                for r in rows:
                    fh.write(json.dumps(r) + "\n")
        return norm

    def test_build_and_verify_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            norm = self._make_norm_dir(tmp)
            out = os.path.join(tmp, "combat")
            stats = convert.build(norm, out)
            self.assertGreater(stats["combat_records"], 0)
            canon = os.path.join(out, "canonical")
            self.assertTrue(os.path.exists(
                os.path.join(canon, "CombatAbility.jsonl")))
            report = integrity.validate_output(
                canon, os.path.join(out, "quarantine"))
            self.assertGreaterEqual(report["missing_refs"], 1)
            self.assertTrue(any(
                s["ref"] == "unit:GL:999@base"
                for s in report["dangling_ref_samples"]))

    def test_duplicate_id_disambiguated(self):
        # Same-(provider,source) duplicate ids are disambiguated with
        # deterministic __rowN suffixes, never silently merged or
        # dropped; no quarantine needed since ids become unique.
        with tempfile.TemporaryDirectory() as tmp:
            norm = os.path.join(tmp, "normalized")
            os.makedirs(os.path.join(norm, "unit"))
            row = _norm("unit", "unit:GL:1@base", "GL",
                        {"id": "unit:GL:1@base", "rarity": 5,
                         "native_fields": {"row_tag": "a"},
                         "provenance": {}})
            row2 = _norm("unit", "unit:GL:1@base", "GL",
                         {"id": "unit:GL:1@base", "rarity": 5,
                          "native_fields": {"row_tag": "b"},
                          "provenance": {}})
            with gzip.open(os.path.join(
                    norm, "unit", "u.jsonl.gz"), "wt") as fh:
                fh.write(json.dumps(row) + "\n")
                fh.write(json.dumps(row2) + "\n")
            out = os.path.join(tmp, "combat")
            stats = convert.build(norm, out)
            self.assertEqual(stats.get("same_source_duplicates"), 1)
            canon = os.path.join(out, "canonical")
            ids = sorted(json.loads(l)["id"] for l in open(
                os.path.join(canon, "CombatUnit.jsonl")))
            # one keeps @base (min content hash), other gets __row<hash>
            self.assertEqual(len(ids), 2)
            self.assertTrue(ids[0].startswith("unit:GL:1@base"))
            self.assertNotEqual(ids[0], ids[1])
            self.assertIn("__row", ids[1])
            report = integrity.validate_output(
                canon, os.path.join(out, "quarantine"))
            self.assertEqual(report["duplicate_ids"], 0)
            self.assertEqual(report["collapsed_row_records"], 1)

    def test_stable_line_suffix(self):
        # provenance.line gives a source-stable composite key, not
        # traversal order
        with tempfile.TemporaryDirectory() as tmp:
            norm = os.path.join(tmp, "normalized")
            os.makedirs(os.path.join(norm, "unit"))
            base = {"id": "unit:JP:7@base", "rarity": 1,
                    "native_fields": {},
                    "provenance": {"provider": "elvlin",
                                   "revision": "39", "line": 41}}
            rows = []
            for line in (10, 41, 77):
                r = dict(base)
                r["provenance"] = dict(base["provenance"], line=line)
                rows.append(_norm("unit", "unit:JP:7@base", "JP", r,
                                  record_class="research",
                                  provider="elvlin"))
            with gzip.open(os.path.join(
                    norm, "unit", "u.jsonl.gz"), "wt") as fh:
                for r in rows:
                    fh.write(json.dumps(r) + "\n")
            out = os.path.join(tmp, "combat")
            convert.build(norm, out)
            ids = sorted(json.loads(l)["id"] for l in open(
                os.path.join(out, "canonical", "CombatUnit.jsonl")))
            self.assertEqual(ids, [
                "unit:JP:7@base", "unit:JP:7@base__line41",
                "unit:JP:7@base__line77"])


    def test_limitburst_level_variants(self):
        from tools.combat import convert as cv
        rec = {"entity": "CombatLimitBurst",
               "id": "limitburst:GL:9@base",
               "native_fields": {"levels": {"1": {"dmg": 10},
                                            "2": {"dmg": 20}}},
               "combat": {"unit_ref": "unit:GL:9@base",
                          "level_refs": ["limitburst:GL:9@lv1",
                                         "limitburst:GL:9@lv2"],
                          "max_level": 2}}
        out = cv.expand_level_variants(rec)
        self.assertEqual(len(out), 3)
        self.assertEqual(out[0]["combat"]["level_refs"],
                         ["limitburst:GL:9@base_lv1",
                          "limitburst:GL:9@base_lv2"])
        self.assertEqual(out[1]["combat"]["level"], 1)
        self.assertEqual(out[1]["combat"]["level_data"], {"dmg": 10})
        self.assertNotIn("level_refs", out[1]["combat"])

    def test_limitburst_level_variants_suffixed_parent(self):
        from tools.combat import convert as cv
        rec = {"entity": "CombatLimitBurst",
               "id": "limitburst:JP:5@base__elvlin_x_abc123",
               "native_fields": {"levels": [{"a": 1}, {"a": 2}]},
               "combat": {"level_refs": []}}
        out = cv.expand_level_variants(rec)
        self.assertEqual(out[1]["id"],
                         "limitburst:JP:5@base__elvlin_x_abc123_lv1")
        self.assertEqual(out[2]["combat"]["level"], 2)


if __name__ == "__main__":
    unittest.main()
