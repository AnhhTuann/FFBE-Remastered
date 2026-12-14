"""V2.12B battle index tests.

The battle index (content-local/combat/engine/battle_index.json) is
local-only derived data; tests skip when the engine profile is absent
(CI) and validate offset integrity when present.
"""

import json
import os
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ENGINE = os.path.join(ROOT, "content-local", "combat", "engine")
INDEX = os.path.join(ENGINE, "battle_index.json")


def _index():
    if not os.path.exists(INDEX):
        return None
    with open(INDEX, encoding="utf-8") as fh:
        return json.load(fh)


class TestBattleIndex(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.idx = _index()

    def test_index_absent_or_valid(self):
        if self.idx is None:
            self.skipTest("engine profile absent (local-only data)")
        self.assertIn("records", self.idx)
        self.assertGreater(len(self.idx["records"]), 300000)

    def test_offsets_resolve_to_matching_records(self):
        if self.idx is None:
            self.skipTest("engine profile absent")
        import random
        random.seed(1)
        ids = random.sample(list(self.idx["records"]), 200)
        cache = {}
        for rid in ids:
            ent = self.idx["records"][rid]
            path = os.path.join(ENGINE, ent["f"])
            if path not in cache:
                cache[path] = open(path, "rb")
            fh = cache[path]
            fh.seek(ent["o"])
            line = fh.readline()
            rec = json.loads(line)
            self.assertEqual(rec["id"], rid, rid)
            self.assertEqual(rec["entity"], ent["e"], rid)
        for fh in cache.values():
            fh.close()

    def test_known_records_present(self):
        if self.idx is None:
            self.skipTest("engine profile absent")
        recs = self.idx["records"]
        for rid in ("unitform:GL:100044807@base",
                    "unitstats:GL:100044807@base",
                    "enemy:GL:3080410@base",
                    "ability:GL:200200@base__aenigmatic-gl_skills_ability_154bc6"):
            self.assertIn(rid, recs, rid)


if __name__ == "__main__":
    unittest.main()
