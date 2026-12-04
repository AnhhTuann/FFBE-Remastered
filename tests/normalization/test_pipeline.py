"""Tests for V2.07.5 normalization pipeline (synthetic fixtures only)."""

import gzip
import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "normalization"))
sys.path.insert(0, os.path.join(ROOT, "tools", "data_architecture"))

import pipeline  # noqa: E402
import canonical as canon  # noqa: E402
import identity as ident  # noqa: E402
import schemas as schema_mod  # noqa: E402

SCHEMA = schema_mod.load_schema()


def _write_json(path, data):
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh)


def _read_shards(out_dir):
    rows = []
    for ent in sorted(os.listdir(out_dir)):
        edir = os.path.join(out_dir, ent)
        if not os.path.isdir(edir):
            continue
        for fn in sorted(os.listdir(edir)):
            if not fn.endswith(".gz"):
                continue
            with gzip.open(os.path.join(edir, fn), "rt") as fh:
                for line in fh:
                    rows.append(json.loads(line))
    return rows


class ReaderTests(unittest.TestCase):
    def test_raw_json_payload(self):
        with tempfile.NamedTemporaryFile("w", suffix=".zip",
                                         delete=False) as fh:
            json.dump({"1001": {"name": "A"}, "1002": {"name": "B"}}, fh)
            path = fh.name
        try:
            rows = list(pipeline.iter_json_payload(path))
            self.assertEqual(len(rows), 2)
            self.assertEqual(rows[0][0], "1001")
        finally:
            os.unlink(path)

    def test_real_zip_members(self):
        import zipfile
        with tempfile.NamedTemporaryFile(suffix=".zip",
                                         delete=False) as fh:
            path = fh.name
        try:
            with zipfile.ZipFile(path, "w") as zf:
                zf.writestr("data.json", json.dumps({"5": {"x": 1}}))
            rows = list(pipeline.iter_json_payload(path))
            self.assertEqual(len(rows), 1)
        finally:
            os.unlink(path)

    def test_parse_error_not_silent(self):
        with tempfile.NamedTemporaryFile("w", suffix=".zip",
                                         delete=False) as fh:
            fh.write("{not json")
            path = fh.name
        try:
            rows = list(pipeline.iter_json_payload(path))
            self.assertTrue(any(r[0] == "$parse_error" for r in rows))
        finally:
            os.unlink(path)

    def test_ndjson_malformed_preserved(self):
        with tempfile.NamedTemporaryFile("w", suffix=".ndjson",
                                         delete=False) as fh:
            fh.write('{"a":1}\n{bad json\n{"b":2}\n')
            path = fh.name
        try:
            rows = list(pipeline.iter_ndjson(path))
            self.assertEqual(len(rows), 3)
            self.assertEqual(rows[1][2], "malformed")
        finally:
            os.unlink(path)

    def test_elvlin_id_first_column_and_locator(self):
        nid, basis = pipeline.elvlin_native_id(
            {"k1": "100000102", "k2": "x"}, "F_UNIT_MST", 0)
        self.assertEqual((nid, basis), ("100000102", "first_column"))
        nid2, basis2 = pipeline.elvlin_native_id({}, "T", 7)
        self.assertEqual(basis2, "locator")
        self.assertTrue(nid2.startswith("T_"))


class CanonicalMapperTests(unittest.TestCase):
    PA = ("aenigmatic-gl", "9572737", "test/x.zip")

    def _unit(self):
        return {"rarity_min": 2, "rarity_max": 5, "name": "Rain",
                "entries": {
                    "100000102": {"rarity": 2, "roles": ["Physical Tank"],
                                  "stats": {"HP": [1, 2]}},
                    "100000103": {"rarity": 3, "roles": ["Physical Tank"],
                                  "leader_skill_id": 42,
                                  "stats": {"HP": [3, 4]}},
                }}

    def test_unit_emits_forms_and_stats(self):
        out = canon.dispatch("aenigmatic-gl", "units", "GL", "100000102",
                             self._unit(), self.PA)
        ents = [e for e, _, _ in out]
        self.assertIn("unit", ents)
        self.assertEqual(ents.count("unitform"), 2)
        self.assertEqual(ents.count("unitstats"), 2)
        uf = [r for e, r, _ in out if e == "unitform"][1]
        self.assertEqual(uf["leader_skill"], "leaderskill:GL:42@base")
        self.assertEqual(uf["unit_ref"], "unit:GL:100000102@base")

    def test_equipment_split(self):
        base = {"name": "X", "type": "Sword", "slot": "Weapon",
                "stats": {"ATK": 10}}
        ent = canon._equip_entity(base)
        self.assertEqual(ent, "weapon")
        base.update({"type": "Accessory", "slot": "Accessory"})
        self.assertEqual(canon._equip_entity(base), "accessory")
        base.update({"type": "Cloth Armor", "slot": "Chest"})
        self.assertEqual(canon._equip_entity(base), "armor")

    def test_limitburst_levels(self):
        rec = {"levels": {"1": {}, "5": {}}, "name": "LB"}
        out = canon.dispatch("aenigmatic-gl", "limitbursts", "GL",
                             "100000102", rec, self.PA)
        lb = out[0][1]
        self.assertEqual(lb["max_level"], 5)
        self.assertEqual(len(lb["levels"]), 2)
        self.assertEqual(lb["unit_ref"], "unit:GL:100000102@base")

    def test_unknown_dataset_returns_none(self):
        self.assertIsNone(canon.dispatch(
            "aenigmatic-gl", "nonexistent_dataset", "GL", "1", {},
            self.PA))

    def test_native_id_sanitized(self):
        self.assertEqual(canon.cid("reward", "GL", "Star Quartz_0"),
                         "reward:GL:Star_Quartz_0@base")

    def test_danugore_unit_stats(self):
        rec = {"id": 100000102, "series": 100000102, "rarity": 2,
               "name": "Rain", "job": "Knight",
               "stats": {"hp": {"base": "378", "max": "1144"},
                         "atk": {"base": "14", "max": "41"}},
               "lb": {"levels": {"1": {}, "5": {}}}}
        out = canon.dispatch("danugore", "gl_unit", "GL", "100000102",
                             rec, ("danugore", "ce7d98a", "x"))
        ents = {e: r for e, r, _ in out}
        self.assertIn("unitstats", ents)
        self.assertEqual(ents["unitstats"]["hp"], 378)
        self.assertEqual(ents["unitstats"]["atk"], 14)
        self.assertIn("limitburst", ents)


class ShardTests(unittest.TestCase):
    """Deterministic rebuild / incremental / interrupted-run safety."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.out = os.path.join(self.tmp, "normalized")
        self._old = pipeline.OUT
        pipeline.OUT = self.out
        os.makedirs(self.out, exist_ok=True)

    def tearDown(self):
        pipeline.OUT = self._old

    def _stats(self):
        return {"files": 0, "records": 0, "malformed": 0,
                "skipped_unchanged": 0, "quarantined_identity": 0,
                "quarantined_parse": 0, "by_entity": {},
                "unmapped_tables": [], "unmapped_datasets": set(),
                "_elvlin_kind": {}}

    def _src(self, name="units.zip", data=None):
        p = os.path.join(self.tmp, name)
        _write_json(p, data if data is not None else
                    {"100000102": {"rarity_max": 2, "entries": {}}})
        return p

    def test_force_rerun_no_duplicates(self):
        path = self._src()
        rel = os.path.relpath(path, self.tmp)
        stats, state = self._stats(), {}
        w = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w, stats, state, rel,
                                   force=True, mapping_version="m1")
        w.close()
        n1 = len(_read_shards(self.out))
        # second run, force -> same shard replaced, not appended
        w2 = pipeline.ShardWriter()
        stats2 = self._stats()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w2, stats2, state, rel,
                                   force=True, mapping_version="m1")
        w2.close()
        n2 = len(_read_shards(self.out))
        self.assertEqual(n1, n2)

    def test_unchanged_source_skipped(self):
        path = self._src()
        rel = os.path.relpath(path, self.tmp)
        stats, state = self._stats(), {}
        w = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w, stats, state, rel,
                                   force=False, mapping_version="m1")
        w.close()
        stats2 = self._stats()
        w2 = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w2, stats2, state, rel,
                                   force=False, mapping_version="m1")
        w2.close()
        self.assertEqual(stats2["skipped_unchanged"], 1)
        self.assertEqual(stats2["records"], 0)

    def test_changed_source_replaces_records(self):
        path = self._src()
        rel = os.path.relpath(path, self.tmp)
        stats, state = self._stats(), {}
        w = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w, stats, state, rel,
                                   force=False, mapping_version="m1")
        w.close()
        # mutate source -> new records replace old shard
        _write_json(path, {"200000102": {"rarity_max": 3, "entries": {}}})
        stats2 = self._stats()
        w2 = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w2, stats2, state, rel,
                                   force=False, mapping_version="m1")
        w2.close()
        rows = _read_shards(self.out)
        ids = {r["id"] for r in rows}
        self.assertIn("unit:GL:200000102@base", ids)
        self.assertNotIn("unit:GL:100000102@base", ids)

    def test_missing_output_invalidates_state(self):
        path = self._src()
        rel = os.path.relpath(path, self.tmp)
        stats, state = self._stats(), {}
        w = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w, stats, state, rel,
                                   force=False, mapping_version="m1")
        w.close()
        # delete output shard -> state must not silently skip forever;
        # verify rerun regenerates (state tracks shards; file gone =>
        # records rewritten because we treat missing shard as dirty)
        for ent in os.listdir(self.out):
            edir = os.path.join(self.out, ent)
            if os.path.isdir(edir):
                for fn in os.listdir(edir):
                    os.remove(os.path.join(edir, fn))
        stats2 = self._stats()
        w2 = pipeline.ShardWriter()
        pipeline.process_json_file(path, "aenigmatic-gl", "r", "GL",
                                   "units", w2, stats2, state, rel,
                                   force=False, mapping_version="m1")
        w2.close()
        self.assertEqual(stats2["records"], 1)
        self.assertEqual(len(_read_shards(self.out)), 1)


class ValidationGateTests(unittest.TestCase):
    def test_schema_valid_unit_record(self):
        rec = {"id": "unit:GL:1@base",
               "native_ids": {"GL": "1"},
               "provenance": {"provider": "x"}}
        self.assertEqual(schema_mod.validate_record("unit", rec,
                                                    SCHEMA), [])

    def test_invalid_record_detected(self):
        rec = {"id": "not-an-id", "native_ids": {}}
        errs = schema_mod.validate_record("unit", rec, SCHEMA)
        self.assertTrue(errs)

    def test_equipment_entity_valid(self):
        rec = {"id": "equipment:GL:1@base",
               "equip_kind": "unknown",
               "provenance": {"provider": "x"}}
        self.assertEqual(schema_mod.validate_record("equipment", rec,
                                                    SCHEMA), [])


class IdentityTests(unittest.TestCase):
    def test_gl_jp_collision_preserved(self):
        gl = canon.cid("unit", "GL", "2001")
        jp = canon.cid("unit", "JP", "2001")
        self.assertNotEqual(gl, jp)
        self.assertEqual(ident.collision_key(ident.parse(gl)),
                         ident.collision_key(ident.parse(jp)))

    def test_all_emitted_entities_are_valid_kinds(self):
        import pipeline as pl
        emitted = set()
        for ent, rec, _cls in canon.dispatch(
                "aenigmatic-gl", "units", "GL", "1",
                {"entries": {"2": {}}}, self.PA if hasattr(
                    self, "PA") else ("p", "r", "s")):
            emitted.add(ent)
        for table, ent in pl.ELVLIN_TABLE_KIND.items():
            emitted.add(ent)
        emitted.add("equipment")
        emitted.add("_quarantine")
        for ent in emitted:
            if ent == "_quarantine":
                continue
            self.assertTrue(ident.Identity(ent, "GL", "1").is_valid(),
                            ent)


if __name__ == "__main__":
    unittest.main()
