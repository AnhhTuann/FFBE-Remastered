"""V2.07 normalization pipeline — streaming, resumable, deterministic.

Sources (immutable, under content-local/):
  archives/aenigmatic-{gl,jp}/<rev>/*.zip   raw JSON payloads
  archives/danugore/ce7d98a/*.zip           raw JSON payloads
  extracted/elvlin/39/<pack>/.../*.ndjson   one JSON object/line
  archives/daddyraegen/f82d603/<cat>/...    asset files (metadata only)

Output: content-local/normalized/<provider>/<entity>.jsonl.gz
State:  content-local/normalized/state.json (sha256 incremental)
"""

from __future__ import annotations

import gzip
import hashlib
import json
import os
import sys
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "data_architecture"))
import identity as ident  # noqa: E402

CL = os.path.join(ROOT, "content-local")
OUT = os.path.join(CL, "normalized")
STATE_PATH = os.path.join(OUT, "state.json")

# dataset/pack name -> (entity_kind, region_hint)
AE_KIND = {
    "units": "unit", "unit_brave_shift": "braveshift",
    "unit_latent_skills": "latentability", "unit_selection": "unitselector",
    "skills_ability": "ability", "skills_magic": "magic",
    "skills_passive": "passive", "limitbursts": "limitburst",
    "field_effects": "effect", "items": "item", "equipment": "weapon",
    "materia": "materia", "recipes": "recipe", "vision_cards": "visioncard",
    "summons": "esper", "summons_boards": "esperboard",
    "summons_exp_patterns": "growthcurve",
    "summons_stat_patterns": "unitstats",
    "vision_cards_exp_patterns": "growthcurve",
    "vision_cards_stat_patterns": "unitstats",
    "monster_ai": "aiaction", "monster_skills": "enemyskill",
    "monster_skillsets": "enemyskill", "missions": "mission",
    "towns": "town", "dungeons": "dungeon", "worlds": "world",
    "currency_exchange": "exchangeoffer", "enhancements": "abilityenhancement",
    "expeditions": "mission", "leader_skills": "leaderskill",
    "rules": "battleruleprofile",
}
ELVLIN_TABLE_KIND = {
    "F_UNIT_MST": "unit", "F_UNIT_GROW_MST": "growthcurve",
    "F_UNIT_EXP_PATTERN_MST": "growthcurve", "F_UNIT_CLASS_UP_MST": "awakening",
    "F_UNIT_SERIES_NV_PIECE_MST": "awakening",
    "F_ABILITY_MST": "ability", "F_MAGIC_MST": "magic",
    "F_HIDDEN_SKILL_MST": "passive", "F_LIMITED_SKILL_MST": "passive",
    "F_LEADER_SKILL_MST": "leaderskill", "F_LIMITBURST_MST": "limitburst",
    "F_LIMITBURST_LV_MST": "limitburst",
    "F_EFFECT_MST": "effect", "F_EFFECT_GROUP_MST": "effectgroup",
    "F_CHAIN_FAMILY_MST": "chainfamily", "F_CHAIN_FAMILY_DETAIL_MST": "chainfamily",
    "F_FIELD_EFFECT_MST": "effect", "F_ENCOUNT_FIELD_MST": "battleruleprofile",
    "F_ITEM_MST": "item", "F_IMPORTANT_ITEM_MST": "item",
    "F_EQUIP_ITEM_MST": "weapon", "F_MATERIA_MST": "materia",
    "F_RECIPE_MST": "recipe", "F_VISION_CARD_MST": "visioncard",
    "F_VISION_CARD_GROW_MST": "visioncard",
    "F_MONSTER_DICTIONARY_MST": "enemy", "F_MONSTER_SKILL_SET_MST": "enemyskill",
    "F_AI_MST": "aiaction", "F_RB_AI_PATTERN_MST": "aiaction",
    "F_MISSION_MST": "mission", "F_QUEST_MST": "mission",
    "F_QUEST_SUB_MST": "questobjective", "F_STORY_MST": "storyseason",
    "F_STORY_SUB_MST": "storychapter", "F_STORY_EVENT_MST": "eventdefinition",
    "F_WORLD_MST": "world", "F_AREA_MST": "area", "F_MAP_ROUTE_MST": "maproute",
    "F_TOWN_MST": "town", "F_DUNGEON_MST": "dungeon",
    "F_GACHA_STORE_MST": "banner", "F_GACHA_DETAIL_EXTRA_MST": "banner",
    "F_GACHA_SELECT_UNIT_MST": "unitselector", "F_GACHA_SELECT_PRISM_MST": "unitselector",
    "F_SEASON_EVENT_GROUP_MST": "eventdefinition",
    "F_SEASON_EVENT_REWARD_MST": "eventreward",
    "F_SEASON_EVENT_ABILITY_MST": "ability", "F_CHALLENGE_MST": "trialdefinition",
    "F_SP_CHALLENGE_MST": "trialdefinition", "F_AWARD_MST": "reward",
    "F_TROPHY_MST": "reward", "F_BEAST_MST": "esper",
    "F_BEAST_SKILL_MST": "ability", "F_BEAST_GROW_MST": "growthcurve",
    "F_BEAST_EXP_PATTERN_MST": "growthcurve", "F_STORE_ITEM_MST": "shop",
    "F_EXCHANGE_SHOP_ITEM_MST": "exchangeoffer", "F_LOGIN_BONUS_MST": "reward",
    "F_GLORY_MISSION_MST": "mission", "F_RB_SS_MST": "scoringrule",
    "F_TFA_GAMBIT_MST": "eventdefinition", "F_PROCESS_TYPE_MST": "battleruleprofile",
}


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def iter_json_payload(path):
    """Yield (key, record) from raw-JSON .zip or real zip members."""
    with open(path, "rb") as fh:
        head = fh.read(2)
    if head == b"PK":
        with zipfile.ZipFile(path) as zf:
            for name in zf.namelist():
                if name.endswith((".json", ".ndjson", ".txt")) or "." not in name.rsplit("/", 1)[-1]:
                    try:
                        data = json.loads(zf.read(name))
                    except Exception:
                        continue
                    yield from _iter_records(data, name)
    else:
        try:
            data = json.load(open(path, encoding="utf-8"))
        except Exception:
            return
        yield from _iter_records(data, os.path.basename(path))


def _iter_records(data, source_name):
    if isinstance(data, dict):
        if all(isinstance(v, dict) for v in data.values()) and data:
            for k, v in data.items():
                yield str(k), v
        else:
            yield source_name, data
    elif isinstance(data, list):
        for i, v in enumerate(data):
            yield f"{source_name}[{i}]", v


def iter_ndjson(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        for i, line in enumerate(fh):
            line = line.strip()
            if not line:
                continue
            try:
                yield i, json.loads(line)
            except json.JSONDecodeError:
                yield i, {"$malformed": line[:200]}


def native_id_of(record, fallback):
    """Best-effort native id: first plausible scalar value."""
    if isinstance(record, dict):
        for v in record.values():
            if isinstance(v, str) and 4 <= len(v) <= 40 \
                    and v.replace("_", "").replace("-", "").isalnum() \
                    and any(c.isdigit() for c in v):
                return v
            if isinstance(v, int) and v > 0:
                return str(v)
    return str(fallback)


def make_record(entity, region, native_id, form, record, provider,
                revision, source_path):
    cid = ident.serialize(entity, region, str(native_id), form)
    return {
        "entity": entity,
        "id": cid,
        "region": region,
        "provider": provider,
        "revision": revision,
        "source_path": source_path,
        "record": {
            "id": cid,
            "provenance": {
                "provider": provider, "revision": revision,
                "source": source_path, "original": provider != "elvlin",
                "class": ("original_shipped" if provider != "elvlin"
                          else "offline_modification"),
            },
            "native_fields": record if isinstance(record, dict) else
                             {"value": record},
        },
        "form": form,
    }


def process_file(path, provider, revision, region, entity_kind,
                 out_handles, stats, state, force=False):
    fhash = sha256_file(path)
    rel = os.path.relpath(path, CL)
    if not force and state.get(rel) == fhash:
        stats["skipped_unchanged"] += 1
        return
    n = 0
    malformed = 0
    if path.endswith(".ndjson"):
        for i, rec in iter_ndjson(path):
            if "$malformed" in rec:
                malformed += 1
                continue
            nid = native_id_of(rec, f"{os.path.basename(path)}:{i}")
            row = make_record(entity_kind, region, nid, "base", rec,
                              provider, revision, rel)
            out_handles[entity_kind].write(
                json.dumps(row, ensure_ascii=False) + "\n")
            n += 1
    else:
        for key, rec in iter_json_payload(path):
            nid = str(rec.get("id", key)) if isinstance(rec, dict) else str(key)
            row = make_record(entity_kind, region, nid, "base", rec,
                              provider, revision, rel)
            out_handles[entity_kind].write(
                json.dumps(row, ensure_ascii=False) + "\n")
            n += 1
    stats["files"] += 1
    stats["records"] += n
    stats["malformed"] += malformed
    state[rel] = fhash


def run(providers=None, force=False, limit_files=None):
    os.makedirs(OUT, exist_ok=True)
    state = {}
    if os.path.exists(STATE_PATH):
        state = json.load(open(STATE_PATH))
    stats = {"files": 0, "records": 0, "malformed": 0, "skipped_unchanged": 0,
             "by_entity": {}, "unmapped_tables": []}
    new_state = dict(state)
    # group outputs per entity
    handles = {}

    def handle_for(entity, region):
        key = (entity, region)
        if key not in handles:
            d = os.path.join(OUT, entity)
            os.makedirs(d, exist_ok=True)
            handles[key] = gzip.open(
                os.path.join(d, f"{region}.jsonl.gz"), "at",
                encoding="utf-8")
        return handles[key]

    try:
        # aEnigmatic GL/JP + DanUgore: archives/<prov>/<rev>/*.zip
        for prov in (providers or ["aenigmatic-gl", "aenigmatic-jp",
                                   "danugore"]):
            root = os.path.join(CL, "archives", prov)
            if not os.path.isdir(root):
                continue
            rev = os.listdir(root)[0]
            for fn in sorted(os.listdir(os.path.join(root, rev))):
                if not fn.endswith(".zip"):
                    continue
                if prov == "danugore":
                    region = "JP" if fn.startswith("jp_") else "GL"
                else:
                    region = "JP" if "jp" in prov else "GL"
                ds = fn[:-4].split("_", 1)[-1] if prov == "danugore" else fn[:-4]
                kind = AE_KIND.get(ds, AE_KIND.get(fn[:-4], "item"))
                path = os.path.join(root, rev, fn)
                # open per-file handle lazily inside process via wrapper
                before = stats["records"]
                h = {kind: handle_for(kind, region)}
                process_file(path, prov, rev, region, kind, h, stats,
                             new_state, force)
                stats["by_entity"][kind] = stats["by_entity"].get(kind, 0) \
                    + stats["records"] - before
                if limit_files and stats["files"] >= limit_files:
                    break
        # Elvlin ndjson
        if providers is None or "elvlin" in providers:
            base = os.path.join(CL, "extracted", "elvlin", "39")
            for pack in sorted(os.listdir(base)):
                mdir = os.path.join(base, pack, "static", "mst_decoded")
                if not os.path.isdir(mdir):
                    continue
                for fn in sorted(os.listdir(mdir)):
                    if not fn.endswith(".ndjson"):
                        continue
                    table = fn[:-7]
                    kind = ELVLIN_TABLE_KIND.get(table)
                    if kind is None:
                        stats.setdefault("unmapped_tables", []).append(table)
                        continue
                    path = os.path.join(mdir, fn)
                    before = stats["records"]
                    h = {kind: handle_for(kind, "GL")}
                    process_file(path, "elvlin", "39", "GL", kind, h,
                                 stats, new_state, force)
                    stats["by_entity"][kind] = stats["by_entity"].get(
                        kind, 0) + stats["records"] - before
                    if limit_files and stats["files"] >= limit_files:
                        break
                if limit_files and stats["files"] >= limit_files:
                    break
    finally:
        for h in handles.values():
            h.close()
    # atomic-ish state write
    tmp = STATE_PATH + ".tmp"
    json.dump(new_state, open(tmp, "w"))
    os.replace(tmp, STATE_PATH)
    stats["output_dir"] = OUT
    return stats
