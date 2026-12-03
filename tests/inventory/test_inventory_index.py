"""Tests for tools/inventory/inventory_index.py and inventory_cli.py."""

from __future__ import annotations

import hashlib
import json
import os
import sqlite3
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "inventory"))
import inventory_index  # noqa: E402
import inventory_cli  # noqa: E402


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class Fixture:
    """Minimal synthetic content-local tree for collector tests."""

    def __init__(self, work: str) -> None:
        self.work = work
        self.content = os.path.join(work, "content-local")
        self.sources = os.path.join(self.content, "sources")
        self.archives = os.path.join(self.content, "archives")
        self.extracted = os.path.join(self.content, "extracted")
        self.inventory = os.path.join(self.content, "inventory")
        for d in (self.sources, self.archives, self.extracted, self.inventory):
            os.makedirs(d, exist_ok=True)

    def write(self, rel: str, data: bytes) -> str:
        path = os.path.join(self.content, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as h:
            h.write(data)
        return path


def _patch_globals(fixture: Fixture):
    saved = {}
    for name in ("SOURCES", "ARCHIVES", "EXTRACTED", "INVENTORY_DIR",
                 "CONTENT_LOCAL", "DR_SHA256", "VERIFY_REPORT",
                 "ELVLIN_V201E"):
        saved[name] = getattr(inventory_index, name)
    inventory_index.SOURCES = fixture.sources
    inventory_index.ARCHIVES = fixture.archives
    inventory_index.EXTRACTED = fixture.extracted
    inventory_index.INVENTORY_DIR = fixture.inventory
    inventory_index.CONTENT_LOCAL = fixture.content
    inventory_index.DR_SHA256 = os.path.join(
        fixture.sources, "daddyraegen", "f82d603-sha256.json"
    )
    inventory_index.VERIFY_REPORT = os.path.join(
        fixture.content, "reports", "v.json"
    )
    inventory_index.ELVLIN_V201E = os.path.join(
        fixture.content, "reports", "e.json"
    )
    return saved


def _restore_globals(saved: dict) -> None:
    for name, value in saved.items():
        setattr(inventory_index, name, value)


def _make_zip(path: str, members: dict[str, bytes]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with zipfile.ZipFile(path, "w") as zf:
        for name, data in members.items():
            zf.writestr(name, data)


class StructuredStatsTests(unittest.TestCase):
    def test_zip_json_stats_list(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            zp = os.path.join(tmp, "p.zip")
            payload = json.dumps([
                {"id": 1, "name": "a", "hp": 10, "extra": None},
                {"id": 2, "name": "b", "hp": 20},
                {"id": 1, "name": "c", "hp": 30},
            ]).encode()
            _make_zip(zp, {"data.json": payload})
            stats = inventory_index.IndexBuilder.__new__(
                inventory_index.IndexBuilder
            )._zip_json_stats(zp)
            self.assertEqual(stats["root_kind"], "list")
            self.assertEqual(stats["record_count"], 3)
            self.assertEqual(stats["duplicate_ids"], 1)
            self.assertEqual(stats["field_count"], 4)
            self.assertEqual(stats["fields"]["name"]["type"], "str")
            # "extra" is present once as explicit null; absent in other
            # records (missing != null).
            self.assertEqual(stats["fields"]["extra"]["null_count"], 1)
            self.assertEqual(stats["fields"]["extra"]["null_ratio"], 1.0)

    def test_zip_json_stats_dict(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            zp = os.path.join(tmp, "p.zip")
            payload = json.dumps({
                "meta": {"version": 1},
                "rows": [{"k": "v"}, {"k": "w"}],
            }).encode()
            _make_zip(zp, {"d.json": payload})
            stats = inventory_index.IndexBuilder.__new__(
                inventory_index.IndexBuilder
            )._zip_json_stats(zp)
            self.assertEqual(stats["root_kind"], "dict")
            self.assertEqual(stats["record_count"], 2)

    def test_ndjson_stats_counts_and_malformed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            fp = os.path.join(tmp, "t.ndjson")
            with open(fp, "w") as h:
                h.write('{"a":1,"b":"x"}\n')
                h.write('{"a":2,"b":null}\n')
                h.write("not json\n")
                h.write('{"a":3}\n')
            stats = inventory_index.IndexBuilder.__new__(
                inventory_index.IndexBuilder
            )._ndjson_stats(fp)
            self.assertEqual(stats["records"], 3)
            self.assertEqual(stats["malformed"], 1)
            self.assertEqual(stats["field_count"], 2)
            self.assertEqual(stats["fields"]["b"]["null_count"], 1)


class CollectorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.fx = Fixture(self.temp.name)
        self.saved = _patch_globals(self.fx)
        self.db = os.path.join(self.fx.inventory, "test.db")

    def tearDown(self) -> None:
        _restore_globals(self.saved)
        self.temp.cleanup()

    def _builder(self) -> inventory_index.IndexBuilder:
        return inventory_index.IndexBuilder(db_path=self.db)

    def test_collect_archives_uses_manifest_sha(self) -> None:
        payload = json.dumps([{"id": 1}]).encode()
        zpath = os.path.join(self.fx.archives, "aenigmatic-gl", "r1",
                             "pack1.zip")
        _make_zip(zpath, {"data.json": payload})
        sha = _sha(open(zpath, "rb").read())
        os.makedirs(os.path.join(self.fx.sources, "aenigmatic-gl", "r1"),
                    exist_ok=True)
        with open(os.path.join(self.fx.sources, "aenigmatic-gl", "r1",
                               "latest.json"), "w") as h:
            json.dump({"packs": [{"id": "pack1", "size": os.path.getsize(zpath),
                                  "sha256": sha}]}, h)
        b = self._builder()
        b.collect_archives()
        row = b.conn.execute(
            "SELECT * FROM files WHERE provider='aenigmatic-gl'"
        ).fetchone()
        self.assertIsNotNone(row)
        self.assertEqual(row["sha256"], sha)
        self.assertEqual(row["content_type"], "zip")
        b.close()

    def test_collect_structured_and_dedup(self) -> None:
        # GL provider with one pack; JP manifest reuses identical digest.
        payload = json.dumps([{"id": 7, "v": "x"}]).encode()
        for prov, rev in (("aenigmatic-gl", "9572737"),
                          ("aenigmatic-jp", "ea7d9fa")):
            d = os.path.join(self.fx.archives, prov, rev)
            _make_zip(os.path.join(d, "same.zip"), {"d.json": payload})
            os.makedirs(os.path.join(self.fx.sources, prov, rev),
                        exist_ok=True)
            sha = _sha(open(os.path.join(d, "same.zip"), "rb").read())
            with open(os.path.join(self.fx.sources, prov, rev,
                                   "latest.json"), "w") as h:
                json.dump({"packs": [{"id": "same", "size": 1, "sha256": sha}]}, h)
        # Remove the JP physical file to simulate dedup.
        os.remove(os.path.join(self.fx.archives, "aenigmatic-jp",
                               "ea7d9fa", "same.zip"))
        b = self._builder()
        b.collect_structured()
        rows = b.conn.execute(
            "SELECT provider, integrity, record_count FROM datasets "
            "ORDER BY provider"
        ).fetchall()
        self.assertEqual(len(rows), 2)
        jp = [r for r in rows if r[0] == "aenigmatic-jp"][0]
        self.assertEqual(jp["integrity"], "deduplicated")
        self.assertEqual(jp["record_count"], 1)  # resolved owner stats
        b.close()

    def test_collect_elvlin_tables(self) -> None:
        pack = os.path.join(self.fx.extracted, "elvlin", "39", "p1",
                            "static", "mst_decoded")
        os.makedirs(pack)
        with open(os.path.join(pack, "F_TEST_MST.ndjson"), "w") as h:
            h.write('{"id":1,"v":"a"}\n{"id":2,"v":null}\n')
        b = self._builder()
        b.collect_elvlin_tables()
        row = b.conn.execute(
            "SELECT * FROM table_stats WHERE table_name='F_TEST_MST'"
        ).fetchone()
        self.assertEqual(row["record_count"], 2)
        t = b.conn.execute(
            "SELECT * FROM tables WHERE table_name='F_TEST_MST'"
        ).fetchone()
        self.assertEqual(t["instances"], 1)
        self.assertEqual(t["total_records"], 2)
        b.close()

    def test_collect_evidence_rows(self) -> None:
        b = self._builder()
        b.collect_evidence()
        n = b.conn.execute("SELECT COUNT(*) FROM evidence").fetchone()[0]
        self.assertEqual(n, 14)  # EV01-EV10 + SM01-SM04
        ids = {r[0] for r in b.conn.execute("SELECT req_id FROM evidence")}
        self.assertIn("EV08", ids)
        self.assertIn("SM04", ids)
        b.close()

    def test_hash_cache_incremental(self) -> None:
        fp = self.fx.write("extracted/elvlin/39/p1/x.bin", b"data")
        rel = "p1/x.bin"
        b = self._builder()
        sha1 = b.cached_sha256("extracted/elvlin/39", fp, rel, 4)
        b.flush_hash_cache()
        b.close()
        # Second builder must reuse the cache: make hashing explode if
        # the cached path is ever taken.
        def _boom(_path):
            raise AssertionError("hash cache miss — file was re-hashed")
        orig = inventory_index.sha256_file
        inventory_index.sha256_file = _boom
        try:
            b2 = inventory_index.IndexBuilder(db_path=self.db,
                                              incremental=True)
            sha2 = b2.cached_sha256("extracted/elvlin/39", fp, rel, 4)
            b2.close()
        finally:
            inventory_index.sha256_file = orig
        self.assertEqual(sha1, sha2)
        self.assertEqual(sha1, _sha(b"data"))


class CliTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.db = os.path.join(self.temp.name, "inv.db")
        conn = sqlite3.connect(self.db)
        conn.executescript(inventory_index.SCHEMA)
        conn.execute(
            "INSERT INTO files (provider, revision, region, source_root, "
            "rel_path, content_type, category, size_bytes, sha256, "
            "integrity, schema_status, semantic_confidence, rights_status) "
            "VALUES ('p','r','GL','root','a/b.png','png','cat',10,'x',"
            "'verified','u','u','blocked')"
        )
        conn.execute(
            "INSERT INTO tables (table_name, instances, packs_json, "
            "total_records, union_fields_json, schema_status, "
            "semantic_confidence, notes) VALUES ('F_X_MST',2,'[]',5,'[]',"
            "'i','u','n')"
        )
        conn.commit()
        conn.close()

    def tearDown(self) -> None:
        self.temp.cleanup()

    def _run(self, argv: list[str]) -> int:
        old_argv = sys.argv
        sys.argv = ["inventory_cli.py", "--db", self.db, *argv]
        try:
            return inventory_cli.main()
        finally:
            sys.argv = old_argv

    def test_status_and_summary(self) -> None:
        self.assertEqual(self._run(["status"]), 0)
        self.assertEqual(self._run(["summary"]), 0)

    def test_search_finds_file_and_table(self) -> None:
        self.assertEqual(self._run(["search", "b.png"]), 0)
        self.assertEqual(self._run(["search", "F_X_MST"]), 0)

    def test_provider_and_category(self) -> None:
        self.assertEqual(self._run(["provider", "p"]), 0)
        self.assertEqual(self._run(["category", "cat"]), 0)

    def test_table_detail(self) -> None:
        self.assertEqual(self._run(["table", "F_X_MST"]), 0)
        self.assertEqual(self._run(["table", "NOPE"]), 1)

    def test_gaps_and_verify_missing_db_guard(self) -> None:
        self.assertEqual(self._run(["gaps"]), 0)
        # verify on file that doesn't exist on disk
        self.assertEqual(self._run(["verify", "--sample", "5"]), 1)


if __name__ == "__main__":
    unittest.main()
