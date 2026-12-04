"""Tests for V2.06 canonical data architecture tooling."""

import json
import os
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "data_architecture"))

import identity as ident  # noqa: E402
import schemas as schema_mod  # noqa: E402
import mappings as map_mod  # noqa: E402
import packs as pack_mod  # noqa: E402

SCHEMA = schema_mod.load_schema()
FIXTURE = os.path.join(
    ROOT, "data", "canonical", "fixtures", "synthetic_records.json")
PACK = os.path.join(
    ROOT, "data", "canonical", "packs", "synthetic_demo.pack.json")


class IdentityTests(unittest.TestCase):
    def test_roundtrip(self):
        for text in ["unit:GL:1001@base", "ability:JP:2001@neo",
                     "banner:CUSTOM:b01@standard", "enemy:SHARED:m1@base"]:
            parsed = ident.parse(text)
            self.assertIsNotNone(parsed, text)
            self.assertEqual(parsed.as_text(), text)

    def test_regions(self):
        for r in ("GL", "JP", "SHARED", "CUSTOM", "UNKNOWN"):
            self.assertTrue(ident.Identity("unit", r, "1").is_valid())
        self.assertFalse(ident.Identity("unit", "XX", "1").is_valid())

    def test_default_form_base(self):
        p = ident.parse("item:GL:500")
        self.assertEqual(p.form, "base")

    def test_invalid_rejected(self):
        for bad in ["", "unit", "unit:GL", "unit:GL:", "unit:GL:1@BAD FORM",
                    "bad kind!:GL:1@base", "unit:GL:1@base:extra"]:
            self.assertIsNone(ident.parse(bad), bad)

    def test_gl_jp_collision_not_merged(self):
        a = ident.parse("unit:GL:2001@base")
        b = ident.parse("unit:JP:2001@base")
        self.assertNotEqual(a, b)
        self.assertEqual(ident.collision_key(a), ident.collision_key(b))

    def test_validate_identities(self):
        errs = ident.validate_identities(
            [{"id": "unit:GL:1@base"}, {"id": "bogus"}, {}])
        self.assertEqual(len(errs), 2)


class SchemaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(FIXTURE) as fh:
            cls.records = json.load(fh)["records"]

    def test_all_entities_present(self):
        names = set(schema_mod.entity_names(SCHEMA))
        for required in ("unit", "unitform", "unitstats", "growthcurve",
                         "awakening", "braveshift", "trustreward",
                         "leaderskill", "ability", "magic", "passive",
                         "limitburst", "superlimitburst", "effect",
                         "effectgroup", "chainfamily", "hittiming",
                         "targetingrule", "battleruleprofile", "enemy",
                         "enemypart", "enemyskill", "aicondition",
                         "aiaction", "encounter", "battlewave", "weapon",
                         "armor", "accessory", "materia", "item",
                         "equipmentrestriction", "recipe", "visioncard",
                         "esper", "esperboard", "abilityenhancement",
                         "latentability", "storyseason", "storychapter",
                         "scenario", "dialogue", "world", "town", "area",
                         "maproute", "dungeon", "mission", "questobjective",
                         "reward", "droptable", "currency", "shop",
                         "exchangeoffer", "customerlimit", "rewardpolicy",
                         "banner", "summonpool", "ratetable", "summonoffer",
                         "stepuprule", "guaranteerule", "pitypolicy",
                         "unitselector", "bannerfamily", "eventdefinition",
                         "eventoccurrence", "historicalschedule",
                         "availabilitypolicy", "eventstage", "eventmission",
                         "eventreward", "eventcurrency", "eventexchange",
                         "raiddefinition", "raidsummonpool",
                         "collaborationseries", "collaborationpack",
                         "trialdefinition", "arenadefinition",
                         "darkvisionsdefinition", "clashofwillsdefinition",
                         "scoringrule", "moderewardpolicy", "assetreference",
                         "spritesheet", "spriteframe", "animationsequence",
                         "illustration", "icon", "battlebackground",
                         "audioreference", "containermemberreference"):
            self.assertIn(required, names)

    def test_fixture_records_valid(self):
        for item in self.records:
            errs = schema_mod.validate_record(
                item["entity"], item["record"], SCHEMA)
            self.assertEqual(errs, [], item["entity"])

    def test_required_field_missing(self):
        errs = schema_mod.validate_record(
            "banner", {"id": "banner:GL:x@base"}, SCHEMA)
        self.assertTrue(any("identity" in e for e in errs))

    def test_bad_type_rejected(self):
        errs = schema_mod.validate_record(
            "currency", {"id": "currency:GL:c@base", "kind": "gil",
                         "premium": "yes", "earnable_offline": True},
            SCHEMA)
        self.assertTrue(any("premium" in e for e in errs))

    def test_unresolved_marker_legal(self):
        rec = {"id": "unit:GL:9@base", "native_ids": {"GL": "9"},
               "leader_skill": {"$unresolved": "tbd"},
               "provenance": {"provider": "x"}}
        errs = schema_mod.validate_record("unit", rec, SCHEMA)
        self.assertEqual(errs, [])

    def test_unresolved_rejected_for_required(self):
        rec = {"id": "unit:GL:9@base",
               "native_ids": {"$unresolved": "tbd"},
               "provenance": {"provider": "x"}}
        errs = schema_mod.validate_record("unit", rec, SCHEMA)
        self.assertTrue(any("required" in e for e in errs))

    def test_unknown_fields_reported_preserved(self):
        rec = dict(self.records[0]["record"], mystery_field=123)
        self.assertIn("mystery_field",
                      schema_mod.unknown_fields("unit", rec, SCHEMA))

    def test_bad_enum_rejected(self):
        errs = schema_mod.validate_record(
            "unit", {"id": "unit:GL:1@base", "element": "plasma",
                     "native_ids": {}, "provenance": {}}, SCHEMA)
        self.assertTrue(any("element" in e for e in errs))


class MappingTests(unittest.TestCase):
    def test_all_contracts_valid(self):
        for path, contract in map_mod.all_contracts():
            self.assertEqual(map_mod.validate_contract(contract), [], path)

    def test_five_providers_present(self):
        providers = {c["provider"] for _, c in map_mod.all_contracts()}
        self.assertEqual(providers, {"aenigmatic-gl", "aenigmatic-jp",
                                     "danugore", "elvlin", "daddyraegen"})

    def test_elvlin_marked_unverified(self):
        for _, c in map_mod.all_contracts():
            if c["provider"] == "elvlin":
                for ds in c["datasets"].values():
                    for f in ds["fields"]:
                        self.assertEqual(f["confidence"], "UNVERIFIED")

    def test_bad_contract_rejected(self):
        errs = map_mod.validate_contract({"provider": "x"})
        self.assertTrue(errs)
        errs = map_mod.validate_contract({"provider": "x", "revision": "1",
            "datasets": {"d": {"path": "p", "region": "GL",
                "fields": [{"native": "a"}]}}})
        self.assertTrue(any("canonical" in e for e in errs))


class PackTests(unittest.TestCase):
    def test_synthetic_pack_valid(self):
        with open(PACK) as fh:
            self.assertEqual(pack_mod.validate_pack(json.load(fh)), [])

    def test_missing_fields_rejected(self):
        self.assertTrue(pack_mod.validate_pack({}))

    def test_custom_cannot_shadow_original(self):
        pack = {"pack_id": "p1", "schema_version": "v1", "region": "CUSTOM",
                "contents": [{"ref": "unit:GL:1@base"}],
                "checksums": {"entries": {}},
                "provenance": {"source": "x"}, "rights": {"granted": []}}
        errs = pack_mod.validate_pack(pack)
        self.assertTrue(any("custom_" in e for e in errs))

    def test_runtime_rights_fail_closed(self):
        pack = {"pack_id": "p1", "schema_version": "v1", "region": "GL",
                "contents": [], "checksums": {"entries": {}},
                "provenance": {"source": "x"},
                "rights": {"granted": ["runtime_usage"]}}
        errs = pack_mod.validate_pack(pack)
        self.assertTrue(any("local_research" in e for e in errs))

    def test_unknown_permission_rejected(self):
        pack = {"pack_id": "p1", "schema_version": "v1", "region": "GL",
                "contents": [], "checksums": {"entries": {}},
                "provenance": {"source": "x"},
                "rights": {"granted": ["teleport_data"]}}
        self.assertTrue(pack_mod.validate_pack(pack))


if __name__ == "__main__":
    unittest.main()
