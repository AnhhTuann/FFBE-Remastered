#!/usr/bin/env python3
"""V2.12B-prep — original cinematic asset inventory (read-only sources).

Discovers CRIWARE cinematic content in the local Elvlin rev39 dataset:

- ``*LBMovie*.cpk``      — CG Limit Burst / Super Limit Burst cinematics
- ``*beastMovie*.cpk``   — Esper (beast) summon cinematics
- ``sd/movie/*.cpk``     — story / tutorial / event movies
- ``*movie_sg*.cpk``     — story-group movies
- standalone ``*.usm``   — extracted USM streams outside CPKs
- TOC-level scan of EVERY ``.cpk`` for video members (catches event
  cutscenes hiding in non-obvious containers)

For each cinematic CPK the TOC is decoded with
:mod:`tools.assets.cpk_reader`, video members (``.usm`` etc.) are
extracted to ``--extract-root`` (must stay outside Git) and probed with
``ffprobe`` for codec/resolution/duration/audio. Metadata tables
(``F_LIMITBURST_MST``, ``F_RESOURCE_MST``, ``F_RESOURCE_MAP_MST``,
``F_BEAST_SKILL_MST``, ``F_BEAST_MST``, ``F_OVER_DRIVE_MST``,
``F_UNIT_MST``) are joined by ORIGINAL identifiers only — unit form IDs,
skill IDs and resource IDs — never by filename guessing. Filename-level
matches are reported separately as ``filename_match`` provenance.

Outputs (both outside Git, under ``content-local/reports/``):
  cinematic_inventory.json — machine-readable full inventory
  cinematic_inventory.md   — human-readable summary

Usage:
  python3 -m tools.assets.cinematic_inventory \
      [--root content-local/extracted/elvlin/39] \
      [--extract-root content-local/extracted/ffbe-cinematics] \
      [--report-dir content-local/reports/v2.12b-cinematic] \
      [--skip-extract] [--skip-ffprobe]
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict

from tools.assets.cpk_reader import Cpk, CpkError

VIDEO_EXTS = {".usm", ".mp4", ".webm", ".ogv", ".avi", ".mkv", ".mov"}
AUDIO_EXTS = {".wav", ".acb", ".awb", ".hca", ".adx", ".ogg", ".mp3"}
IMAGE_EXTS = {".tga", ".png", ".jpg", ".jpeg"}

_ID9 = re.compile(r"(\d{9})")


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path, chunk=1 << 20):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for b in iter(lambda: fh.read(chunk), b""):
            h.update(b)
    return h.hexdigest()


def classify_cpk(rel_path):
    """Return cinematic category for a CPK path, or None."""
    base = os.path.basename(rel_path).lower()
    norm = rel_path.replace(os.sep, "/").lower()
    if "lbmovie" in base:
        return "lb_cinematic"
    if "beastmovie" in base:
        return "esper_summon"
    if "/sd/movie/" in norm:
        return "story_movie"
    if "movie_sg" in base:
        return "story_movie"
    return None


def is_cinematic_cpk(rel_path):
    return classify_cpk(rel_path) is not None


def iter_cpk_files(root):
    for dirpath, _dirs, files in os.walk(root):
        for f in files:
            if f.lower().endswith(".cpk"):
                yield os.path.join(dirpath, f)


def iter_usm_files(root):
    for dirpath, _dirs, files in os.walk(root):
        for f in files:
            if f.lower().endswith(".usm"):
                yield os.path.join(dirpath, f)


def ffprobe(path):
    """Return ffprobe JSON for one media file, or {'error': ...}."""
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-print_format", "json",
             "-show_format", "-show_streams", path],
            capture_output=True, text=True, timeout=60)
        if out.returncode != 0:
            return {"error": (out.stderr or "ffprobe failed")[:300]}
        return json.loads(out.stdout)
    except FileNotFoundError:
        return {"error": "ffprobe not installed"}
    except Exception as exc:  # noqa: BLE001
        return {"error": str(exc)[:300]}


def probe_summary(probe):
    """Compact codec/resolution/duration summary from ffprobe JSON."""
    if "error" in probe:
        return {"probe_error": probe["error"]}
    v = next((s for s in probe.get("streams", [])
              if s.get("codec_type") == "video"), None)
    a = next((s for s in probe.get("streams", [])
              if s.get("codec_type") == "audio"), None)
    fmt = probe.get("format", {})
    summ = {
        "format_name": fmt.get("format_name"),
        "duration_s": float(fmt["duration"]) if fmt.get("duration") else None,
        "size_bytes": int(fmt["size"]) if fmt.get("size") else None,
    }
    if v:
        summ["video"] = {
            "codec": v.get("codec_name"),
            "width": v.get("width"),
            "height": v.get("height"),
            "fps": v.get("r_frame_rate"),
            "nb_frames": v.get("nb_frames"),
        }
    if a:
        summ["audio"] = {
            "codec": a.get("codec_name"),
            "sample_rate": a.get("sample_rate"),
            "channels": a.get("channels"),
        }
    others = [s.get("codec_type") for s in probe.get("streams", [])
              if s.get("codec_type") not in ("video", "audio")]
    if others:
        summ["other_streams"] = others
    return summ


def load_ndjson(path):
    rows = []
    if not os.path.exists(path):
        return rows
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                try:
                    rows.append(json.loads(line))
                except json.JSONDecodeError:
                    pass
    return rows


def find_table(root, rel_suffix):
    """Locate a *_decoded ndjson under root by suffix path fragment."""
    hits = []
    for dirpath, _dirs, files in os.walk(root):
        for f in files:
            if f == os.path.basename(rel_suffix) and \
                    rel_suffix.replace("/", os.sep) in \
                    os.path.join(dirpath, f):
                hits.append(os.path.join(dirpath, f))
    # prefer deepest / most specific pack path deterministically
    return sorted(hits)[-1] if hits else None


def pack_path(root, pack, table, kind="mst_decoded"):
    return os.path.join(root, pack, "static", kind, table + ".ndjson")


def norm_cpk_key(filename):
    """Normalize a CPK filename for resource-table matching.

    Strips the ``Ver<N>_`` pack-version prefix and ``_common`` suffix so
    ``Ver3_LBMovie100000225_common.cpk`` matches the resource table's
    ``LBMovie100000225_common.cpk``. Keeps letter revisions (``b``).
    """
    base = os.path.basename(filename).lower()
    base = re.sub(r"^ver\d+_", "", base)
    return base


def cinematic_cpk_key(filename):
    """Category + id key for cinematic CPKs (filename-level provenance)."""
    base = norm_cpk_key(filename)
    if "lbmovie" in base:
        m = re.search(r"(\d{9})([a-z]?)", base)
        if m:
            return "lb:" + m.group(1) + m.group(2)
        return "lb:" + base
    if "beastmovie" in base:
        m = re.search(r"beastmovie(\d+)([a-z]?)", base)
        if m:
            return "beast:" + m.group(1) + m.group(2)
        return "beast:" + base
    if "movie_sg" in base:
        return "moviesg:" + base
    if "movie" in base:
        return "movie:" + base
    return base


def main(argv=None):
    ap = argparse.ArgumentParser(prog="cinematic_inventory")
    ap.add_argument("--root",
                    default="content-local/extracted/elvlin/39")
    ap.add_argument("--extract-root",
                    default="content-local/extracted/ffbe-cinematics")
    ap.add_argument("--report-dir",
                    default="content-local/reports/v2.12b-cinematic")
    ap.add_argument("--skip-extract", action="store_true")
    ap.add_argument("--skip-ffprobe", action="store_true")
    ap.add_argument("--scan-all-cpk", action="store_true",
                    help="TOC-scan every .cpk for video members")
    args = ap.parse_args(argv)

    root = os.path.abspath(args.root)
    extract_root = os.path.abspath(args.extract_root)
    report_dir = os.path.abspath(args.report_dir)
    os.makedirs(report_dir, exist_ok=True)

    # ---------- 1. discover CPKs ----------
    all_cpks = sorted(iter_cpk_files(root))
    cine_cpks = [p for p in all_cpks
                 if is_cinematic_cpk(os.path.relpath(p, root))]
    by_cat = Counter(classify_cpk(os.path.relpath(p, root))
                     for p in cine_cpks)

    # ---------- 2. metadata tables ----------
    packs = {
        "lb": pack_path(root, "quest-raid-event-data-r36",
                        "F_LIMITBURST_MST"),
        "resource": pack_path(root, "trust-reward-ids-r39",
                              "F_RESOURCE_MST"),
        "resource_map": pack_path(root, "quest-raid-event-data-r36",
                                  "F_RESOURCE_MAP_MST"),
        "beast_skill": pack_path(root, "data-001", "F_BEAST_SKILL_MST"),
        "beast": pack_path(root, "data-001", "F_BEAST_MST"),
        "overdrive": pack_path(root, "trust-reward-ids-r39",
                               "F_OVER_DRIVE_MST"),
        "unit": pack_path(root, "content-003", "F_UNIT_MST"),
    }
    tables = {k: load_ndjson(p) for k, p in packs.items()}
    table_paths = {k: p for k, p in packs.items()}

    # unitform id -> {name, base_unit_id}
    units = {}
    for r in tables["unit"]:
        uid = r.get("3HriTp6B")
        if uid:
            units[uid] = {"name_jp": r.get("G4L0YIB2"),
                          "base_unit_id": r.get("woghJa61")}

    def unit_info(uid):
        u = units.get(uid)
        if not u:
            return None
        return {"unitform_id": uid, "name_jp": u["name_jp"],
                "base_unit_id": u["base_unit_id"]}

    # LB rows: unitform id -> [ {lb_name, usm} ]
    lb_by_unit = defaultdict(list)
    lb_by_usm = defaultdict(list)
    for r in tables["lb"]:
        uid = r.get("PR2HIc71")
        usm = (r.get("q4f9IdMs") or "").strip()
        rec = {"unitform_id": uid, "lb_name": r.get("G4L0YIB2"),
               "usm": usm or None}
        if uid:
            lb_by_unit[uid].append(rec)
        if usm:
            lb_by_usm[usm.lower()].append(rec)

    # beast skills: skill id -> {name, usm}
    beast_skills = {}
    beast_skill_by_usm = defaultdict(list)
    for r in tables["beast_skill"]:
        sid = r.get("76LymtEu")
        usm = (r.get("q4f9IdMs") or "").strip()
        rec = {"skill_id": sid, "name": r.get("G4L0YIB2"), "usm": usm}
        if sid:
            beast_skills[sid] = rec
        if usm:
            beast_skill_by_usm[usm.lower()].append(rec)

    beasts = {r.get("Iwfx42Wo"): {"name_jp": r.get("G4L0YIB2"),
                                   "image": r.get("cyzug01G")}
              for r in tables["beast"] if r.get("Iwfx42Wo")}

    # overdrive rows: unitform id -> usm
    od_by_unit = defaultdict(list)
    for r in tables["overdrive"]:
        uid = r.get("woghJa61")
        usm = (r.get("q4f9IdMs") or "")
        if ".usm" in usm.lower():
            od_by_unit[uid].append(usm)

    # resource tables: normalized cpk name -> resource rows
    res_by_name = defaultdict(list)
    for r in tables["resource"]:
        res_by_name[norm_cpk_key(r.get("pJ56sAEo", ""))].append({
            "resource_id": r.get("9ZCEWn0z"),
            "category": r.get("3LHdc6Qa"),
            "sub_category": r.get("drE35YcF"),
            "tag": r.get("81fTkEDP"),
        })
    resmap_by_name = defaultdict(list)
    for r in tables["resource_map"]:
        resmap_by_name[norm_cpk_key(r.get("pJ56sAEo", ""))].append({
            "map_id": r.get("Nnb20keZ"),
            "category": r.get("3LHdc6Qa"),
        })

    # aEnigmatic summons: skill id -> summon key (beast id)
    # root = content-local/extracted/elvlin/39 -> archives at content-local/archives
    summons_path = os.path.normpath(os.path.join(
        root, "..", "..", "..", "archives", "aenigmatic-gl",
        "9572737", "summons.zip"))
    summon_skill_to_beast = {}
    if os.path.exists(summons_path):
        try:
            data = json.load(open(summons_path, encoding="utf-8"))
            for beast_id, info in data.items():
                for sid in (info.get("skill") or {}):
                    summon_skill_to_beast[str(sid)] = str(beast_id)
        except Exception as exc:  # noqa: BLE001
            print(f"warn: summons.zip unreadable: {exc}", file=sys.stderr)

    # ---------- 3. TOC scan of cinematic CPKs (+ optional all) ----------
    scan_targets = cine_cpks
    if args.scan_all_cpk:
        scan_targets = all_cpks

    containers = []
    video_members = []  # flattened member records
    errors = []
    for i, path in enumerate(scan_targets, 1):
        rel = os.path.relpath(path, root)
        cat = classify_cpk(rel)
        if args.scan_all_cpk and cat is None:
            cat = "other_cpk"
        rec = {"file": rel, "category": cat,
               "size": os.path.getsize(path),
               "sha256_cpk": sha256_file(path)}
        m = _ID9.search(os.path.basename(path))
        if m:
            rec["filename_id9"] = m.group(1)
        try:
            with Cpk(path) as cpk:
                rec["members_declared"] = cpk.file_count
                members = []
                for e in cpk.entries:
                    name = cpk.member_path(e)
                    ext = os.path.splitext(name)[1].lower()
                    mrec = {"name": name.lstrip("/"), "size": e["size"],
                            "extract_size": e["extract_size"],
                            "offset": e["offset"], "ext": ext}
                    members.append(mrec)
                    if ext in VIDEO_EXTS:
                        video_members.append({
                            "cpk": rel, "category": cat,
                            "cpk_size": rec["size"],
                            "cpk_sha256": rec["sha256_cpk"],
                            **mrec})
                rec["member_count"] = len(members)
                rec["ext_counts"] = dict(Counter(
                    m2["ext"] or "(none)" for m2 in members))
                rec["video_members"] = [m2["name"] for m2 in members
                                        if m2["ext"] in VIDEO_EXTS]
                rec["audio_members"] = [m2["name"] for m2 in members
                                        if m2["ext"] in AUDIO_EXTS]
                rec["image_members"] = [m2["name"] for m2 in members
                                        if m2["ext"] in IMAGE_EXTS]
                if rec["category"] == "other_cpk" and rec["video_members"]:
                    # non-obvious container hiding cinematic video
                    # (event/story CPKs, shared resource packs)
                    cat = "event_embedded"
                    rec["category"] = cat
                    for m2 in members:
                        if m2["ext"] in VIDEO_EXTS:
                            for vm in video_members:
                                if vm["cpk"] == rel and \
                                        vm["name"] == m2["name"]:
                                    vm["category"] = cat
        except CpkError as exc:
            rec["error"] = str(exc)
            errors.append({"file": rel, "error": str(exc)})
        containers.append(rec)
        if i % 50 == 0 or i == len(scan_targets):
            print(f"scanned {i}/{len(scan_targets)} CPKs", flush=True)

    # ---------- 4. extract + probe video members ----------
    extracted = []
    if not args.skip_extract:
        os.makedirs(extract_root, exist_ok=True)
        for i, vm in enumerate(video_members, 1):
            src = os.path.join(root, vm["cpk"])
            safe_cpk = re.sub(r"[^A-Za-z0-9_.-]+", "_",
                              os.path.splitext(os.path.basename(
                                  vm["cpk"]))[0])
            safe_name = re.sub(r"[^A-Za-z0-9_.-]+", "_",
                               os.path.basename(vm["name"]))
            dst = os.path.join(extract_root, vm["category"] or "other",
                               safe_cpk, safe_name)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            try:
                with Cpk(src) as cpk:
                    entry = next(e for e in cpk.entries
                                 if cpk.member_path(e).lstrip("/") ==
                                 vm["name"])
                    data = cpk.read_member(entry)
                with open(dst, "wb") as fh:
                    fh.write(data)
                vm["extracted_path"] = os.path.relpath(dst, root)
                vm["sha256"] = sha256_bytes(data)
                vm["extracted_size"] = len(data)
            except Exception as exc:  # noqa: BLE001
                vm["extract_error"] = str(exc)[:300]
                errors.append({"file": vm["cpk"], "member": vm["name"],
                               "error": str(exc)[:300]})
            if i % 50 == 0 or i == len(video_members):
                print(f"extracted {i}/{len(video_members)} video members",
                      flush=True)

    if not args.skip_ffprobe:
        for i, vm in enumerate(video_members, 1):
            path = vm.get("extracted_path")
            if not path:
                continue
            probe = ffprobe(os.path.join(root, path))
            vm["probe"] = probe_summary(probe)
            if i % 50 == 0 or i == len(video_members):
                print(f"probed {i}/{len(video_members)}", flush=True)

    # ---------- 5. standalone USM files ----------
    standalone = []
    for path in sorted(iter_usm_files(root)):
        rel = os.path.relpath(path, root)
        rec = {"file": rel, "size": os.path.getsize(path),
               "sha256": sha256_file(path)}
        with open(path, "rb") as fh:
            rec["magic"] = fh.read(4).hex()
        base = os.path.basename(rel).lower()
        rec["joins"] = {}
        if base in lb_by_usm:
            rec["joins"]["limitburst_by_usm"] = [
                {**r, "unit": unit_info(r["unitform_id"])}
                for r in lb_by_usm[base]]
        if base in beast_skill_by_usm:
            rec["joins"]["beast_skill"] = beast_skill_by_usm[base]
        for uid, usms in od_by_unit.items():
            if base in [u.lower() for u in usms]:
                rec["joins"]["overdrive"] = [
                    {"unitform_id": uid, "usm": base,
                     "unit": unit_info(uid)}]
        if not args.skip_ffprobe:
            rec["probe"] = probe_summary(ffprobe(path))
        standalone.append(rec)

    # ---------- 6. metadata joins ----------
    def cat_is_movie(cat):
        return cat in ("story_movie", "event_embedded")

    for vm in video_members:
        name = vm["name"]
        base = os.path.basename(name).lower()
        stem = os.path.splitext(base)[0]
        vm["joins"] = {}
        # LB cinematic: unitform id from CPK filename + usm name match
        uid = vm.get("cpk") and re.search(
            r"LBMovie(\d{9})", os.path.basename(vm["cpk"]), re.I)
        uid = uid.group(1) if uid else None
        if uid:
            lb_rows = [r for r in lb_by_unit.get(uid, [])
                       if (r["usm"] or "").lower() == base]
            if lb_rows:
                vm["joins"]["limitburst"] = [
                    {**r, "unit": unit_info(r["unitform_id"])}
                    for r in lb_rows]
            elif lb_by_unit.get(uid):
                vm["joins"]["limitburst_unit_only"] = [
                    {**r, "unit": unit_info(r["unitform_id"])}
                    for r in lb_by_unit[uid]]
        # usm-name join across ALL LB rows (covers renamed members)
        if base in lb_by_usm and "limitburst" not in vm["joins"]:
            vm["joins"]["limitburst_by_usm"] = [
                {**r, "unit": unit_info(r["unitform_id"])}
                for r in lb_by_usm[base]]
        # beast/esper: usm name -> beast skill
        if base in beast_skill_by_usm:
            skills = beast_skill_by_usm[base]
            for s in skills:
                bid = summon_skill_to_beast.get(str(s["skill_id"]))
                s["beast_id"] = bid
                if bid:
                    s["beast"] = beasts.get(bid)
            vm["joins"]["beast_skill"] = skills
        # overdrive: unitform id + usm
        if uid and base in [u.lower() for u in od_by_unit.get(uid, [])]:
            vm["joins"]["overdrive"] = [
                {"unitform_id": uid, "usm": base,
                 "unit": unit_info(uid)}]
        # resource tables (filename-level provenance)
        cpk_base = norm_cpk_key(os.path.basename(vm["cpk"]))
        if cpk_base in res_by_name:
            vm["joins"]["resource"] = res_by_name[cpk_base]
        if cpk_base in resmap_by_name:
            vm["joins"]["resource_map"] = resmap_by_name[cpk_base]
        # category fallback for movie_sg / sd_movie via resource table
        if not vm["joins"] and cat_is_movie(vm["category"]):
            for rname, rows in res_by_name.items():
                if "movie" in rname and base in rname:
                    vm["joins"]["resource_filename"] = rows
                    break

    # ---------- 7. aggregates ----------
    def agg(key):
        vals = [vm.get("probe", {}).get(key) for vm in video_members]
        return Counter(v for v in vals if v is not None)

    resolutions = Counter()
    durations = []
    codecs = Counter()
    audio_codecs = Counter()
    for vm in video_members:
        p = vm.get("probe", {})
        v = p.get("video", {})
        if v.get("width") and v.get("height"):
            resolutions[f"{v['width']}x{v['height']}"] += 1
        if v.get("codec"):
            codecs[v["codec"]] += 1
        if p.get("duration_s"):
            durations.append(p["duration_s"])
        a = p.get("audio", {})
        if a.get("codec"):
            audio_codecs[a["codec"]] += 1

    mapped = sum(1 for vm in video_members if vm.get("joins"))
    unmapped = [vm for vm in video_members if not vm.get("joins")]

    # referenced-but-missing: resource table cinematic names vs files
    on_disk_names = {norm_cpk_key(os.path.basename(p)) for p in cine_cpks}
    # include event_embedded containers discovered during TOC scan
    for c in containers:
        if c.get("category") == "event_embedded":
            on_disk_names.add(norm_cpk_key(os.path.basename(c["file"])))
    missing_refs = []
    for name, rows in res_by_name.items():
        if not any(k in name for k in ("lbmovie", "beastmovie", "movie")):
            continue
        if name not in on_disk_names:
            missing_refs.append({"resource_name": name, "rows": rows})

    # cinematic video references in game tables with no discovered asset
    member_basenames = {os.path.basename(vm["name"]).lower()
                        for vm in video_members}
    member_basenames |= {os.path.basename(s["file"]).lower()
                         for s in standalone}
    lb_usm_missing = []
    for usm, rows in sorted(lb_by_usm.items()):
        if usm not in member_basenames:
            lb_usm_missing.append({
                "usm": usm,
                "units": sorted({r["unitform_id"] for r in rows}),
                "lb_names": sorted({r["lb_name"] for r in rows
                                    if r.get("lb_name")})[:5]})
    beast_usm_missing = []
    for usm, rows in sorted(beast_skill_by_usm.items()):
        if usm not in member_basenames:
            beast_usm_missing.append({
                "usm": usm,
                "skill_ids": sorted({r["skill_id"] for r in rows})})

    # duplicate USM payloads by sha256 (CPK members + standalone files)
    by_sha = defaultdict(list)
    for vm in video_members:
        if vm.get("sha256"):
            by_sha[vm["sha256"]].append(vm["cpk"] + "!" + vm["name"])
    for s in standalone:
        if s.get("sha256"):
            by_sha[s["sha256"]].append("standalone!" + s["file"])
    duplicates = {s: v for s, v in by_sha.items() if len(v) > 1}

    report = {
        "generated_by": "tools/assets/cinematic_inventory.py",
        "root": os.path.relpath(root, os.getcwd()),
        "tables": table_paths,
        "summary": {
            "cpk_total": len(all_cpks),
            "cinematic_cpks": len(cine_cpks),
            "cpk_by_category": dict(by_cat),
            "video_members": len(video_members),
            "video_members_mapped": mapped,
            "video_members_unmapped": len(unmapped),
            "standalone_usm": len(standalone),
            "video_bytes": sum(vm.get("size", 0) for vm in video_members),
            "unique_video_sha256": len(by_sha),
            "duplicate_groups": len(duplicates),
            "resolutions": dict(resolutions),
            "video_codecs": dict(codecs),
            "audio_codecs": dict(audio_codecs),
            "duration_min_s": min(durations) if durations else None,
            "duration_max_s": max(durations) if durations else None,
            "duration_total_s": sum(durations) if durations else None,
            "extract_errors": len(errors),
        },
        "containers": containers,
        "video_members": video_members,
        "standalone_usm": standalone,
        "unmapped_video_members": unmapped,
        "missing_resource_references": missing_refs,
        "missing_lb_cinematic_refs": lb_usm_missing,
        "missing_beast_cinematic_refs": beast_usm_missing,
        "duplicate_payloads": duplicates,
        "errors": errors,
    }

    out_json = os.path.join(report_dir, "cinematic_inventory.json")
    with open(out_json, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1, ensure_ascii=False)

    # ---------- 8. markdown summary ----------
    cat_counts = Counter(c.get("category") for c in containers
                         if c.get("category") in
                         ("lb_cinematic", "esper_summon", "story_movie",
                          "event_embedded"))
    s = report["summary"]
    s["cpk_by_category"] = dict(cat_counts)
    s["cinematic_cpks"] = sum(cat_counts.values())
    md = []
    md.append("# Cinematic Asset Inventory (V2.12B prep)\n")
    md.append(f"Root: `{report['root']}`\n")
    md.append("## Summary\n")
    md.append(f"- CPK containers total: **{s['cpk_total']}**")
    md.append(f"- Cinematic CPKs: **{s['cinematic_cpks']}** "
              f"({', '.join(f'{k}={v}' for k, v in sorted(s['cpk_by_category'].items()))})")
    md.append(f"- Video members (USM etc.): **{s['video_members']}** "
              f"({s['video_bytes'] / 1e9:.2f} GB)")
    md.append(f"- Unique video payloads (sha256): **{s['unique_video_sha256']}**; "
              f"duplicate groups: {s['duplicate_groups']}")
    md.append(f"- Metadata-mapped video members: **{s['video_members_mapped']}**; "
              f"unmapped: {s['video_members_unmapped']}")
    md.append(f"- Standalone .usm files: **{s['standalone_usm']}**")
    md.append(f"- Resolutions: {s['resolutions']}")
    md.append(f"- Video codecs: {s['video_codecs']}")
    md.append(f"- Audio codecs: {s['audio_codecs']}")
    if s["duration_min_s"] is not None:
        md.append(f"- Duration range: {s['duration_min_s']:.1f}s – "
                  f"{s['duration_max_s']:.1f}s "
                  f"(total {s['duration_total_s'] / 60:.1f} min)")
    md.append(f"- Extract/probe errors: {s['extract_errors']}\n")
    md.append("## Metadata tables used\n")
    for k, p in table_paths.items():
        md.append(f"- `{k}`: `{p}`")
    md.append("\n## Missing resource references\n")
    if missing_refs:
        for mr in missing_refs:
            md.append(f"- `{mr['resource_name']}` "
                      f"(resource_ids: "
                      f"{', '.join(str(r.get('resource_id')) for r in mr['rows'][:4])})")
    else:
        md.append("- none detected")
    md.append("\n## Missing cinematic video references (game tables)\n")
    if lb_usm_missing or beast_usm_missing:
        for m in lb_usm_missing:
            md.append(f"- LB `{m['usm']}` — units "
                      f"{', '.join(m['units'][:6])}"
                      + ("…" if len(m["units"]) > 6 else ""))
        for m in beast_usm_missing:
            md.append(f"- Beast `{m['usm']}` — skills "
                      f"{', '.join(m['skill_ids'])}")
    else:
        md.append("- none detected")
    md.append("\n## Unmapped video members\n")
    if unmapped:
        for vm in unmapped[:200]:
            md.append(f"- `{vm['cpk']}!{vm['name']}`")
        if len(unmapped) > 200:
            md.append(f"- … and {len(unmapped) - 200} more (see JSON)")
    else:
        md.append("- none")
    md.append(f"\nFull data: `{out_json}`\n")

    out_md = os.path.join(report_dir, "cinematic_inventory.md")
    with open(out_md, "w", encoding="utf-8") as fh:
        fh.write("\n".join(md))

    print(f"wrote {out_json}")
    print(f"wrote {out_md}")
    print(json.dumps(s, indent=1, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
