"""Tests for V2.07 normalization pipeline (synthetic fixtures only)."""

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
import identity as ident  # noqa: E402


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

    def test_ndjson_malformed_preserved(self):
        with tempfile.NamedTemporaryFile("w", suffix=".ndjson",
                                         delete=False) as fh:
            fh.write('{"a":1}\n{bad json\n{"b":2}\n')
            path = fh.name
        try:
            rows = list(pipeline.iter_ndjson(path))
            self.assertEqual(len(rows), 3)
            self.assertIn("$malformed", rows[1][1])
        finally:
            os.unlink(path)

    def test_native_id_extraction(self):
        self.assertEqual(pipeline.native_id_of({"id": "10042"}, "x"),
                         "10042")
        self.assertEqual(pipeline.native_id_of({}, "fb"), "fb")


class RecordTests(unittest.TestCase):
    def test_make_record_identity(self):
        row = pipeline.make_record("unit", "GL", "1001", "base",
                                   {"name": "X"}, "aenigmatic-gl",
                                   "9572737", "test/file.zip")
        self.assertEqual(row["id"], "unit:GL:1001@base")
        self.assertTrue(ident.parse(row["id"]))
        self.assertEqual(row["record"]["provenance"]["provider"],
                         "aenigmatic-gl")
        self.assertIn("native_fields", row["record"])

    def test_region_isolation(self):
        gl = pipeline.make_record("unit", "GL", "1", "base", {}, "p", "r", "s")
        jp = pipeline.make_record("unit", "JP", "1", "base", {}, "p", "r", "s")
        self.assertNotEqual(gl["id"], jp["id"])

    def test_collision_pairs_distinct(self):
        a = ident.parse("unit:GL:2001@base")
        b = ident.parse("unit:JP:2001@base")
        self.assertNotEqual(a, b)
        self.assertEqual(ident.collision_key(a), ident.collision_key(b))

    def test_table_kind_map_covers_known(self):
        self.assertIn("F_UNIT_MST", pipeline.ELVLIN_TABLE_KIND)
        self.assertIn("F_GACHA_STORE_MST", pipeline.ELVLIN_TABLE_KIND)

    def test_all_kinds_valid(self):
        for k in set(pipeline.AE_KIND.values()) | \
                set(pipeline.ELVLIN_TABLE_KIND.values()):
            self.assertTrue(ident.Identity(k, "GL", "1").is_valid(), k)


class IncrementalTests(unittest.TestCase):
    def test_state_skips_unchanged(self):
        # process_file with same hash twice -> second run skipped
        stats = {"files": 0, "records": 0, "malformed": 0,
                 "skipped_unchanged": 0, "by_entity": {}}
        state = {}
        with tempfile.NamedTemporaryFile("w", suffix=".zip",
                                         delete=False) as fh:
            json.dump({"1": {"a": 1}}, fh)
            path = fh.name
        try:
            handles = {"item": gzip.open(
                os.path.join(tempfile.mkdtemp(), "GL.jsonl.gz"), "wt")}
            pipeline.process_file(path, "p", "r", "GL", "item", handles,
                                  stats, state)
            for h in handles.values():
                h.close()
            stats2 = {"files": 0, "records": 0, "malformed": 0,
                      "skipped_unchanged": 0, "by_entity": {}}
            pipeline.process_file(path, "p", "r", "GL", "item", handles
                                  if False else {"item": gzip.open(
                                      os.path.join(tempfile.mkdtemp(),
                                                   "GL.jsonl.gz"), "wt")},
                                  stats2, state)
            self.assertEqual(stats2["skipped_unchanged"], 1)
            self.assertEqual(stats2["records"], 0)
        finally:
            os.unlink(path)


if __name__ == "__main__":
    unittest.main()
