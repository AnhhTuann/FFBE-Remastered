#!/usr/bin/env python3
"""Build the V2.02 raw data and asset inventory index (SQLite).

Produces ``content-local/inventory/inventory.db`` — a local, searchable
research index over all acquired sources. Original source files are never
modified or copied into the database; the DB stores metadata, checksums
references and aggregate statistics only.

Collectors:

- ``archives``    — provider ZIP manifests (aEnigmatic GL/JP, DanUgore,
                    Elvlin) with manifest SHA-256 and verification status.
- ``elvlin_tree`` — extracted Elvlin rev39 files (native containers,
                    audio, images, decoded ndjson tables) with content
                    SHA-256 (cached for incremental rebuilds).
- ``daddyraegen`` — all 148,131 persistent files using the validated
                    ``f82d603-sha256.json`` inventory (no re-hashing).
- ``structured``  — per-entry JSON statistics for the 94 structured-data
                    packs (root shape, record counts, field types, null
                    counts, duplicate IDs, candidate FK fields).
- ``tables``      — per-file NDJSON statistics for Elvlin ``static/*/
                    *_decoded`` tables plus a ``tables`` rollup of unique
                    table names across packs.
- ``evidence``    — EV01–EV10 / SM01–SM04 evidence mapping to real source
                    tables (confidence-labelled, no invented mechanics).

The build is deterministic and idempotent: a full rebuild produces the
same logical content; ``--incremental`` reuses cached file hashes.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import sqlite3
import struct
import sys
import zipfile
from collections import Counter, defaultdict
from typing import Any, Iterable, Optional

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CONTENT_LOCAL = os.path.join(ROOT, "content-local")
SOURCES = os.path.join(CONTENT_LOCAL, "sources")
ARCHIVES = os.path.join(CONTENT_LOCAL, "archives")
EXTRACTED = os.path.join(CONTENT_LOCAL, "extracted")
INVENTORY_DIR = os.path.join(CONTENT_LOCAL, "inventory")
DEFAULT_DB = os.path.join(INVENTORY_DIR, "inventory.db")
CATEGORY_MAP_PATH = os.path.join(
    os.path.dirname(__file__), "category-map.json"
)
VERIFY_REPORT = os.path.join(
    CONTENT_LOCAL, "reports", "v202-provider-verification.json"
)
ELVLIN_V201E = os.path.join(
    CONTENT_LOCAL, "reports", "v201e-elvlin-inventory.json"
)
DR_SHA256 = os.path.join(
    SOURCES, "daddyraegen", "f82d603-sha256.json"
)
CHUNK = 1 << 20

SCHEMA = """
CREATE TABLE IF NOT EXISTS meta (
    key TEXT PRIMARY KEY,
    value TEXT
);
CREATE TABLE IF NOT EXISTS files (
    id INTEGER PRIMARY KEY,
    provider TEXT NOT NULL,
    revision TEXT NOT NULL,
    region TEXT,
    source_root TEXT NOT NULL,
    rel_path TEXT NOT NULL,
    content_type TEXT,
    category TEXT,
    size_bytes INTEGER,
    sha256 TEXT,
    record_count INTEGER,
    integrity TEXT,
    schema_status TEXT,
    semantic_confidence TEXT,
    rights_status TEXT,
    duplicate_of TEXT,
    limitations TEXT,
    width INTEGER,
    height INTEGER,
    has_alpha INTEGER,
    UNIQUE(provider, revision, source_root, rel_path)
);
CREATE INDEX IF NOT EXISTS idx_files_provider ON files(provider, revision);
CREATE INDEX IF NOT EXISTS idx_files_category ON files(category);
CREATE INDEX IF NOT EXISTS idx_files_content_type ON files(content_type);
CREATE INDEX IF NOT EXISTS idx_files_sha256 ON files(sha256);
CREATE INDEX IF NOT EXISTS idx_files_relpath ON files(rel_path);

CREATE TABLE IF NOT EXISTS datasets (
    id INTEGER PRIMARY KEY,
    provider TEXT NOT NULL,
    revision TEXT NOT NULL,
    region TEXT,
    entry_id TEXT NOT NULL,
    zip_rel_path TEXT,
    inner_name TEXT,
    root_kind TEXT,
    record_count INTEGER,
    field_count INTEGER,
    fields_json TEXT,
    duplicate_ids INTEGER,
    broken_refs INTEGER,
    region_diff TEXT,
    integrity TEXT,
    schema_status TEXT,
    semantic_confidence TEXT,
    rights_status TEXT,
    limitations TEXT,
    UNIQUE(provider, revision, entry_id)
);
CREATE INDEX IF NOT EXISTS idx_datasets_provider ON datasets(provider, revision);

CREATE TABLE IF NOT EXISTS table_stats (
    id INTEGER PRIMARY KEY,
    provider TEXT NOT NULL,
    pack TEXT NOT NULL,
    rel_path TEXT NOT NULL,
    table_name TEXT NOT NULL,
    record_count INTEGER,
    field_count INTEGER,
    fields_json TEXT,
    malformed INTEGER,
    size_bytes INTEGER,
    sha256 TEXT,
    integrity TEXT,
    schema_status TEXT,
    semantic_confidence TEXT,
    rights_status TEXT,
    UNIQUE(provider, pack, rel_path)
);
CREATE INDEX IF NOT EXISTS idx_tables_name ON table_stats(table_name);

CREATE TABLE IF NOT EXISTS tables (
    table_name TEXT PRIMARY KEY,
    instances INTEGER,
    packs_json TEXT,
    total_records INTEGER,
    union_fields_json TEXT,
    schema_status TEXT,
    semantic_confidence TEXT,
    notes TEXT
);

CREATE TABLE IF NOT EXISTS evidence (
    req_id TEXT PRIMARY KEY,
    req_group TEXT NOT NULL,
    title TEXT NOT NULL,
    status TEXT NOT NULL,
    confidence TEXT NOT NULL,
    source_refs TEXT NOT NULL,
    notes TEXT
);

CREATE TABLE IF NOT EXISTS hash_cache (
    source_root TEXT NOT NULL,
    rel_path TEXT NOT NULL,
    size_bytes INTEGER NOT NULL,
    mtime_ns INTEGER NOT NULL,
    sha256 TEXT NOT NULL,
    PRIMARY KEY(source_root, rel_path)
);
"""

CONTENT_TYPES = {
    ".json": "json", ".ndjson": "ndjson", ".csv": "csv",
    ".png": "png", ".jpg": "jpg", ".jpeg": "jpg", ".gif": "gif",
    ".webp": "webp", ".bmp": "bmp", ".zip": "zip",
    ".cpk": "cpk", ".acb": "acb", ".awb": "awb", ".uxx": "uxx",
    ".ssbp": "ssbp", ".txt": "txt", ".md": "markdown",
    ".mp3": "mp3", ".wav": "wav", ".ogg": "ogg",
}

RIGHTS_BLOCKED = "runtime+redistribution blocked"


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(CHUNK), b""):
            digest.update(block)
    return digest.hexdigest()


def image_size(path: str) -> tuple[Optional[int], Optional[int], Optional[int]]:
    """Return (width, height, has_alpha) from image headers, else Nones."""
    try:
        with open(path, "rb") as handle:
            sig = handle.read(32)
            if sig.startswith(b"\x89PNG\r\n\x1a\n") and len(sig) >= 26:
                if sig[12:16] != b"IHDR":
                    return None, None, None
                w, h, _depth, ctype = struct.unpack(">IIBB", sig[16:26])
                return w, h, 1 if ctype in (4, 6) else 0
            if sig.startswith((b"GIF87a", b"GIF89a")) and len(sig) >= 10:
                w, h = struct.unpack("<HH", sig[6:10])
                return w, h, 0
            if sig.startswith(b"\xff\xd8"):
                handle.seek(2)
                while True:
                    marker = handle.read(1)
                    if not marker:
                        return None, None, None
                    if marker != b"\xff":
                        continue
                    code = handle.read(1)
                    while code == b"\xff":
                        code = handle.read(1)
                    if not code or code in (b"\x00", b"\x01") or 0xD0 <= code[0] <= 0xD9:
                        continue
                    if code[0] in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        handle.read(3)
                        hh, ww = struct.unpack(">HH", handle.read(4))
                        return ww, hh, 0
                    seg = handle.read(2)
                    if len(seg) < 2:
                        return None, None, None
                    (length,) = struct.unpack(">H", seg)
                    handle.seek(max(length - 2, 0), os.SEEK_CUR)
    except OSError:
        return None, None, None
    return None, None, None


def content_type_of(rel_path: str) -> str:
    ext = os.path.splitext(rel_path)[1].lower()
    return CONTENT_TYPES.get(ext, ext.lstrip(".") or "none")


def load_category_rules() -> list[tuple[str, str]]:
    with open(CATEGORY_MAP_PATH, "r", encoding="utf-8") as handle:
        rules = json.load(handle)["rules"]
    return [(r["prefix"], r["category"]) for r in rules]


def categorize_daddyraegen(rel_path: str, rules: list[tuple[str, str]]) -> str:
    if "/" not in rel_path:
        return "repo-metadata"
    for prefix, category in rules:
        if rel_path.startswith(prefix):
            return category
    return "uncategorized"


def elvlin_category(rel_path: str) -> str:
    parts = rel_path.split("/")
    if "native" in parts:
        idx = parts.index("native")
        if idx + 1 < len(parts):
            sub = parts[idx + 1]
            ext = os.path.splitext(rel_path)[1].lower()
            return {
                ".cpk": "container-cpk",
                ".acb": "audio-acb",
                ".awb": "audio-awb",
                ".png": "image-native",
            }.get(ext, f"native-{sub}")
    if "static" in parts:
        idx = parts.index("static")
        sub = parts[idx + 1] if idx + 1 < len(parts) else ""
        return "table-data" if "decoded" in sub else f"static-{sub}"
    ext = os.path.splitext(rel_path)[1].lower()
    return {
        ".png": "image", ".json": "json", ".txt": "text",
    }.get(ext, "other")


class IndexBuilder:
    def __init__(self, db_path: str = DEFAULT_DB,
                 incremental: bool = False,
                 verify_report: str = VERIFY_REPORT) -> None:
        self.db_path = db_path
        self.incremental = incremental
        self.verify_report = verify_report
        os.makedirs(os.path.dirname(db_path), exist_ok=True)
        self.conn = sqlite3.connect(db_path)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA journal_mode=WAL")
        self.conn.execute("PRAGMA synchronous=NORMAL")
        self.conn.executescript(SCHEMA)
        self._hash_cache: dict[tuple[str, str], tuple[int, int, str]] = {}
        self._load_hash_cache()

    # ---------- helpers ----------
    def _load_hash_cache(self) -> None:
        try:
            for root, rel, size, mtime, sha in self.conn.execute(
                "SELECT source_root, rel_path, size_bytes, mtime_ns, sha256 "
                "FROM hash_cache"
            ):
                self._hash_cache[(root, rel)] = (size, mtime, sha)
        except sqlite3.OperationalError:
            pass

    def cached_sha256(self, source_root: str, abs_path: str,
                      rel_path: str, size: int) -> str:
        try:
            mtime = os.stat(abs_path).st_mtime_ns
        except OSError:
            mtime = 0
        key = (source_root, rel_path)
        cached = self._hash_cache.get(key)
        if self.incremental and cached and cached[0] == size and cached[1] == mtime:
            return cached[2]
        sha = sha256_file(abs_path)
        self._hash_cache[key] = (size, mtime, sha)
        self.conn.execute(
            "INSERT OR REPLACE INTO hash_cache VALUES (?,?,?,?,?)",
            (source_root, rel_path, size, mtime, sha),
        )
        return sha

    def flush_hash_cache(self) -> None:
        self.conn.commit()

    def reset(self) -> None:
        for table in ("files", "datasets", "table_stats", "tables",
                      "evidence", "meta"):
            self.conn.execute(f"DELETE FROM {table}")
        self.conn.commit()

    def set_meta(self, key: str, value: str) -> None:
        self.conn.execute(
            "INSERT OR REPLACE INTO meta VALUES (?,?)", (key, value)
        )

    def add_file(self, **kw: Any) -> None:
        cols = (
            "provider", "revision", "region", "source_root", "rel_path",
            "content_type", "category", "size_bytes", "sha256",
            "record_count", "integrity", "schema_status",
            "semantic_confidence", "rights_status", "duplicate_of",
            "limitations", "width", "height", "has_alpha",
        )
        self.conn.execute(
            f"INSERT OR REPLACE INTO files ({','.join(cols)}) "
            f"VALUES ({','.join('?' * len(cols))})",
            tuple(kw.get(c) for c in cols),
        )

    # ---------- collectors ----------
    def collect_archives(self) -> None:
        """Index provider ZIP archives using manifest checksums."""
        statuses: dict[str, str] = {}
        if os.path.isfile(self.verify_report):
            with open(self.verify_report, "r", encoding="utf-8") as handle:
                report = json.load(handle)
            for key, rep in report.get("providers", {}).items():
                parts = key.split("/")
                if len(parts) != 2 or parts[0] not in (
                    "aenigmatic-gl", "aenigmatic-jp", "danugore", "elvlin"
                ):
                    continue
                prov, rev = parts
                for pack in rep.get("packs", []):
                    pack_id = pack.get("id")
                    if pack_id:
                        statuses[f"{prov}/{rev}/{pack_id}"] = pack.get(
                            "status", "unknown"
                        )
        region_map = {
            "aenigmatic-gl": "GL",
            "aenigmatic-jp": "JP",
            "danugore": None,  # per-entry
            "elvlin": "UNKNOWN",
        }
        for provider in ("aenigmatic-gl", "aenigmatic-jp", "danugore", "elvlin"):
            prov_root = os.path.join(ARCHIVES, provider)
            if not os.path.isdir(prov_root):
                continue
            for rev in sorted(os.listdir(prov_root)):
                rev_dir = os.path.join(ARCHIVES, provider, rev)
                if not os.path.isdir(rev_dir):
                    continue
                manifest = self._load_latest(provider, rev)
                packs = {p["id"]: p for p in manifest.get("packs", [])}
                for fname in sorted(os.listdir(rev_dir)):
                    if not fname.endswith(".zip"):
                        continue
                    entry_id = fname[:-4]
                    fpath = os.path.join(rev_dir, fname)
                    size = os.path.getsize(fpath)
                    pack = packs.get(entry_id, {})
                    sha = pack.get("sha256")
                    status = statuses.get(f"{provider}/{rev}/{entry_id}")
                    integrity = {
                        "verified": "verified",
                        "deduplicated": "deduplicated",
                    }.get(status or "", "unverified")
                    region = region_map.get(provider)
                    if provider == "danugore":
                        region = "GL" if entry_id.startswith("gl_") else (
                            "JP" if entry_id.startswith("jp_") else "SHARED"
                        )
                    rel = f"{provider}/{rev}/{fname}"
                    dup_note = (
                        f"deduplicated:{provider}/{rev}/{entry_id}"
                        if status == "deduplicated" else None
                    )
                    self.add_file(
                        provider=provider, revision=rev, region=region,
                        source_root=f"archives/{provider}/{rev}",
                        rel_path=fname, content_type="zip",
                        category="source-archive",
                        size_bytes=size, sha256=sha,
                        record_count=None, integrity=integrity,
                        schema_status="manifest-declared",
                        semantic_confidence="unverified",
                        rights_status=RIGHTS_BLOCKED,
                        duplicate_of=(
                            f"{provider}/{rev}/{entry_id}"
                            if status == "deduplicated" else None
                        ),
                        limitations=None, width=None, height=None,
                        has_alpha=None,
                    )

    def _load_latest(self, provider: str, rev: str) -> dict:
        path = os.path.join(SOURCES, provider, rev, "latest.json")
        if not os.path.isfile(path):
            return {}
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)

    def collect_elvlin_tree(self) -> None:
        """Index extracted Elvlin files with cached content SHA-256."""
        root = os.path.join(EXTRACTED, "elvlin", "39")
        if not os.path.isdir(root):
            return
        source_root = "extracted/elvlin/39"
        count = 0
        for pack in sorted(os.listdir(root)):
            pack_dir = os.path.join(root, pack)
            if not os.path.isdir(pack_dir):
                continue
            for dirpath, _dirs, files in os.walk(pack_dir):
                for fn in files:
                    fp = os.path.join(dirpath, fn)
                    rel = os.path.relpath(fp, root)
                    try:
                        st = os.lstat(fp)
                    except OSError:
                        continue
                    if not os.path.isfile(fp) or os.path.islink(fp):
                        continue
                    sha = self.cached_sha256(source_root, fp, rel, st.st_size)
                    ctype = content_type_of(rel)
                    width = height = alpha = None
                    if ctype in ("png", "jpg", "gif", "webp", "bmp"):
                        width, height, alpha = image_size(fp)
                    self.add_file(
                        provider="elvlin", revision="39", region="UNKNOWN",
                        source_root=source_root, rel_path=rel,
                        content_type=ctype,
                        category=elvlin_category(rel),
                        size_bytes=st.st_size, sha256=sha,
                        record_count=None,
                        integrity="verified",
                        schema_status="unknown",
                        semantic_confidence="unverified",
                        rights_status=RIGHTS_BLOCKED,
                        duplicate_of=None, limitations=None,
                        width=width, height=height, has_alpha=alpha,
                    )
                    count += 1
                    if count % 2000 == 0:
                        self.conn.commit()
                        self.flush_hash_cache()
        self.conn.commit()
        self.flush_hash_cache()

    def collect_daddyraegen(self) -> None:
        """Index all DaddyRaegen files from the validated SHA-256 inventory."""
        if not os.path.isfile(DR_SHA256):
            return
        with open(DR_SHA256, "r", encoding="utf-8") as handle:
            inv = json.load(handle)
        files = inv["files"]
        rules = load_category_rules()
        root = os.path.join(ARCHIVES, "daddyraegen", "f82d603")
        # Known unresolved sets from V2.01F.
        unresolved_csv = self._unresolved_csv_set()
        unresolved_units = self._unresolved_unit_ids()
        count = 0
        for rel in sorted(files):
            meta = files[rel]
            if "error" in meta or meta.get("type") == "non_regular":
                continue
            fp = os.path.join(root, rel)
            top = rel.split("/", 1)[0]
            if top == "regional_units" and "/" in rel:
                region = rel.split("/")[1].upper()
                if region not in ("GL", "JP"):
                    region = "SHARED"
            else:
                region = "GL+JP"
            ctype = content_type_of(rel)
            width = height = alpha = None
            if ctype in ("png", "jpg", "gif", "webp", "bmp") and os.path.isfile(fp):
                width, height, alpha = image_size(fp)
            limitations = []
            if rel in unresolved_csv:
                limitations.append("frame_bounds_unresolved")
            record_count = None
            if rel.startswith("catalog/") and rel.endswith(".json") and os.path.isfile(fp):
                record_count = self._json_record_count(fp)
            self.add_file(
                provider="daddyraegen",
                revision="f82d603c90ec799f539280267d3af7589c79f117",
                region=region,
                source_root="archives/daddyraegen/f82d603",
                rel_path=rel, content_type=ctype,
                category=categorize_daddyraegen(rel, rules),
                size_bytes=meta.get("size"), sha256=meta.get("sha256"),
                record_count=record_count,
                integrity="verified",
                schema_status="catalog-parsed" if record_count is not None else "unknown",
                semantic_confidence="partial" if rel.startswith("catalog/") else "unverified",
                rights_status=RIGHTS_BLOCKED,
                duplicate_of=None,
                limitations=",".join(limitations) or None,
                width=width, height=height, has_alpha=alpha,
            )
            count += 1
            if count % 5000 == 0:
                self.conn.commit()
        self.conn.commit()

    def _json_record_count(self, path: str) -> Optional[int]:
        try:
            with open(path, "r", encoding="utf-8") as handle:
                data = json.load(handle)
            if isinstance(data, list):
                return len(data)
            if isinstance(data, dict):
                for key in ("units", "records", "entries", "items", "data"):
                    if isinstance(data.get(key), list):
                        return len(data[key])
                return len(data)
        except (OSError, ValueError):
            return None
        return None

    def _unresolved_csv_set(self) -> set[str]:
        report = os.path.join(
            CONTENT_LOCAL, "reports", "v201f-asset-relationships.json"
        )
        out: set[str] = set()
        if os.path.isfile(report):
            with open(report, "r", encoding="utf-8") as handle:
                data = json.load(handle)
            for rel in data.get("csv", {}).get("unresolved_full", []):
                out.add(rel)
        return out

    def _unresolved_unit_ids(self) -> set[str]:
        report = os.path.join(
            CONTENT_LOCAL, "reports", "v201f-asset-relationships.json"
        )
        if os.path.isfile(report):
            with open(report, "r", encoding="utf-8") as handle:
                data = json.load(handle)
            return set(
                data.get("regional_identities", {}).get(
                    "unresolved_asset_only_ids", []
                )
            )
        return set()

    # ---------- structured data stats ----------
    def collect_structured(self) -> None:
        """Per-entry JSON statistics for aEnigmatic/DanUgore packs.

        Iterates manifest packs (not just files on disk) so deduplicated
        entries are recorded with their own provenance and resolved to the
        verified physical archive that owns the identical digest.
        """
        providers = (
            ("aenigmatic-gl", "9572737", "GL"),
            ("aenigmatic-jp", "ea7d9fa", "JP"),
            ("danugore", "ce7d98a", None),
        )
        # Pass 1: stats for every physical zip, keyed by (provider, rev, id).
        physical: dict[tuple[str, str, str], tuple[str, dict]] = {}
        digest_owner: dict[str, tuple[str, str, str]] = {}
        for provider, rev, _region in providers:
            rev_dir = os.path.join(ARCHIVES, provider, rev)
            if not os.path.isdir(rev_dir):
                continue
            manifest = self._load_latest(provider, rev)
            for pack in manifest.get("packs", []):
                entry_id = pack["id"]
                zpath = os.path.join(rev_dir, f"{entry_id}.zip")
                if not os.path.isfile(zpath):
                    continue
                stats = self._zip_json_stats(zpath)
                physical[(provider, rev, entry_id)] = (zpath, stats)
                sha = pack.get("sha256")
                if sha:
                    digest_owner.setdefault(sha, (provider, rev, entry_id))
        # Pass 2: emit a dataset row per manifest entry.
        gl_entries: dict[str, dict] = {}
        for provider, rev, region in providers:
            manifest = self._load_latest(provider, rev)
            for pack in manifest.get("packs", []):
                entry_id = pack["id"]
                region_eff = region
                if provider == "danugore":
                    region_eff = "GL" if entry_id.startswith("gl_") else (
                        "JP" if entry_id.startswith("jp_") else "SHARED"
                    )
                key = (provider, rev, entry_id)
                fname = f"{entry_id}.zip"
                integrity = "verified"
                duplicate_of = None
                limitations = None
                if key in physical:
                    _zpath, stats = physical[key]
                else:
                    # Deduplicated: resolve to the verified owner of the
                    # identical digest while keeping this entry's provenance.
                    owner = digest_owner.get(pack.get("sha256") or "")
                    stats = {"root_kind": "deduplicated"}
                    integrity = "deduplicated"
                    if owner and owner != key:
                        duplicate_of = f"{owner[0]}/{owner[1]}/{owner[2]}.zip"
                        stats = dict(physical.get(owner, (None, {}))[1])
                    limitations = "content identical to verified owner"
                self.conn.execute(
                    """INSERT OR REPLACE INTO datasets
                    (provider, revision, region, entry_id, zip_rel_path,
                     inner_name, root_kind, record_count, field_count,
                     fields_json, duplicate_ids, broken_refs, region_diff,
                     integrity, schema_status, semantic_confidence,
                     rights_status, limitations)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                    (
                        provider, rev, region_eff, entry_id,
                        f"{provider}/{rev}/{fname}",
                        stats.get("inner_name"), stats.get("root_kind"),
                        stats.get("record_count"), stats.get("field_count"),
                        json.dumps(stats.get("fields", {}), sort_keys=True),
                        stats.get("duplicate_ids", 0),
                        stats.get("broken_refs", 0), None,
                        integrity, "inspected",
                        "partial", RIGHTS_BLOCKED, limitations,
                    ),
                )
                if provider == "aenigmatic-gl":
                    gl_entries[entry_id] = stats
        self._regional_diffs(gl_entries)
        self.conn.commit()

    def _zip_json_stats(self, zpath: str) -> dict[str, Any]:
        out: dict[str, Any] = {}
        data = None
        inner_name = None
        try:
            with zipfile.ZipFile(zpath) as zf:
                names = [n for n in zf.namelist() if n.endswith(".json")]
                if not names:
                    out["root_kind"] = "no-json-member"
                    return out
                inner_name = names[0]
                with zf.open(names[0]) as stream:
                    data = json.loads(stream.read().decode("utf-8"))
        except zipfile.BadZipFile:
            # Provider "archives" are frequently raw JSON payloads with a
            # .zip suffix — fall back to parsing the file directly.
            try:
                with open(zpath, "rb") as handle:
                    data = json.loads(handle.read().decode("utf-8"))
                inner_name = os.path.basename(zpath)
            except (OSError, ValueError) as exc:
                out["root_kind"] = f"unreadable:{exc}"
                return out
        except (OSError, ValueError) as exc:
            out["root_kind"] = f"unreadable:{exc}"
            return out
        out["inner_name"] = inner_name
        if isinstance(data, list):
            out["root_kind"] = "list"
            out["record_count"] = len(data)
            records = [r for r in data if isinstance(r, dict)]
        elif isinstance(data, dict):
            out["root_kind"] = "dict"
            values = list(data.values())
            dict_vals = [v for v in values if isinstance(v, dict)]
            if values and len(dict_vals) / len(values) >= 0.9:
                # ID-keyed record map, e.g. {"101000100": {...}}.
                out["record_count"] = len(dict_vals)
                records = dict_vals
            else:
                # Count the largest list-of-dicts as records; else key count.
                best: Optional[list] = None
                for value in values:
                    if isinstance(value, list) and (
                        best is None or len(value) > len(best)
                    ):
                        best = value
                if best is not None and best and all(
                    isinstance(r, dict) for r in best[:50]
                ):
                    out["record_count"] = len(best)
                    records = best
                else:
                    out["record_count"] = len(data)
                    records = []
        else:
            out["root_kind"] = type(data).__name__
            return out
        fields = self._field_stats(records)
        out["field_count"] = len(fields)
        out["fields"] = fields
        out["duplicate_ids"] = self._count_duplicate_ids(records)
        out["broken_refs"] = self._count_broken_refs(records, fields)
        return out

    def _field_stats(self, records: list[dict]) -> dict[str, dict]:
        stats: dict[str, dict] = {}
        total = len(records) or 1
        for rec in records[:20000]:  # bounded sample for type inference
            for key, value in rec.items():
                slot = stats.setdefault(
                    key, {"types": Counter(), "nulls": 0, "seen": 0}
                )
                slot["seen"] += 1
                if value is None:
                    slot["nulls"] += 1
                else:
                    slot["types"][type(value).__name__] += 1
        result = {}
        for key, slot in stats.items():
            types = slot["types"]
            dominant = types.most_common(1)[0][0] if types else "null"
            result[key] = {
                "type": dominant,
                "types": dict(types),
                "null_count": slot["nulls"],
                "null_ratio": round(slot["nulls"] / slot["seen"], 4),
            }
        return result

    def _count_duplicate_ids(self, records: list[dict]) -> int:
        ids = Counter()
        for rec in records:
            for key in ("id", "unit_id", "ability_id", "item_id"):
                if key in rec:
                    ids[(key, str(rec[key]))] += 1
                    break
        return sum(c - 1 for c in ids.values() if c > 1)

    def _count_broken_refs(self, records: list[dict],
                           fields: dict[str, dict]) -> int:
        """Heuristic: *count fields that look like references but are often
        null — reported as candidates, not verified breakage."""
        suspects = [
            k for k in fields
            if k.endswith(("_id", "Id")) and fields[k]["null_ratio"] > 0.5
        ]
        return len(suspects)

    def _regional_diffs(self, gl_entries: dict[str, dict]) -> None:
        """Compare GL vs JP datasets with the same entry_id."""
        for entry_id, gl in gl_entries.items():
            row = self.conn.execute(
                "SELECT record_count, field_count, fields_json FROM datasets "
                "WHERE provider='aenigmatic-jp' AND entry_id=?",
                (entry_id,),
            ).fetchone()
            if not row:
                continue
            jp_fields = set(json.loads(row[2] or "{}"))
            gl_fields = set(gl.get("fields", {}))
            diff = {
                "gl_records": gl.get("record_count"),
                "jp_records": row[0],
                "gl_fields": len(gl_fields),
                "jp_fields": len(jp_fields),
                "fields_only_gl": sorted(gl_fields - jp_fields)[:50],
                "fields_only_jp": sorted(jp_fields - gl_fields)[:50],
            }
            self.conn.execute(
                "UPDATE datasets SET region_diff=? "
                "WHERE provider='aenigmatic-jp' AND entry_id=?",
                (json.dumps(diff, sort_keys=True), entry_id),
            )

    # ---------- Elvlin ndjson tables ----------
    def collect_elvlin_tables(self) -> None:
        root = os.path.join(EXTRACTED, "elvlin", "39")
        if not os.path.isdir(root):
            return
        table_instances: dict[str, dict] = {}
        count = 0
        for pack in sorted(os.listdir(root)):
            static = os.path.join(root, pack, "static")
            if not os.path.isdir(static):
                continue
            for group in sorted(os.listdir(static)):
                gdir = os.path.join(static, group)
                if not os.path.isdir(gdir):
                    continue
                for fn in sorted(os.listdir(gdir)):
                    if not fn.endswith(".ndjson"):
                        continue
                    fp = os.path.join(gdir, fn)
                    rel = os.path.relpath(fp, root)
                    table_name = fn[:-len(".ndjson")]
                    stats = self._ndjson_stats(fp)
                    st = os.stat(fp)
                    sha = self.cached_sha256(
                        "extracted/elvlin/39", fp, rel, st.st_size
                    )
                    self.conn.execute(
                        """INSERT OR REPLACE INTO table_stats
                        (provider, pack, rel_path, table_name, record_count,
                         field_count, fields_json, malformed, size_bytes,
                         sha256, integrity, schema_status,
                         semantic_confidence, rights_status)
                        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                        (
                            "elvlin", pack, rel, table_name,
                            stats["records"], stats["field_count"],
                            json.dumps(stats["fields"], sort_keys=True),
                            stats["malformed"], st.st_size, sha,
                            "verified", "inspected", "unverified",
                            RIGHTS_BLOCKED,
                        ),
                    )
                    inst = table_instances.setdefault(table_name, {
                        "instances": 0, "packs": set(),
                        "records": 0, "fields": set(),
                    })
                    inst["instances"] += 1
                    inst["packs"].add(pack)
                    inst["records"] += stats["records"]
                    inst["fields"].update(stats["fields"].keys())
                    count += 1
                    if count % 100 == 0:
                        self.conn.commit()
                        self.flush_hash_cache()
        for name, inst in table_instances.items():
            self.conn.execute(
                """INSERT OR REPLACE INTO tables
                (table_name, instances, packs_json, total_records,
                 union_fields_json, schema_status, semantic_confidence, notes)
                VALUES (?,?,?,?,?,?,?,?)""",
                (
                    name, inst["instances"],
                    json.dumps(sorted(inst["packs"])),
                    inst["records"],
                    json.dumps(sorted(inst["fields"])),
                    "inspected", "unverified",
                    "overlay ordering: pack revision suffix not fully "
                    "semantically verified",
                ),
            )
        self.conn.commit()
        self.flush_hash_cache()

    def _ndjson_stats(self, path: str) -> dict[str, Any]:
        records = 0
        malformed = 0
        fields: dict[str, dict] = {}
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    rec = json.loads(line)
                except ValueError:
                    malformed += 1
                    continue
                if not isinstance(rec, dict):
                    malformed += 1
                    continue
                records += 1
                for key, value in rec.items():
                    slot = fields.setdefault(
                        key, {"types": Counter(), "nulls": 0, "seen": 0}
                    )
                    slot["seen"] += 1
                    if value is None:
                        slot["nulls"] += 1
                    else:
                        slot["types"][type(value).__name__] += 1
        out_fields = {}
        for key, slot in fields.items():
            types = slot["types"]
            dominant = types.most_common(1)[0][0] if types else "null"
            out_fields[key] = {
                "type": dominant,
                "types": dict(types),
                "null_count": slot["nulls"],
                "null_ratio": round(slot["nulls"] / max(slot["seen"], 1), 4),
            }
        return {
            "records": records,
            "malformed": malformed,
            "field_count": len(out_fields),
            "fields": out_fields,
        }

    # ---------- evidence ----------
    def collect_evidence(self) -> None:
        rows = build_evidence_rows()
        self.conn.executemany(
            "INSERT OR REPLACE INTO evidence VALUES (?,?,?,?,?,?,?)",
            rows,
        )
        self.conn.commit()

    # ---------- finalize ----------
    def finalize(self) -> None:
        self.set_meta("built_at", "deterministic")
        self.set_meta("schema_version", "1")
        self.set_meta("root", os.path.relpath(ROOT, "/"))
        counts = {
            t: self.conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
            for t in ("files", "datasets", "table_stats", "tables", "evidence")
        }
        self.set_meta("counts", json.dumps(counts, sort_keys=True))
        self.conn.commit()

    def close(self) -> None:
        self.conn.close()


def build_evidence_rows() -> list[tuple]:
    """EV01–EV10 / SM01–SM04 evidence mapping to verified source tables.

    Status: RECOVERED (source evidence present & verified),
    PARTIAL (some evidence, semantics incomplete),
    UNVERIFIED (referenced but not confirmed), UNAVAILABLE (no evidence).
    """
    F = "elvlin/extracted static *_decoded tables"
    D = "daddyraegen catalog/"
    rows = [
        # group, req_id, title, status, confidence, refs, notes
        ("event", "EV01", "Historical event dates, regions, reruns",
         "PARTIAL", "partial",
         "F_STORY_EVENT_MST, F_MAP_EVENT_MST, F_PLAYBACK_EVENT_MST, "
         "F_TEXT_STORY_NAME; daddyraegen catalog event refs",
         "Table names verified; date/rerun semantics unconfirmed"),
        ("event", "EV02", "Collaboration units, forms, skills, VC, banner",
         "PARTIAL", "partial",
         "F_TEXT_WEB_EVENT, collab packs (kira-event etc.); unit_master "
         "regional_collision pairs",
         "Collab unit identity via unit_master; banner linkage unverified"),
        ("event", "EV03", "Raid expeditions, rewards, exchange",
         "PARTIAL", "partial",
         "quest-raid-event-data-r36 pack tables; F_EXCHANGE_SHOP_ITEM_MST",
         "Raid mapping UNVERIFIED per V2.01F"),
        ("event", "EV04", "King Mog event currency",
         "PARTIAL", "partial",
         "F_TEXT_AREA_NAME 'King Mog Lost Maps'; challenge records; "
         "F_ITEM_MST/F_ICON_MST ticket items",
         "Drop/exchange semantics unverified"),
        ("event", "EV05", "Story events, waves, trials, missions",
         "PARTIAL", "partial",
         "F_STORY_MST, F_STORY_SUB_MST, F_STORY_EVENT_MST, F_MISSION_MST, "
         "F_DUNGEON_MST, F_CHALLENGE_MST",
         "Replay flow semantics unverified"),
        ("event", "EV06", "Seasonal events (Halloween, winter, Tết)",
         "PARTIAL", "partial",
         "F_SEASON_EVENT_* tables, F_PLAYBACK_SEASON_MST, "
         "F_TEXT_SEASON_EVENT_*",
         "Per-region exclusivity unverified"),
        ("event", "EV07", "Anniversary, login campaigns, limited summons",
         "PARTIAL", "partial",
         "F_LOGIN_BONUS_MST, F_COMEBACK_LOGIN_MST, F_BANNER_MST, "
         "F_GACHA_STORE_MST",
         "Historical metadata unverified"),
        ("event", "EV08", "Event Center unlock/replay",
         "UNVERIFIED", "hypothesis",
         "F_MAP_EVENT_MST, F_PLAYBACK_MAP_MST",
         "No dedicated event-center table confirmed"),
        ("event", "EV09", "Complete collaboration event inventory",
         "PARTIAL", "partial",
         "collab packs inventory (32 packs); F_TEXT_WEB_EVENT",
         "Completeness claim requires semantic pass"),
        ("event", "EV10", "Original/custom units & events namespace",
         "UNVERIFIED", "hypothesis",
         "N/A — design requirement, not source data",
         "CUSTOM namespace is a V2.07+ importer concern"),
        ("gacha", "SM01", "Standard, ticket, EX, friend-point pools",
         "PARTIAL", "partial",
         "F_GACHA_STORE_MST (1,420), F_GACHA_DETAIL_EXTRA_MST (606), "
         "F_GACHA_SELECT_UNIT_MST (234), F_TEXT_GACHA (45,800), "
         "F_TICKET_MST",
         "Pool membership verified; rates semantics unverified"),
        ("gacha", "SM02", "Limited, step-up, guaranteed/pity rules",
         "UNVERIFIED", "hypothesis",
         "F_GACHA_DETAIL_EXTRA_MST, F_GACHA_SELECT_PRISM_MST, "
         "F_GACHA_WHEEL_EFFECT_MST, F_BANNER_MST",
         "Step-up/pity mapping UNVERIFIED per V2.01F; rates not confirmed"),
        ("gacha", "SM03", "Lapis, gil, tickets, energy resources",
         "PARTIAL", "partial",
         "F_ITEM_MST, F_TICKET_MST, F_MEDAL_EXCHANGE_MST, F_SHOP_MST; "
         "aenigmatic currency_exchange.json",
         "Balances/transactions are runtime concerns"),
        ("gacha", "SM04", "Duplicate handling, exchange, token shops",
         "PARTIAL", "partial",
         "F_EXCHANGE_SHOP_ITEM_MST, F_MEDAL_EXCHANGE_MST, F_SHOP_MST, "
         "F_TEXT_EXCHANGE_SHOP_ITEM",
         "Exchange semantics partially observed"),
    ]
    return [
        (req, group, title, status, confidence, refs, notes)
        for group, req, title, status, confidence, refs, notes in rows
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default=DEFAULT_DB)
    parser.add_argument("--incremental", action="store_true",
                        help="Reuse cached file hashes (mtime+size match)")
    parser.add_argument("--verify-report", default=VERIFY_REPORT)
    parser.add_argument("--skip-elvlin-hashes", action="store_true")
    args = parser.parse_args()

    builder = IndexBuilder(
        db_path=args.db,
        incremental=args.incremental,
        verify_report=args.verify_report,
    )
    builder.reset()
    print("collecting archives...", flush=True)
    builder.collect_archives()
    if args.skip_elvlin_hashes:
        print("skipping elvlin tree hashes (--skip-elvlin-hashes)")
    else:
        print("collecting elvlin tree (hashing ~22GB)...", flush=True)
        builder.collect_elvlin_tree()
    print("collecting daddyraegen...", flush=True)
    builder.collect_daddyraegen()
    print("collecting structured datasets...", flush=True)
    builder.collect_structured()
    print("collecting elvlin tables...", flush=True)
    builder.collect_elvlin_tables()
    print("collecting evidence...", flush=True)
    builder.collect_evidence()
    builder.finalize()
    counts = json.loads(
        builder.conn.execute(
            "SELECT value FROM meta WHERE key='counts'"
        ).fetchone()[0]
    )
    builder.close()
    print(json.dumps({"db": args.db, "counts": counts}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
