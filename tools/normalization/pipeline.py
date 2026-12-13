"""V2.07.5 normalization pipeline — sharded, atomic, resumable.

Layout::

    content-local/normalized/<entity>/<provider>__<dataset>__<REGION>.jsonl.gz
    content-local/normalized/quarantine/<provider>__<dataset>.jsonl.gz
    content-local/normalized/asset_index.jsonl.gz   (daddyraegen)
    content-local/normalized/state.json             (v2)

Each source file produces one shard per emitted entity. Shards are
written to ``*.tmp`` then ``os.replace``d — no append mode, so forced
rebuilds, changed inputs and interrupted runs cannot duplicate records.
State v2 tracks {sha256, mapping_version, shards} per source; unchanged
sources are skipped, changed sources have their old shards removed first.
"""

from __future__ import annotations

import gzip
import hashlib
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
sys.path.insert(0, os.path.join(ROOT, "tools", "data_architecture"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import identity as ident  # noqa: E402
import canonical as canon  # noqa: E402

CL = os.path.join(ROOT, "content-local")
OUT = os.path.join(CL, "normalized")
STATE_PATH = os.path.join(OUT, "state.json")
QUAR_DIR = os.path.join(OUT, "quarantine")
STATE_VERSION = 2

# pinned source revisions — never os.listdir()[0]
REVISIONS = {
    "aenigmatic-gl": "9572737",
    "aenigmatic-jp": "ea7d9fa",
    "danugore": "ce7d98a",
    "elvlin": "39",
    "daddyraegen": "f82d603",
}

# Elvlin tables without a confirmed canonical mapping stay research-only
# but are still emitted (token-preserving) under their mapped entity.
ELVLIN_REGION = "JP"  # JP client master tables (Japanese names observed)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def iter_json_payload(path):
    """Yield (key, record, parse_error|None) from raw-JSON .zip/.json."""
    errors = []
    with open(path, "rb") as fh:
        head = fh.read(2)
    if head == b"PK":
        import zipfile
        with zipfile.ZipFile(path) as zf:
            for name in zf.namelist():
                if name.endswith((".json", ".ndjson", ".txt")) or \
                        "." not in name.rsplit("/", 1)[-1]:
                    try:
                        data = json.loads(zf.read(name))
                    except Exception as exc:
                        errors.append({"member": name,
                                       "error": str(exc)[:200]})
                        continue
                    yield from _iter_records(data, name)
                    for e in errors:
                        yield ("$parse_error", e, True)
                    errors.clear()
    else:
        try:
            with open(path, encoding="utf-8") as fh:
                data = json.load(fh)
        except Exception as exc:
            yield ("$parse_error",
                   {"file": os.path.basename(path),
                    "error": str(exc)[:200]}, True)
            return
        yield from _iter_records(data, os.path.basename(path))


def _iter_records(data, source_name):
    if isinstance(data, dict):
        if data and all(isinstance(v, dict) for v in data.values()):
            for k, v in data.items():
                yield str(k), v, None
        elif data and all(isinstance(v, list) for v in data.values()):
            # dict-of-lists (e.g. currency_exchange): emit whole dict once
            yield source_name, data, None
        else:
            yield source_name, data, None
    elif isinstance(data, list):
        for i, v in enumerate(data):
            yield f"{source_name}[{i}]", v, None


def iter_ndjson(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        for i, line in enumerate(fh):
            line = line.strip()
            if not line:
                continue
            try:
                yield i, json.loads(line), None
            except json.JSONDecodeError:
                yield i, {"$malformed": line[:200]}, "malformed"


def elvlin_native_id(rec, table, line_no):
    """First-column convention: mst tables lead with the row's native ID.

    Returns (native_id, basis). Falls back to a deterministic locator when
    no plausible scalar id is present — never invents an original ID.
    """
    if isinstance(rec, dict) and rec:
        first = next(iter(rec.values()))
        if isinstance(first, (str, int)):
            s = str(first)
            if ident.parse(f"x:JP:{s}@base") or \
                    __import__("re").match(r"^[A-Za-z0-9_\-\.]+$", s):
                return s, "first_column"
    digest = hashlib.sha1(
        f"{table}:{line_no}".encode()).hexdigest()[:16]
    return f"{table}_{digest}", "locator"


def _valid_identity(entity, region, nid, form="base"):
    try:
        return ident.parse(ident.serialize(entity, region, str(nid), form))
    except Exception:
        return None


class ShardWriter:
    """Atomic per-shard gzip writers under OUT."""

    def __init__(self):
        self.handles = {}

    def write(self, entity, shard_name, obj):
        key = (entity, shard_name)
        if key not in self.handles:
            d = os.path.join(OUT, entity)
            os.makedirs(d, exist_ok=True)
            final = os.path.join(d, f"{shard_name}.jsonl.gz")
            self.handles[key] = (gzip.open(final + ".tmp", "wt",
                                           encoding="utf-8"), final)
        h, _ = self.handles[key]
        h.write(json.dumps(obj, ensure_ascii=False) + "\n")

    def close(self):
        for h, final in self.handles.values():
            h.close()
            os.replace(final + ".tmp", final)
        self.handles.clear()


def _quarantine(shard, provider, dataset, kind, payload):
    shard.write("_quarantine", f"{provider}__{dataset}",
                {"kind": kind, "payload": payload})


def process_json_file(path, provider, revision, region, dataset,
                      writer, stats, new_state, rel, force,
                      mapping_version):
    fhash = sha256_file(path)
    prev = new_state.get(rel)
    stale_output = bool(prev) and any(
        not os.path.exists(os.path.join(OUT, ent, fn))
        for ent, fn in (prev.get("shards") or {}).items())
    if not force and prev and not stale_output and \
            prev.get("sha256") == fhash and \
            prev.get("mapping_version") == mapping_version:
        stats["skipped_unchanged"] += 1
        return
    # remove stale shards from previous run of this source
    if prev and prev.get("shards"):
        for ent, fn in prev["shards"].items():
            p = os.path.join(OUT, ent, fn)
            if os.path.exists(p):
                os.remove(p)
    prov_args = (provider, revision, rel)
    shards = {}
    n = malformed = qid = qparse = 0
    for key, rec, err in iter_json_payload(path):
        if err:
            qparse += 1
            _quarantine(writer, provider, dataset, "parse_error",
                        {"key": key, "error": rec})
            continue
        if key == "$parse_error":
            qparse += 1
            _quarantine(writer, provider, dataset, "parse_error", rec)
            continue
        if not isinstance(rec, dict):
            rec = {"value": rec}
        mapped = canon.dispatch(provider, dataset, region, key, rec,
                                prov_args)
        if mapped is None:
            stats["unmapped_datasets"].add(f"{provider}:{dataset}")
            break  # whole dataset unmapped; counted once
        for ent, record, cls in mapped:
            rid = record.get("id", "")
            if ":" in rid and ident.parse(rid) is None and \
                    not rid.startswith("custom_"):
                qid += 1
                _quarantine(writer, provider, dataset, "bad_identity",
                            {"entity": ent, "id": rid})
                continue
            shard = f"{provider}__{dataset}__{region}"
            writer.write(ent, shard,
                         {"entity": ent, "id": rid,
                          "region": region, "provider": provider,
                          "revision": revision, "source_path": rel,
                          "record": record, "record_class": cls})
            shards.setdefault(ent, f"{shard}.jsonl.gz")
            n += 1
    stats["files"] += 1
    stats["records"] += n
    stats["malformed"] += malformed
    stats["quarantined_identity"] += qid
    stats["quarantined_parse"] += qparse
    stats["by_entity"][dataset] = stats["by_entity"].get(dataset, 0) + n
    new_state[rel] = {"sha256": fhash,
                      "mapping_version": mapping_version,
                      "shards": shards, "records": n}


def process_ndjson_file(path, provider, revision, region, dataset,
                        writer, stats, new_state, rel, force,
                        mapping_version, pack=""):
    """Elvlin path: token-preserving research records."""
    fhash = sha256_file(path)
    prev = new_state.get(rel)
    stale_output = bool(prev) and any(
        not os.path.exists(os.path.join(OUT, ent, fn))
        for ent, fn in (prev.get("shards") or {}).items())
    if not force and prev and not stale_output and \
            prev.get("sha256") == fhash and \
            prev.get("mapping_version") == mapping_version:
        stats["skipped_unchanged"] += 1
        return
    if prev and prev.get("shards"):
        for ent, fn in prev["shards"].items():
            p = os.path.join(OUT, ent, fn)
            if os.path.exists(p):
                os.remove(p)
    table = dataset
    n = malformed = qid = 0
    shard = f"{provider}__{pack}__{table}__{region}" if pack else \
        f"{provider}__{table}__{region}"
    for i, rec, err in iter_ndjson(path):
        if err == "malformed":
            malformed += 1
            _quarantine(writer, provider, dataset, "malformed_line",
                        {"line": i, "head": rec.get("$malformed", "")})
            continue
        nid, basis = elvlin_native_id(rec, table, i)
        # entity kind comes from caller-supplied dataset->entity map
        ent = stats["_elvlin_kind"].get(table, "rawrecord")
        if ent == "rawrecord":
            stats["unmapped_tables"].append(table)
            break
        cid = canon.cid(ent, region, nid)
        if _valid_identity(ent, region, nid) is None:
            qid += 1
            _quarantine(writer, provider, dataset, "bad_identity",
                        {"entity": ent, "native_id": nid})
            continue
        record = {
            "id": cid,
            "native_ids": {region: nid},
            "provenance": {
                "provider": provider, "revision": revision,
                "source": rel, "mapper": canon.MAPPER_VERSION,
                "class": "offline_modification", "original": False,
                "id_basis": basis, "table": table, "line": i},
            "native_fields": rec,
        }
        writer.write(ent, shard,
                     {"entity": ent, "id": cid, "region": region,
                      "provider": provider, "revision": revision,
                      "source_path": rel, "record": record,
                      "record_class": "research"})
        n += 1
    stats["files"] += 1
    stats["records"] += n
    stats["malformed"] += malformed
    stats["quarantined_identity"] += qid
    stats["by_entity"][f"elvlin:{table}"] = \
        stats["by_entity"].get(f"elvlin:{table}", 0) + n
    new_state[rel] = {"sha256": fhash,
                      "mapping_version": mapping_version,
                      "shards": {ent: f"{shard}.jsonl.gz"},
                      "records": n}


ELVLIN_TABLE_KIND = {
    "F_UNIT_MST": "unit", "F_UNIT_GROW_MST": "growthcurve",
    "F_UNIT_EXP_PATTERN_MST": "growthcurve",
    "F_UNIT_CLASS_UP_MST": "awakening",
    "F_UNIT_SERIES_NV_PIECE_MST": "awakening",
    "F_ABILITY_MST": "ability", "F_MAGIC_MST": "magic",
    "F_HIDDEN_SKILL_MST": "passive", "F_LIMITED_SKILL_MST": "passive",
    "F_LEADER_SKILL_MST": "leaderskill", "F_LIMITBURST_MST": "limitburst",
    "F_LIMITBURST_LV_MST": "limitburst",
    "F_EFFECT_MST": "effect", "F_EFFECT_GROUP_MST": "effectgroup",
    "F_CHAIN_FAMILY_MST": "chainfamily",
    "F_CHAIN_FAMILY_DETAIL_MST": "chainfamily",
    "F_FIELD_EFFECT_MST": "effect", "F_ENCOUNT_FIELD_MST": "battleruleprofile",
    "F_ITEM_MST": "item", "F_IMPORTANT_ITEM_MST": "item",
    "F_EQUIP_ITEM_MST": "equipment", "F_MATERIA_MST": "materia",
    "F_RECIPE_MST": "recipe", "F_VISION_CARD_MST": "visioncard",
    "F_VISION_CARD_GROW_MST": "visioncard",
    "F_MONSTER_DICTIONARY_MST": "enemy",
    "F_MONSTER_SKILL_SET_MST": "enemyskill",
    "F_AI_MST": "aiaction", "F_RB_AI_PATTERN_MST": "aiaction",
    "F_MISSION_MST": "mission", "F_QUEST_MST": "mission",
    "F_QUEST_SUB_MST": "questobjective", "F_STORY_MST": "storyseason",
    "F_STORY_SUB_MST": "storychapter", "F_STORY_EVENT_MST": "eventdefinition",
    "F_WORLD_MST": "world", "F_AREA_MST": "area", "F_MAP_ROUTE_MST": "maproute",
    "F_TOWN_MST": "town", "F_DUNGEON_MST": "dungeon",
    "F_GACHA_STORE_MST": "banner", "F_GACHA_DETAIL_EXTRA_MST": "banner",
    "F_GACHA_SELECT_UNIT_MST": "unitselector",
    "F_GACHA_SELECT_PRISM_MST": "unitselector",
    "F_SEASON_EVENT_GROUP_MST": "eventdefinition",
    "F_SEASON_EVENT_REWARD_MST": "eventreward",
    "F_SEASON_EVENT_ABILITY_MST": "ability",
    "F_CHALLENGE_MST": "trialdefinition", "F_SP_CHALLENGE_MST": "trialdefinition",
    "F_AWARD_MST": "reward", "F_TROPHY_MST": "reward", "F_BEAST_MST": "esper",
    "F_BEAST_SKILL_MST": "ability", "F_BEAST_GROW_MST": "growthcurve",
    "F_BEAST_EXP_PATTERN_MST": "growthcurve", "F_STORE_ITEM_MST": "shop",
    "F_EXCHANGE_SHOP_ITEM_MST": "exchangeoffer",
    "F_LOGIN_BONUS_MST": "reward", "F_GLORY_MISSION_MST": "mission",
    "F_RB_SS_MST": "scoringrule",
    "F_TFA_GAMBIT_MST": "eventdefinition",
    "F_PROCESS_TYPE_MST": "battleruleprofile",
}


def _discover():
    """Yield (path, provider, revision, region, dataset)."""
    for prov, rev in REVISIONS.items():
        if prov == "daddyraegen":
            continue  # handled by assets.build()
        if prov == "elvlin":
            base = os.path.join(CL, "extracted", "elvlin", rev)
            if not os.path.isdir(base):
                continue
            for pack in sorted(os.listdir(base)):
                mdir = os.path.join(base, pack, "static", "mst_decoded")
                if not os.path.isdir(mdir):
                    continue
                for fn in sorted(os.listdir(mdir)):
                    if fn.endswith(".ndjson"):
                        yield (os.path.join(mdir, fn), prov, rev,
                               ELVLIN_REGION, fn[:-7], pack)
            continue
        root = os.path.join(CL, "archives", prov, rev)
        if not os.path.isdir(root):
            continue
        for fn in sorted(os.listdir(root)):
            if not fn.endswith(".zip"):
                continue
            if prov == "danugore":
                region = "JP" if fn.startswith("jp_") else "GL"
                dataset = fn[:-4]
            else:
                region = "JP" if prov.endswith("-jp") else "GL"
                dataset = fn[:-4]
            yield (os.path.join(root, fn), prov, rev, region, dataset,
                   "")


def run(providers=None, force=False, limit_files=None):
    # Fail closed if the migrated archives/extracted datasets are not on the
    # verified external volume (protects against silent internal fallback).
    try:
        from assets import storage as _storage
        _storage.verify_data_layout()
    except Exception as exc:
        print(f"DATA LAYOUT ERROR: {exc}", file=sys.stderr)
        return 2
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(QUAR_DIR, exist_ok=True)
    mapping_version = canon.MAPPER_VERSION
    state = {"version": STATE_VERSION, "files": {}}
    if os.path.exists(STATE_PATH):
        try:
            old = json.load(open(STATE_PATH))
            if old.get("version") == STATE_VERSION:
                state["files"] = old.get("files", {})
        except (OSError, json.JSONDecodeError):
            pass
    new_state = dict(state["files"])
    stats = {"files": 0, "records": 0, "malformed": 0,
             "skipped_unchanged": 0, "quarantined_identity": 0,
             "quarantined_parse": 0, "by_entity": {},
             "unmapped_tables": [], "unmapped_datasets": set(),
             "_elvlin_kind": ELVLIN_TABLE_KIND}
    writer = ShardWriter()
    try:
        count = 0
        for path, prov, rev, region, dataset, pack in _discover():
            if providers and prov not in providers:
                continue
            rel = os.path.relpath(path, CL)
            if prov == "elvlin":
                process_ndjson_file(path, prov, rev, region, dataset,
                                    writer, stats, new_state, rel,
                                    force, mapping_version, pack=pack)
            else:
                process_json_file(path, prov, rev, region, dataset,
                                  writer, stats, new_state, rel, force,
                                  mapping_version)
            count += 1
            if limit_files and count >= limit_files:
                break
        if providers is None or "daddyraegen" in providers:
            import assets
            stats["daddyraegen"] = assets.build()
            new_state["daddyraegen/catalog"] = {
                "sha256": sha256_file(os.path.join(
                    CL, "archives", "daddyraegen", REVISIONS[
                        "daddyraegen"], "catalog", "unit_master.json")),
                "mapping_version": "asset-index-1",
                "shards": {}, "records": stats["daddyraegen"]["rows"]}
    finally:
        writer.close()
    stats["unmapped_datasets"] = sorted(stats["unmapped_datasets"])
    stats["unmapped_tables"] = sorted(set(stats["unmapped_tables"]))
    stats.pop("_elvlin_kind", None)
    tmp = STATE_PATH + ".tmp"
    json.dump({"version": STATE_VERSION, "files": new_state},
              open(tmp, "w"))
    os.replace(tmp, STATE_PATH)
    stats["output_dir"] = OUT
    return stats
