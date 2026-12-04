"""V2.07.5 canonical field mappers.

Each mapper converts one native record into canonical schema-shaped
dicts. Output records keep the full native payload under ``native_fields``
so unmapped semantics stay inspectable. Nothing is invented: fields that
cannot be evidenced stay absent or ``{"$unresolved": reason}``.

Mappers return ``(entity, fields)`` tuples; the pipeline wraps them with
identity, provenance and record_class.
"""

from __future__ import annotations

MAPPER_VERSION = "canon-3"


import re as _re

_NATIVE_OK = _re.compile(r"[^A-Za-z0-9_\-\.]")


def _sanitize_nid(nid):
    s = _NATIVE_OK.sub("_", str(nid))
    return s.strip("_") or "0"


def cid(entity, region, native_id, form="base"):
    return f"{entity}:{region}:{_sanitize_nid(native_id)}@{form}"


def _idref(entity, region, native_id, form="base"):
    return cid(entity, region, native_id, form)


def _u(reason):
    return {"$unresolved": reason}


def _prov(provider, revision, source):
    return {
        "provider": provider,
        "revision": revision,
        "source": source,
        "mapper": MAPPER_VERSION,
        "class": ("original_shipped" if provider != "elvlin"
                  else "offline_modification"),
        "original": provider != "elvlin",
    }


def _rec(entity, region, nid, fields, provider, revision, source,
         native, form="base", cls="canonical"):
    out = {"id": cid(entity, region, nid, form)}
    out.update(fields)
    out["native_fields"] = native if isinstance(native, dict) else \
        {"value": native}
    out["provenance"] = _prov(provider, revision, source)
    return entity, out, cls


# ---------------------------------------------------------------- aEnigmatic

def map_ae_units(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    rarity = rec.get("rarity_max", rec.get("rarity_min"))
    fields = {"native_ids": {region: str(nid)}}
    if isinstance(rarity, int):
        fields["rarity"] = rarity
    roles = []
    for fv in (rec.get("entries") or {}).values():
        if isinstance(fv, dict):
            roles.extend(fv.get("roles") or [])
    if roles:
        fields["roles"] = sorted(set(roles))
    fields["forms"] = [
        _idref("unitform", region, str(k))
        for k in (rec.get("entries") or {})]
    yield _rec("unit", region, str(nid), fields, provider, revision,
               source, rec)
    unit_id = _idref("unit", region, str(nid))
    for fk, fv in (rec.get("entries") or {}).items():
        if not isinstance(fv, dict):
            continue
        ff = {"unit_ref": unit_id, "form_kind": "base"}
        keep = {k: fv[k] for k in ("rarity", "roles", "categories",
                                   "exp_pattern", "stat_pattern")
                if k in fv}
        if keep:
            ff["stats_override"] = keep
        if fv.get("leader_skill_id") is not None:
            ff["leader_skill"] = _idref(
                "leaderskill", region, str(fv["leader_skill_id"]))
        stats = fv.get("stats")
        if isinstance(stats, dict):
            yield _rec("unitstats", region, str(fk),
                       {"form_ref": _idref("unitform", region, str(fk)),
                        "source_fields": stats},
                       provider, revision, source, stats)
        yield _rec("unitform", region, str(fk), ff, provider, revision,
                   source, fv)


def _ability_fields(rec):
    f = {"kind": "active"}
    if isinstance(rec.get("cost"), int):
        f["mp_cost"] = rec["cost"]
    ac = rec.get("attack_count")
    if isinstance(ac, list) and len(ac) == 1 and isinstance(ac[0], int):
        f["multihit"] = ac[0]
    if rec.get("damage_type"):
        f["damage_family"] = str(rec["damage_type"]).lower()
    elif rec.get("move_type") is not None:
        f["damage_family"] = "unknown"
    if rec.get("element_inflict"):
        f["native_element_inflict"] = rec["element_inflict"]
    eff = rec.get("effects")
    if isinstance(eff, list):
        f["effects"] = [_idref("effect", "GL", str(e))
                        for e in eff]  # region patched by caller
    return f


def map_ae_ability(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    f = _ability_fields(rec)
    if f.get("effects"):
        f["effects"] = [e.replace(":GL:", f":{region}:")
                        for e in f["effects"]]
    yield _rec("ability", region, str(nid), f, provider, revision,
               source, rec)


def map_ae_magic(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    aref = _idref("ability", region, str(nid))
    # convention: co-generated ability shell (form="base") carries
    # kind="magic" so magic.ability_ref resolves to a real record
    yield _rec("ability", region, str(nid), {"kind": "magic"},
               provider, revision, source, {})
    f = {"ability_ref": aref}
    if rec.get("magic_type") is not None:
        f["tier"] = rec["magic_type"] if isinstance(
            rec["magic_type"], int) else None
        if f["tier"] is None:
            f.pop("tier")
    if isinstance(rec.get("cost"), int):
        f["mp_cost"] = rec["cost"]
    yield _rec("magic", region, str(nid), f, provider, revision, source,
               rec)


def map_ae_passive(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    eff = rec.get("effects")
    effects = []
    if isinstance(eff, list):
        effects = [_idref("effect", region, str(e)) for e in eff]
    yield _rec("passive", region, str(nid),
               {"trigger": "unknown", "effects": effects},
               provider, revision, source, rec)


def map_ae_limitburst(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    levels = rec.get("levels")
    lvl_ids = []
    max_level = None
    if isinstance(levels, dict):
        keys = sorted(int(k) for k in levels.keys()
                      if str(k).isdigit())
        lvl_ids = [cid("limitburst", region, str(nid), f"lv{k}")
                   for k in keys]
        max_level = keys[-1] if keys else None
    elif isinstance(levels, list):
        lvl_ids = [cid("limitburst", region, str(nid), f"lv{i + 1}")
                   for i in range(len(levels))]
        max_level = len(levels)
    f = {"unit_ref": _idref("unit", region, str(nid)),
         "levels": lvl_ids}
    if max_level:
        f["max_level"] = max_level
    yield _rec("limitburst", region, str(nid), f, provider, revision,
               source, rec)


def map_ae_effect(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    yield _rec("effect", region, str(nid),
               {"code": f"unmapped_{nid}", "semantics": "unknown"},
               provider, revision, source, rec)


def map_ae_item(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    t = str(rec.get("type") or "").lower()
    if "element" in t or "token" in t:
        kind = "currency_item"
    elif "key" in t or "important" in t:
        kind = "key_item"
    elif "material" in t or "craft" in t:
        kind = "material"
    else:
        kind = "consumable"
    f = {"item_kind": kind}
    if isinstance(rec.get("stack_size"), int):
        f["stack_limit"] = rec["stack_size"]
    usable = []
    if rec.get("usable_in_combat"):
        usable.append("combat")
    if rec.get("usable_in_exploration"):
        usable.append("exploration")
    if usable:
        f["usable_in"] = usable
    yield _rec("item", region, str(nid), f, provider, revision, source,
               rec)


_WEAPON_TYPES = {"sword", "great sword", "short sword", "katana", "axe",
                 "spear", "bow", "gun", "staff", "rod", "dagger", "fist",
                 "hammer", "mace", "whip", "tome", "book", "harp",
                 "instrument", "pole", "wand", "weapon", "knife",
                 "claw", "scythe", "tonfa", "saw", "chuck", "gauntlet"}


def _equip_entity(rec):
    slot = str(rec.get("slot") or "").lower()
    typ = str(rec.get("type") or "").lower()
    if slot == "weapon" or typ in _WEAPON_TYPES or "sword" in typ \
            or "axe" in typ or "spear" in typ or "bow" in typ \
            or "gun" in typ or "staff" in typ or "rod" in typ \
            or "dagger" in typ or "katana" in typ or "fist" in typ \
            or "hammer" in typ or "mace" in typ or "whip" in typ \
            or "tome" in typ or "harp" in typ:
        return "weapon"
    if slot == "accessory" or "accessory" in typ or "ring" in typ \
            or "earring" in typ:
        return "accessory"
    return "armor"


def map_ae_equipment(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    ent = _equip_entity(rec)
    stats = rec.get("stats") if isinstance(rec.get("stats"), dict) else {}
    f = {"equip_kind": str(rec.get("type") or "unknown")}
    if ent == "weapon":
        f["weapon_type"] = str(rec.get("type") or "unknown")
        if rec.get("is_twohanded") is not None:
            f["hands"] = "two" if rec["is_twohanded"] else "one"
        if isinstance(stats, dict):
            f["stats"] = stats
        if isinstance(rec.get("dmg_variance"), (int, float)):
            f["variance"] = rec["dmg_variance"]
    elif ent == "armor":
        f["slot"] = str(rec.get("slot") or "unknown")
        if stats:
            f["stats"] = stats
    else:
        if stats:
            f["stats"] = stats
        skills = rec.get("skills")
        if isinstance(skills, list):
            f["passive_effects"] = [
                _idref("ability", region, str(s)) for s in skills]
    yield _rec(ent, region, str(nid), f, provider, revision, source,
               rec)


def map_ae_materia(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    yield _rec("materia", region, str(nid),
               {"slot_kind": "unknown", "granted_effects": []},
               provider, revision, source, rec)


def map_ae_recipe(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    item_ref = rec.get("item")
    out = None
    if isinstance(item_ref, str) and ":" in item_ref:
        _, _, native = item_ref.partition(":")
        out = _idref("item", region, native)
    inputs = {}
    mats = rec.get("mats")
    if isinstance(mats, dict):
        for k, v in mats.items():
            native = k.split(":")[-1]
            inputs[native] = v
    f = {"inputs": inputs, "kind": "craft"}
    f["output"] = out or _u("no output item in source")
    yield _rec("recipe", region, str(nid), f, provider, revision,
               source, rec)


def _wrap_simple(entity, region, nid, fields, prov_args, rec,
                 cls="canonical", form="base"):
    provider, revision, source = prov_args
    return _rec(entity, region, str(nid), fields, provider, revision,
                source, rec, form=form, cls=cls)


def map_ae_visioncard(region, nid, rec, prov_args):
    f = {}
    if isinstance(rec.get("rarity"), int):
        f["rarity"] = rec["rarity"]
    if isinstance(rec.get("stats"), dict):
        f["stats"] = rec["stats"]
    skills = rec.get("skills")
    if isinstance(skills, dict):
        ids = []
        for v in skills.values():
            if isinstance(v, list):
                ids.extend(str(x) for x in v)
        if ids:
            f["abilities"] = [_idref("ability", region, i) for i in ids]
    yield _wrap_simple("visioncard", region, nid, f, prov_args, rec)


def map_ae_esper(region, nid, rec, prov_args):
    f = {"kind": "esper"}
    skill = rec.get("skill")
    if skill is not None:
        f["skills"] = [_idref("ability", region, str(skill))]
    entries = rec.get("entries")
    if isinstance(entries, list) and entries and \
            isinstance(entries[0], dict) and \
            isinstance(entries[0].get("stats"), dict):
        f["stats"] = entries[0]["stats"]
    yield _wrap_simple("esper", region, nid, f, prov_args, rec)


def map_ae_esperboard(region, nid, rec, prov_args):
    nodes = list(rec.keys()) if isinstance(rec, dict) else []
    yield _wrap_simple("esperboard", region, nid,
                       {"nodes": nodes,
                        "esper_ref": _u("board->esper link by shared key "
                                        "unverified")},
                       prov_args, rec, cls="research")


def map_ae_growthcurve(region, nid, rec, prov_args):
    yield _wrap_simple("growthcurve", region, nid,
                       {"unit_ref": _u("pattern table: no unit link"),
                        "stat": "pattern", "per_level": {}},
                       prov_args, rec, cls="research")


def map_ae_aiaction(region, nid, rec, prov_args):
    f = {}
    sk = rec.get("skills")
    if isinstance(sk, (int, str)) and str(sk) not in ("0", "None"):
        f["skill_ref"] = _idref("ability", region, str(sk))
    yield _wrap_simple("aiaction", region, nid, f, prov_args, rec)


def map_ae_enemyskillset(region, nid, rec, prov_args):
    """monster_skillsets: {monster, skills:[ids]} -> enemy + enemyskill."""
    skills = rec.get("skills") or []
    refs = []
    seen = set()
    for s in skills:
        sid = str(s)
        if sid in seen:
            continue
        seen.add(sid)
        refs.append(_idref("enemyskill", region, sid))
        yield _wrap_simple("enemyskill", region, sid,
                           {"ability_ref": _idref("ability", region, sid)},
                           prov_args, {"set": nid, "skill": sid},
                           cls="research")
    yield _wrap_simple("enemy", region, nid,
                       {"skillsets": refs, "provenance_extra": True},
                       prov_args, rec)


def map_ae_enemyskill(region, nid, rec, prov_args):
    """monster_skills rows are enemy skill definitions -> ability."""
    yield _wrap_simple("ability", region, nid,
                       {"kind": "enemy", "damage_family":
                        str(rec.get("attack_type") or "unknown").lower()},
                       prov_args, rec)


def map_ae_mission(region, nid, rec, prov_args):
    f = {}
    t = str(rec.get("type") or "").lower()
    if t:
        f["kind"] = t
    if rec.get("repeatable") is not None:
        f["repeatable"] = bool(rec["repeatable"])
    rewards = rec.get("rewards")
    if isinstance(rewards, list):
        rrefs = []
        for i, r in enumerate(rewards):
            if isinstance(r, dict):
                rid = r.get("id") or r.get("reward_id") or i
                rrefs.append(_idref("reward", region, f"{nid}_{rid}"))
                yield _wrap_simple("reward", region, f"{nid}_{rid}",
                                   {"kind": str(r.get("type") or
                                                "mission_reward").lower(),
                                    "count": r.get("amount", 1)},
                                   prov_args, r, cls="research")
        if rrefs:
            f["rewards"] = rrefs
    yield _wrap_simple("mission", region, nid, f, prov_args, rec)


def map_ae_town(region, nid, rec, prov_args):
    f = {}
    if rec.get("world_id") is not None:
        f["world_ref"] = _idref("world", region, str(rec["world_id"]))
    yield _wrap_simple("town", region, nid, f, prov_args, rec)


def map_ae_dungeon(region, nid, rec, prov_args):
    yield _wrap_simple("dungeon", region, nid, {}, prov_args, rec)


def map_ae_world(region, nid, rec, prov_args):
    yield _wrap_simple("world", region, nid, {}, prov_args, rec)


def map_ae_exchange(region, nid, rec, prov_args):
    """currency_exchange: {currency_name: [offers]} or offer list."""
    groups = []
    if isinstance(rec, dict):
        for cname, offers in rec.items():
            if isinstance(offers, list):
                for i, o in enumerate(offers):
                    if isinstance(o, dict):
                        groups.append((f"{cname}_{i}", o))
    elif isinstance(rec, list):
        for i, o in enumerate(rec):
            if isinstance(o, dict):
                groups.append((f"{nid}_{i}", o))
    for suffix, o in groups:
        rid = o.get("reward_id")
        rtype = str(o.get("reward_type") or "item").lower()
        ref_ent = {"item": "item", "equip": "weapon",
                   "ability": "ability", "magic": "magic"}.get(rtype)
        fields = {"kind": f"exchange_{rtype}",
                  "count": o.get("amount") or 1}
        if ref_ent and rid is not None:
            fields["ref"] = _idref(ref_ent, region, str(rid))
        yield _wrap_simple("reward", region, suffix, fields,
                           prov_args, o, cls="research")


def map_ae_enhancement(region, nid, rec, prov_args):
    new_id = rec.get("skill_id_new")
    f = {"requirements": {
        "cost": rec.get("cost"), "units": rec.get("units")}}
    if new_id is not None:
        f["ability_ref"] = _idref("ability", region, str(new_id))
    else:
        f["ability_ref"] = _u("no skill_id_new")
    yield _wrap_simple("abilityenhancement", region, nid, f,
                       prov_args, rec, cls="research")


def map_ae_leaderskill(region, nid, rec, prov_args):
    skills = rec.get("skills") or []
    f = {"effects": [_idref("ability", region, str(s)) for s in skills]}
    yield _wrap_simple("leaderskill", region, nid, f, prov_args, rec)


def map_ae_latent(region, nid, rec, prov_args):
    yield _wrap_simple("latentability", region, nid,
                       {"kind": "unit_latent", "effects": []},
                       prov_args, rec)


def map_ae_braveshift(region, nid, rec, prov_args):
    f = {"unit_ref": _u("brave shift record lacks unit link"),
         "effects": []}
    for k, ck in (("duration", "duration"), ("cooldown", "cooldown")):
        if rec.get(k) is not None:
            f[ck] = rec[k]
    yield _wrap_simple("braveshift", region, nid, f, prov_args, rec,
                       cls="research")


def map_ae_unitselector(region, nid, rec, prov_args):
    yield _wrap_simple("unitselector", region, nid,
                       {"pool_ref": _u("selector pool not in source"),
                        "eligible": [], "choice_count": 1},
                       prov_args, rec, cls="research")


def map_ae_ruleprofile(region, nid, rec, prov_args):
    yield _wrap_simple("battleruleprofile", region, nid,
                       {"region": region, "era": "unknown",
                        "version": 1}, prov_args, rec)


def map_ae_questobjective(region, nid, rec, prov_args):
    yield _wrap_simple("questobjective", region, nid,
                       {"mission_ref": _u("parent mission not linked"),
                        "kind": "unknown"}, prov_args, rec,
                       cls="research")


AE_MAPPERS = {
    "units": map_ae_units,
    "skills_ability": map_ae_ability,
    "skills_magic": map_ae_magic,
    "skills_passive": map_ae_passive,
    "limitbursts": map_ae_limitburst,
    "field_effects": map_ae_effect,
    "items": map_ae_item,
    "equipment": map_ae_equipment,
    "materia": map_ae_materia,
    "recipes": map_ae_recipe,
    "vision_cards": map_ae_visioncard,
    "summons": map_ae_esper,
    "summons_boards": map_ae_esperboard,
    "summons_exp_patterns": map_ae_growthcurve,
    "summons_stat_patterns": map_ae_growthcurve,
    "vision_cards_exp_patterns": map_ae_growthcurve,
    "vision_cards_stat_patterns": map_ae_growthcurve,
    "monster_ai": map_ae_aiaction,
    "monster_skills": map_ae_enemyskill,
    "monster_skillsets": map_ae_enemyskillset,
    "missions": map_ae_mission,
    "towns": map_ae_town,
    "dungeons": map_ae_dungeon,
    "worlds": map_ae_world,
    "currency_exchange": map_ae_exchange,
    "enhancements": map_ae_enhancement,
    "expeditions": map_ae_mission,
    "leader_skills": map_ae_leaderskill,
    "unit_latent_skills": map_ae_latent,
    "unit_brave_shift": map_ae_braveshift,
    "unit_selection": map_ae_unitselector,
    "rules": map_ae_ruleprofile,
}


# ---------------------------------------------------------------- DanUgore

def _du_stats(stats):
    out = {}
    keymap = {"hp": "hp", "mp": "mp", "atk": "atk", "def": "def",
              "int": "mag", "mnd": "spr", "mag": "mag", "spr": "spr"}
    if isinstance(stats, dict):
        for k, v in stats.items():
            canon = keymap.get(str(k).lower())
            if canon and isinstance(v, dict):
                base = v.get("base")
                try:
                    out[canon] = int(base)
                except (TypeError, ValueError):
                    pass
    return out


def map_du_unit(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    series = rec.get("series") or nid
    unit_id = _idref("unit", region, str(series))
    f = {"native_ids": {region: str(nid)}}
    if isinstance(rec.get("rarity"), int):
        f["rarity"] = rec["rarity"]
    if rec.get("job"):
        f["category"] = str(rec["job"])
    yield _rec("unit", region, str(series),
               {k: v for k, v in f.items() if k != "native_ids"} |
               {"native_ids": {region: str(series)}},
               provider, revision, source, {"series": series})
    st = _du_stats(rec.get("stats"))
    ff = {"unit_ref": unit_id, "form_kind": "base",
          "stats_override": {"rarity": rec.get("rarity")}}
    yield _rec("unitform", region, str(nid), ff, provider, revision,
               source, rec)
    if st:
        yield _rec("unitstats", region, str(nid),
                   {"form_ref": _idref("unitform", region, str(nid)),
                    **st, "source_fields": rec.get("stats")},
                   provider, revision, source, rec.get("stats"))
    lb = rec.get("lb")
    if isinstance(lb, dict):
        levels = lb.get("levels")
        max_level = None
        lvl_ids = []
        if isinstance(levels, dict):
            keys = sorted(int(k) for k in levels if str(k).isdigit())
            max_level = keys[-1] if keys else None
            lvl_ids = [cid("limitburst", region, str(nid), f"lv{k}")
                       for k in keys]
        lf = {"unit_ref": unit_id, "levels": lvl_ids}
        if max_level:
            lf["max_level"] = max_level
        yield _rec("limitburst", region, str(nid), lf, provider,
                   revision, source, lb)


def map_du_ability(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    f = {"kind": "active"}
    if isinstance(rec.get("mp_cost"), int):
        f["mp_cost"] = rec["mp_cost"]
    dmg = rec.get("dmg_type")
    if dmg:
        f["damage_family"] = str(dmg).lower()
    yield _rec("ability", region, str(nid), f, provider, revision,
               source, rec)


def map_du_magic(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    aref = _idref("ability", region, str(nid))
    yield _rec("ability", region, str(nid), {"kind": "magic"},
               provider, revision, source, {}, form="magic")
    f = {"ability_ref": aref}
    lvl = rec.get("level")
    if isinstance(lvl, int):
        f["tier"] = lvl
    yield _rec("magic", region, str(nid), f, provider, revision,
               source, rec)


def map_du_limitburst(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    levels = rec.get("levels")
    lvl_ids, max_level = [], None
    if isinstance(levels, list):
        lvl_ids = [cid("limitburst", region, str(nid), f"lv{i + 1}")
                   for i in range(len(levels))]
        max_level = len(levels)
    f = {"unit_ref": _idref("unit", region, str(nid)),
         "levels": lvl_ids}
    if max_level:
        f["max_level"] = max_level
    if rec.get("elements"):
        pass  # elements live in native_fields
    yield _rec("limitburst", region, str(nid), f, provider, revision,
               source, rec)


def map_du_equip(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    et = str(rec.get("equip_type") or "").lower()
    boosts = rec.get("boosts") if isinstance(rec.get("boosts"),
                                            dict) else {}
    stats = {k: v for k, v in boosts.items() if isinstance(v, int)}
    if et in _WEAPON_TYPES or any(w in et for w in
                                  ("sword", "axe", "spear", "bow", "gun",
                                   "staff", "rod", "dagger", "katana",
                                   "fist", "hammer", "mace", "whip",
                                   "tome", "harp", "knife", "claw")):
        ent = "weapon"
        f = {"equip_kind": et or "unknown", "weapon_type": et or "unknown",
             "stats": stats}
        dr = rec.get("damage_range")
        if isinstance(dr, dict):
            try:
                f["variance"] = (int(dr["max"]) - int(dr["min"])) / 2
            except (KeyError, TypeError, ValueError, ZeroDivisionError):
                pass
    elif "accessory" in et or "ring" in et or "earring" in et:
        ent = "accessory"
        f = {"equip_kind": et or "unknown", "stats": stats}
    else:
        ent = "armor"
        f = {"equip_kind": et or "unknown", "slot": et or "unknown",
             "stats": stats}
    yield _rec(ent, region, str(nid), f, provider, revision, source,
               rec)


def map_du_item(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    t = str(rec.get("type") or rec.get("item_type") or "").lower()
    kind = ("key_item" if "important" in t or "key" in t else
            "material" if "material" in t else "consumable")
    f = {"item_kind": kind}
    ms = rec.get("max_stack")
    if isinstance(ms, int):
        f["stack_limit"] = ms
    yield _rec("item", region, str(nid), f, provider, revision, source,
               rec)


def map_du_materia(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    ge = []
    skills = rec.get("skills")
    if isinstance(skills, dict):
        for grp in ("abilities", "magic"):
            for s in skills.get(grp) or []:
                ent = "ability" if grp == "abilities" else "magic"
                ge.append(_idref(ent, region, str(s.get("id", ""))))
    yield _rec("materia", region, str(nid),
               {"slot_kind": "unknown", "granted_effects": ge},
               provider, revision, source, rec)


def map_du_recipe(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    inputs = {}
    for m in rec.get("materials") or []:
        if isinstance(m, dict) and m.get("id") is not None:
            inputs[str(m["id"])] = m.get("quantity", 1)
    crafts = rec.get("crafts")
    out = None
    if isinstance(crafts, dict) and crafts.get("id") is not None:
        ent = {"ITEM": "item", "EQUIP": "weapon"}.get(
            str(crafts.get("type", "")).upper(), "item")
        out = _idref(ent, region, str(crafts["id"]))
    f = {"inputs": inputs, "kind": "craft",
         "output": out or _u("no craft output")}
    yield _rec("recipe", region, str(nid), f, provider, revision,
               source, rec)


def map_du_beast(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    forms = rec.get("forms") or {}
    # each form has beast_id + stats; emit esper + esperboard link
    first = next(iter(forms.values()), {}) if forms else {}
    f = {"kind": "esper"}
    st = _du_stats(first.get("stats"))
    if st:
        f["stats"] = st
    yield _rec("esper", region, str(nid), f, provider, revision,
               source, rec)
    board_id = rec.get("board_id")
    if board_id is not None:
        yield _rec("esperboard", region, str(board_id),
                   {"esper_ref": _idref("esper", region, str(nid)),
                    "nodes": [str(k) for k in forms]},
                   provider, revision, source, rec)


def map_du_learns(region, nid, rec, prov_args):
    """learns: {rarity: {abilities:[{id}], magic:[{id}]}} -> unitform."""
    provider, revision, source = prov_args
    skills = []
    for grp in rec.values():
        if not isinstance(grp, dict):
            continue
        for s in (grp.get("abilities") or []) + \
                (grp.get("magic") or []):
            if isinstance(s, dict) and s.get("id") is not None:
                ent = "magic" if s in (grp.get("magic") or []) \
                    else "ability"
                skills.append(_idref(ent, region, str(s["id"])))
    yield _rec("unitform", region, str(nid),
               {"unit_ref": _idref("unit", region, str(nid)),
                "form_kind": "base", "skills": sorted(set(skills))},
               provider, revision, source, rec, cls="research")


def map_du_enhance(region, nid, rec, prov_args):
    if not isinstance(rec, dict):
        return
    provider, revision, source = prov_args
    new_id = rec.get("skill_id_new") or rec.get("new_id")
    f = {"ability_ref": _idref("ability", region, str(new_id))
         if new_id is not None else _u("no new skill id")}
    yield _rec("abilityenhancement", region, nid, f, provider,
               revision, source, rec, cls="research")


def map_du_ai(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    f = {}
    acts = rec.get("actions") or []
    if acts and isinstance(acts[0], dict):
        a = acts[0]
        if a.get("priority") is not None:
            f["priority"] = a["priority"]
    skills = rec.get("skills") or []
    if skills:
        f["skill_ref"] = _idref("ability", region, str(skills[0]))
    yield _rec("aiaction", region, nid, f, provider, revision, source,
               rec)


def map_du_monskill(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    yield _rec("ability", region, nid, {"kind": "enemy"},
               provider, revision, source, rec)


def map_du_reward(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    yield _rec("reward", region, nid,
               {"kind": "colosseum",
                "count": 1},
               provider, revision, source, rec, cls="research")


def map_du_board(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    nodes = list((rec.get("pieces") or {}).keys())
    yield _rec("esperboard", region, nid,
               {"nodes": nodes,
                "esper_ref": _u("board->esper link unverified")},
               provider, revision, source, rec, cls="research")


def map_du_mission(region, nid, rec, prov_args):
    provider, revision, source = prov_args
    f = {"kind": str(rec.get("type") or "mission").lower()}
    if rec.get("world_id") is not None:
        pass  # kept in native_fields; mission has no world_ref field
    yield _rec("mission", region, nid, f, provider, revision, source,
               rec)


DU_MAPPERS = {
    "unit": map_du_unit,
    "ability": map_du_ability,
    "magic": map_du_magic,
    "limits": map_du_limitburst,
    "equip": map_du_equip,
    "item": map_du_item,
    "important": map_du_item,
    "materia": map_du_materia,
    "recipe": map_du_recipe,
    "beasts": map_du_beast,
    "learns": map_du_learns,
    "enhance": map_du_enhance,
    "ai": map_du_ai,
    "monskills": map_du_monskill,
    "colorewards": map_du_reward,
    "boards": map_du_board,
    "missions": map_du_mission,
}


def dispatch(provider, dataset, region, nid, rec, prov_args):
    """Return list of (entity, record, cls); None if dataset unmapped.

    Mappers yield ``_rec`` tuples ``(entity, record, cls)`` where record
    already carries id/native_fields/provenance.
    """
    if provider.startswith("aenigmatic"):
        fn = AE_MAPPERS.get(dataset)
    elif provider == "danugore":
        suffix = dataset.split("_", 1)[1] if "_" in dataset else dataset
        fn = DU_MAPPERS.get(suffix)
    else:
        fn = None
    if fn is None:
        return None
    return [(ent, record, cls) for ent, record, cls in fn(
        region, nid, rec, prov_args)]
