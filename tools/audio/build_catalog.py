#!/usr/bin/env python3
"""Build the canonical FFBE audio catalog (local-only derived data).

Merges:
  - content-local/audio/catalog/acb_streams.jsonl  (vgmstream enumeration)
  - <cache>/audio/audio_files.jsonl               (OGG conversion output)
  - content-local/reports/v2.12b-cinematic/cinematic_inventory.json
  - decoded MST tables (sound/bgm resource refs, effect-group SE names)
  - F_TEXT_BATTLE_SCRIPT battle-script audio commands

Output: <cache>/audio/audio_catalog.json (versioned schema v1).

Mapping confidence classes follow the project convention:
  VERIFIED_SOURCE / VERIFIED_CROSS_SOURCE / PROVISIONAL / UNKNOWN / MISSING
"""

import argparse
import json
import os
import re
import sys
from collections import defaultdict

REPO = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, REPO)
from tools.assets import storage  # noqa: E402

ELVLIN = os.path.join(storage.data_dir(), "extracted", "elvlin", "39")
STREAMS = os.path.join(REPO, "content-local", "audio", "catalog",
                       "acb_streams.jsonl")
CINE_JSON = os.path.join(REPO, "content-local", "reports",
                         "v2.12b-cinematic", "cinematic_inventory.json")
SCHEMA_VERSION = 1


def iter_ndjson(pred=lambda p: p.endswith(".ndjson")):
    for dirpath, _d, files in os.walk(ELVLIN):
        if "mst_decoded" not in dirpath and "text_decoded" not in dirpath:
            continue
        for fn in files:
            if pred(fn):
                yield os.path.join(dirpath, fn)


def acb_stem(name):
    return os.path.splitext(os.path.basename(name))[0]


def category_of(acb_rel, stream_name):
    p = acb_rel.lower().replace(os.sep, "/")
    n = (stream_name or "").lower()
    if "/sound/bgm/" in p or n.startswith("bgm"):
        return "bgm"
    if "/sound/se/" in p or n.startswith(("se_", "se")):
        return "sfx"
    return "unknown"


def bus_of(category):
    return {"bgm": "BGM", "sfx": "SFX", "voice": "Voice",
            "cinematic": "Cinematic", "ambient": "Ambient",
            "ui": "SFX", "system": "SFX"}.get(category, "SFX")


def tags_of(stream_name, category):
    """Best-effort category tags from source naming conventions.

    These are descriptive tags only — they never upgrade a binding's
    confidence class. Order matters: first match wins per group.
    """
    n = (stream_name or "").lower()
    tags = []
    if category == "bgm":
        tags.append("bgm")
        for key, tag in (("movie", "cinematic_music"),
                         ("opening", "cinematic_music"),
                         ("event", "event_music"),
                         ("battle", "battle_music"),
                         ("btl", "battle_music"),
                         ("boss", "boss_music"),
                         ("dungeon", "dungeon_music"),
                         ("town", "town_music"),
                         ("worldmap", "world_map_music"),
                         ("mypage", "ui_music"),
                         ("gacha", "gacha_music"),
                         ("summon", "esper_music"),
                         ("bg_", "ambient")):
            if key in n:
                tags.append(tag)
                break
        else:
            tags.append("story_music")
    elif category == "sfx":
        for key, tag in (
                ("se_system", "system"), ("se_menu", "ui"),
                ("se_battle", "battle"), ("se_limitburst", "limitburst"),
                ("se_superlimitburst", "super_limit_burst"),
                ("se_slb", "super_limit_burst"), ("se_lb", "limitburst"),
                ("se_beast", "esper"), ("se_ev_", "event"),
                ("se_environment", "ambient"), ("se_unit", "unit"),
                ("se_chara", "unit"), ("voice", "voice"),
                ("magic", "magic"), ("atk_", "attack"),
                ("se_attack", "attack"), ("se_damage", "damage"),
                ("se_heal", "heal"), ("se_buff", "buff"),
                ("se_debuff", "debuff"), ("se_status", "status"),
                ("se_gacha", "gacha"), ("se_crystal", "gacha"),
                ("se_reward", "reward"), ("se_quest", "quest"),
                ("se_ui", "ui"), ("se_cursor", "ui"),
                ("se_decide", "ui"), ("se_cancel", "ui")):
            if n.startswith(key) or key in n:
                tags.append(tag)
                break
        else:
            tags.append("sfx")
        if n.startswith(("sd_", "rev_", "mhxr_")):
            tags.append("weapon")
    return tags


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="")
    args = ap.parse_args(argv)

    cache = storage.cache_root(create=True)
    audio_root = os.path.join(cache, "audio")
    out_path = args.out or os.path.join(audio_root, "audio_catalog.json")

    # ---------- streams ----------
    streams = []
    if os.path.exists(STREAMS):
        with open(STREAMS, encoding="utf-8") as fh:
            for line in fh:
                streams.append(json.loads(line))

    # ---------- converted files ----------
    files = {}
    idx = os.path.join(audio_root, "audio_files.jsonl")
    if os.path.exists(idx):
        with open(idx, encoding="utf-8") as fh:
            for line in fh:
                try:
                    r = json.loads(line)
                except json.JSONDecodeError:
                    continue
                key = (r.get("acb"), r.get("subsong"), r.get("part"))
                files[key] = r

    # ---------- assets / cues / banks ----------
    assets = []
    cues = {}
    banks = {}
    stem_to_acbs = defaultdict(set)
    for st in streams:
        stem = acb_stem(st["acb"])
        acb_key = st["acb"].replace(os.sep, "/")
        stem_to_acbs[stem].add(acb_key)
        aid = f"acb:{acb_key}:s{st['subsong']}"
        cat = category_of(st["acb"], st.get("stream_name"))
        banks.setdefault(acb_key, {
            "bank_id": f"bank:{acb_key}",
            "acb": st["acb"],
            "acb_sha256": st.get("acb_sha256"),
            "category": cat,
            "region": "common_lang",
            "provider": "elvlin",
            "source_revision": "39",
        })
        cname = st.get("stream_name") or ""
        cue_id = f"cue:{cname}" if cname else f"cue:{aid}"
        cues.setdefault(cue_id, {
            "cue_id": cue_id, "name": cname, "category": cat,
            "asset_ids": [], "bus": bus_of(cat),
        })
        # per-part playback files for this stream
        part_files = {}
        part_status = set()
        for (a_acb, a_sub, a_part), fr in files.items():
            if a_acb == st["acb"] and a_sub == st["subsong"]:
                part_files[a_part] = fr.get("file")
                part_status.add(
                    "decoded" if str(fr.get("file", "")).startswith(
                        "ogg/") and not fr.get("dedup_of")
                    else ("decoded_dedup" if fr.get("dedup_of")
                          else "pending"))
        decoded = [p for p in part_status if p.startswith("decoded")]
        status = "decoded" if "decoded" in part_status else \
            ("decoded_dedup" if "decoded_dedup" in part_status
             else "pending")
        cues[cue_id]["asset_ids"].append(aid)
        assets.append({
            "asset_id": aid,
            "kind": "audio_stream",
            "cue_id": cue_id,
            "cue_name": cname,
            "bank_id": f"bank:{acb_key}",
            "acb": st["acb"],
            "subsong": st["subsong"],
            "stream_index": st.get("stream_index"),
            "codec": st.get("codec"),
            "sample_rate": st.get("sample_rate"),
            "channels": st.get("channels"),
            "bitrate": st.get("bitrate"),
            "duration_s": st.get("duration_s"),
            "num_samples": st.get("num_samples"),
            "loop_start_sample": st.get("loop_start_sample"),
            "loop_end_sample": st.get("loop_end_sample"),
            "category": cat,
            "tags": tags_of(st.get("stream_name"), cat),
            "bus": bus_of(cat),
            "region": "common_lang",
            "language": "",
            "provider": "elvlin",
            "source_revision": "39",
            "provenance": {
                "source_file": st["acb"],
                "source_sha256": st.get("acb_sha256"),
                "tool": "vgmstream-cli",
                "extracted_by": "tools/audio/acb_inventory.py",
            },
            "playback": {
                "status": status,
                "files": part_files,
                "parts": sorted(part_files.keys()),
            },
        })

    # ---------- bindings: resource tables -> .acb ----------
    bindings = []
    seen_bind = set()

    def add_bind(kind, ref_table, ref_id, ref_name, target, cls,
                 timing="n/a", extra=None):
        key = (kind, ref_table, ref_id, target)
        if key in seen_bind:
            return
        seen_bind.add(key)
        b = {"kind": kind, "ref_table": ref_table, "ref_id": ref_id,
             "ref_name": ref_name, "target": target,
             "confidence": cls, "timing": timing}
        if extra:
            b.update(extra)
        bindings.append(b)

    acb_names = {acb_stem(s["acb"]) for s in streams}
    # Shipped ACB files carry a pack-version prefix (Ver<N>_); the
    # resource tables reference the logical unversioned name. The
    # mapping is deterministic: every unversioned stem resolves to
    # exactly one shipped stem (verified 735/735, zero ambiguous).
    _ver_pref = re.compile(r"^Ver\d+_(.+)$")
    logical_to_shipped = {}
    for s in acb_names:
        m = _ver_pref.match(s)
        if m:
            logical = m.group(1)
            if logical in logical_to_shipped and \
                    logical_to_shipped[logical] != s:
                logical_to_shipped[logical] = None  # ambiguous
            else:
                logical_to_shipped[logical] = s
    for path in iter_ndjson(lambda fn: fn in (
            "F_RESOURCE_MST.ndjson", "F_RESOURCE_MAP_MST.ndjson")):
        tbl = os.path.basename(path)
        for line in open(path, encoding="utf-8"):
            r = json.loads(line)
            name = r.get("pJ56sAEo") or ""
            if not name.lower().endswith(".acb"):
                continue
            stem = acb_stem(name)
            if "/sound/bgm" not in (r.get("81fTkEDP") or
                                    r.get("3LHdc6Qa") or ""):
                cat = r.get("3LHdc6Qa") or ""
                if "sound" not in cat:
                    continue
            rid = r.get("9ZCEWn0z") or r.get("Nnb20keZ")
            mid = r.get("Nnb20keZ")
            extra = {"map_id": mid, "resource_id": rid,
                     "category_field": r.get("3LHdc6Qa"),
                     "tag": r.get("81fTkEDP")}
            if stem in acb_names:
                cls, tgt = "VERIFIED_SOURCE", f"acb_name:{stem}"
            else:
                shipped = logical_to_shipped.get(stem)
                if shipped:
                    cls = "VERIFIED_CROSS_SOURCE"
                    tgt = f"acb_name:{shipped}"
                    extra["logical_acb_name"] = name
                    extra["resolved_bank"] = shipped
                else:
                    cls, tgt = "MISSING", f"acb_name:{stem}"
            add_bind(
                "resource_bgm", tbl, str(rid or mid or ""),
                name, tgt, cls, extra=extra)

    # ---------- bindings: effect groups -> SE cue names ----------
    # MST tables store SE names in UPPERCASE (SE_FOO_1) while ACB
    # stream names are lowercase (se_foo_1) — match case-insensitively.
    stream_lower = {}
    for s in streams:
        sn = s.get("stream_name") or ""
        if sn:
            stream_lower.setdefault(sn.lower(), sn)
            # Some ACB cues carry multiple logical SE names joined by
            # ";" (e.g. "se_magic_death_1; se_magic_death_hit") — every
            # alias resolves to the same stream.
            for alias in sn.split(";"):
                alias = alias.strip()
                if alias:
                    stream_lower.setdefault(alias.lower(), sn)
    eg_seen = set()
    eg_sounds = {}   # effect-group id -> {"se": name, "known": bool}
    for path in iter_ndjson(lambda fn: fn == "F_EFFECT_GROUP_MST.ndjson"):
        for line in open(path, encoding="utf-8"):
            r = json.loads(line)
            gid = r.get("qIy86WvJ")
            se = r.get("h9UFW3qt") or ""
            if not gid or gid in eg_seen or not se:
                continue
            eg_seen.add(gid)
            canon = stream_lower.get(se.lower())
            if se.lower().endswith(".acb"):
                tgt = f"acb_name:{acb_stem(se)}"
            elif canon:
                tgt = f"cue:{canon}"
            else:
                tgt = f"cue:{se}"
            known = (acb_stem(se) in acb_names) if se.lower().endswith(
                ".acb") else canon is not None
            # h9UFW3qt mixes effect names and sound names; only keep
            # entries that resolve to a real stream or carry an
            # explicit se_* sound naming convention.
            if not known and not se.lower().startswith("se_"):
                continue
            eg_sounds[gid] = {"se": se, "known": known, "tgt": tgt}
            add_bind("effect_group_sound", "F_EFFECT_GROUP_MST", gid,
                     se, tgt,
                     "VERIFIED_SOURCE" if known else "PROVISIONAL",
                     timing="unverified",
                     extra={"effect_ref": r.get("1fVZ3rKd")})

    # ---------- bindings: limit bursts -> effect-group SE ----------
    # F_LIMITBURST_MST field 5A8SmwyC lists "a:groupId:b:c:d&e:..."
    # effect references; group ids resolve through F_EFFECT_GROUP_MST
    # (verified above). LB id == unitform id (verified: all 112 units
    # with CG cinematics share the id space). Timing stays
    # action-level/unverified — no frame data exists in MST tables.
    lb_sound_count = 0
    for path in iter_ndjson(lambda fn: fn == "F_LIMITBURST_MST.ndjson"):
        for line in open(path, encoding="utf-8"):
            try:
                r = json.loads(line)
            except json.JSONDecodeError:
                continue
            lb_id = r.get("PR2HIc71") or ""
            lb_name = r.get("G4L0YIB2") or ""
            refs = r.get("5A8SmwyC") or ""
            if not lb_id or not refs:
                continue
            for tok in re.split(r"[&;,]", refs):
                for num in re.findall(r"\d{7,}", tok):
                    eg = eg_sounds.get(num)
                    if not eg:
                        continue
                    se = eg["se"]
                    # only sound-looking group names (se_* convention
                    # or a verified stream match) — effect names like
                    # "stab1(white)" are not audio references
                    if not eg["known"] and \
                            not se.lower().startswith("se_"):
                        continue
                    tgt = eg["tgt"]
                    add_bind("limitburst_sound", "F_LIMITBURST_MST",
                             lb_id, lb_name, tgt,
                             "VERIFIED_SOURCE" if eg["known"]
                             else "PROVISIONAL",
                             timing="action_level_unverified",
                             extra={"effect_group": num,
                                    "se_name": se})
                    lb_sound_count += 1

    # ---------- bindings: battle scripts -> .acb ----------
    # NOTE: many ndjson rows have truncated/malformed `key` payloads
    # (long VN params cut mid-string), so fields are extracted with
    # regexes directly — full JSON parse is not reliable here.
    acb_in_text = re.compile(r"[A-Za-z0-9_\-]+\.acb")
    acb_param_re = re.compile(r"([A-Za-z0-9_\-]+\.acb),(\d+)")
    sid_re = re.compile(r'"P_BATTLE_SCRIPT_INFO"\s*:\s*"(\d+)"')
    for path in iter_ndjson(lambda fn: fn == "F_TEXT_BATTLE_SCRIPT.ndjson"):
        for line in open(path, encoding="utf-8"):
            if ".acb" not in line:
                continue
            try:
                r = json.loads(line)
            except json.JSONDecodeError:
                continue
            key = r.get("key") or ""
            sm = sid_re.search(key)
            sid = sm.group(1) if sm else ""
            params = {m.group(1): int(m.group(2))
                      for m in acb_param_re.finditer(key)}
            for m in acb_in_text.finditer(key):
                name = m.group(0)
                stem = acb_stem(name)
                shipped = logical_to_shipped.get(stem)
                if stem in acb_names:
                    cls, tgt = "VERIFIED_SOURCE", f"acb_name:{stem}"
                elif shipped:
                    cls = "VERIFIED_CROSS_SOURCE"
                    tgt = f"acb_name:{shipped}"
                else:
                    cls, tgt = "MISSING", f"acb_name:{stem}"
                extra = {}
                if name in params:
                    # script carries a numeric param after the .acb
                    # (observed values 0/30/60/240 — units unverified,
                    # likely fade or delay ticks). Preserved raw.
                    extra["script_param"] = params[name]
                add_bind("battle_script_bgm", "F_TEXT_BATTLE_SCRIPT",
                         sid, name, tgt, cls,
                         timing="script_sequence",
                         extra=extra or None)

    # ---------- cinematic assets + bindings ----------
    cine_assets = []
    if os.path.exists(CINE_JSON):
        cine = json.load(open(CINE_JSON))
        ogv_root = os.path.join(cache, "cinematics", "ogv")
        for vm in cine.get("video_members", []):
            sha = vm.get("sha256")
            ogv = None
            if sha:
                cand = os.path.join(ogv_root, sha[:16] + ".ogv")
                if os.path.exists(cand):
                    ogv = os.path.relpath(cand, cache)
            j = vm.get("joins") or {}
            lb = (j.get("limitburst") or j.get("limitburst_by_usm")
                  or [{}])[0]
            beast = (j.get("beast_skill") or [{}])[0]
            res = (j.get("resource") or j.get("resource_map")
                   or j.get("resource_filename") or [{}])[0]
            unit = lb.get("unit") or {}
            cine_assets.append({
                "asset_id": f"usm:{sha[:16] if sha else vm['name']}",
                "kind": "cinematic_video",
                "category": "cinematic",
                "sub_category": vm.get("category"),
                "name": os.path.basename(vm["name"]),
                "cpk": vm.get("cpk"),
                "source_sha256": sha,
                "duration_s": (vm.get("probe") or {}).get("duration_s"),
                "width": ((vm.get("probe") or {}).get("video") or {})
                .get("width"),
                "height": ((vm.get("probe") or {}).get("video") or {})
                .get("height"),
                "audio_codec": ((vm.get("probe") or {}).get("audio") or {})
                .get("codec"),
                "embedded_audio": True,
                "unitform_id": unit.get("unitform_id") or
                (re.search(r"LBMovie(\d{9})", vm.get("cpk", ""))
                 .group(1) if re.search(r"LBMovie(\d{9})",
                                        vm.get("cpk", "")) else None),
                "unit_name_jp": unit.get("name_jp"),
                "beast_id": beast.get("beast_id"),
                "beast_name": (beast.get("beast") or {}).get("name_jp"),
                "resource_id": res.get("resource_id"),
                "map_id": res.get("map_id"),
                "region": "common_lang",
                "provider": "elvlin",
                "status": "decoded" if ogv else "pending_conversion",
                "file": ogv,
                "missing": False,
            })
            tgt = f"usm:{sha[:16]}" if sha else vm["name"]
            if unit.get("unitform_id"):
                add_bind("cinematic_limitburst", "F_LIMITBURST_MST",
                         unit["unitform_id"], unit.get("name_jp") or "",
                         tgt, "VERIFIED_SOURCE",
                         extra={"lb_usm": vm["name"]})
            if beast.get("beast_id"):
                add_bind("cinematic_esper", "F_BEAST_SKILL_MST",
                         str(beast.get("skill_id")), beast.get("name") or "",
                         tgt, "VERIFIED_SOURCE",
                         extra={"beast_id": beast.get("beast_id")})
            if res.get("resource_id") or res.get("map_id"):
                add_bind("cinematic_story", "F_RESOURCE_MST",
                         str(res.get("resource_id") or res.get("map_id")),
                         "", tgt, "VERIFIED_SOURCE")
        # referenced-but-missing LB videos
        for m in cine.get("missing_lb_cinematic_refs", []):
            for uid in m.get("units", []):
                add_bind("cinematic_limitburst", "F_LIMITBURST_MST", uid,
                         (m.get("lb_names") or [""])[0],
                         f"missing:{m['usm']}", "MISSING")

    # ---------- animation audio bindings (honest coverage) ----------
    # Sprite animation metadata carries no per-frame sound refs; battle
    # SE are driven by skill/effect tables at action level. Expose the
    # verified effect-group SE set as ability-adjacent bindings with
    # UNVERIFIED timing rather than inventing sync points.
    anim_bindings = []
    eg_count = sum(1 for b in bindings
                   if b["kind"] == "effect_group_sound"
                   and b["confidence"] == "VERIFIED_SOURCE")

    catalog = {
        "schema_version": SCHEMA_VERSION,
        "generated_by": "tools/audio/build_catalog.py",
        "summary": {
            "acb_files": len(banks),
            "audio_streams": len(assets),
            "cues": len(cues),
            "converted_files": sum(
                1 for a in assets if a["playback"]["status"].startswith(
                    "decoded")),
            "bindings": len(bindings),
            "cinematic_assets": len(cine_assets),
            "verified_effect_group_sounds": eg_count,
            "limitburst_sound_bindings": lb_sound_count,
        },
        "buses": ["Master", "BGM", "SFX", "Voice", "Cinematic", "Ambient"],
        "categories": sorted({a["category"] for a in assets}
                             | {"cinematic"}),
        "banks": sorted(banks.values(), key=lambda b: b["bank_id"]),
        "acb_names": {k: sorted(v) for k, v in stem_to_acbs.items()},
        "cues": sorted(cues.values(), key=lambda c: c["cue_id"]),
        "assets": assets,
        "cinematic_assets": cine_assets,
        "bindings": bindings,
        "animation_audio": {
            "policy": "battle SE are bound at skill/effect level, not per "
                      "sprite-animation frame; per-animation timing is "
                      "UNVERIFIED until battle-engine integration",
            "verified_effect_group_sound_bindings": eg_count,
            "limitburst_sound_bindings": lb_sound_count,
            "note": "limitburst_sound bindings are action-level "
                    "(VERIFIED_SOURCE name chain LB->effect group->SE); "
                    "per-frame animation timing remains UNVERIFIED",
        },
    }

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    tmp = out_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(catalog, fh, ensure_ascii=False)
    os.replace(tmp, out_path)
    print(json.dumps(catalog["summary"], indent=1))
    print("wrote", out_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
