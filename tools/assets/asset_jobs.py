#!/usr/bin/env python3
"""Persistent asset job manager + catalog scanner (V2.11.1a).

Invoked through tools/assets/bake_worker.py as:
    python3 bake_worker.py <repo> jobs <command> [args]

Commands:
    scan      --report PATH [--catalog C]     read-only catalog scan
    enqueue   --scope SCOPE [filters]         queue eligible jobs
    run       [--workers N] [--limit N]       execute pending jobs
    status    [--json]                        queue/state summary
    pause | resume | cancel                   control flags
    report    --out PATH                      export diagnostics

Jobs live in <viewer_dir>/jobs.db (SQLite, WAL). A single `run` process
uses a bounded thread pool — never one OS process per animation.
Interrupted 'running' jobs are reset to 'pending' on the next run.
"""
import json
import os
import sqlite3
import sys
import threading
import time

from tools.assets import build_viewer as bv
from tools.assets import storage as _storage

DB_NAME = "jobs.db"
STATUS_JSON = "job_status.json"
SCAN_JSON = "scan_report.json"

PERMANENT_ERRORS = {"unsupported", "rights_blocked", "subject_not_found",
                    "invalid_input", "precondition"}
MAX_ATTEMPTS = 3


def _viewer_dir():
    return _storage.viewer_dir()


def _db_path():
    return os.path.join(_viewer_dir(), DB_NAME)


def _connect():
    os.makedirs(_viewer_dir(), exist_ok=True)
    # shared across worker threads; ALL access is serialized by callers
    con = sqlite3.connect(_db_path(), timeout=30,
                          check_same_thread=False)
    con.execute("PRAGMA journal_mode=WAL")
    con.execute("""CREATE TABLE IF NOT EXISTS jobs(
        id INTEGER PRIMARY KEY,
        dedupe_key TEXT UNIQUE,
        subject_key TEXT, kind TEXT, region TEXT,
        variant TEXT, anim TEXT,
        src_cgg_sha TEXT, src_cgs_sha TEXT, algo_version INTEGER,
        status TEXT DEFAULT 'pending',
        progress INTEGER DEFAULT 0,
        attempts INTEGER DEFAULT 0,
        error_code TEXT, error_message TEXT,
        scope TEXT, priority INTEGER DEFAULT 100,
        created_at REAL, started_at REAL, finished_at REAL,
        output_png TEXT, output_json TEXT,
        last_reason TEXT)""")
    con.execute("""CREATE TABLE IF NOT EXISTS meta(
        k TEXT PRIMARY KEY, v TEXT)""")
    return con


def _meta(con, k, default=None):
    row = con.execute("SELECT v FROM meta WHERE k=?", (k,)).fetchone()
    return row[0] if row else default


def _set_meta(con, k, v):
    con.execute("INSERT OR REPLACE INTO meta(k,v) VALUES(?,?)",
                (k, str(v)))
    con.commit()


def _baked_dir(subject_key, variant, viewer_dir=None):
    vd = viewer_dir or _viewer_dir()
    return os.path.join(vd, "baked", bv._safe_key(subject_key),
                        variant or "main")



_PNG_SIZE_CACHE = {}


def _png_size(path):
    """Read PNG IHDR dimensions without decoding pixels."""
    if path in _PNG_SIZE_CACHE:
        return _PNG_SIZE_CACHE[path]
    size = None
    try:
        with open(path, "rb") as fh:
            head = fh.read(24)
        if head[:8] == b"\x89PNG\r\n\x1a\n" and                 head[12:16] == b"IHDR":
            import struct
            w, h = struct.unpack(">II", head[16:24])
            size = (w, h)
    except OSError:
        pass
    _PNG_SIZE_CACHE[path] = size
    return size


def _sheet_sizes(subject, variant):
    out = {}
    for pid, p in bv.subjmod.sheet_paths(subject, variant).items():
        sz = _png_size(p)
        if sz:
            out[pid] = sz
    return out


def _anim_bounds_ok(subject, variant, anim, info, cgg_cache,
                    sheet_cache):
    """True when every CGG part referenced by this animation's CGS
    timing rows lies inside its sheet. Parsed once per variant."""
    vkey = (subject["key"], variant or "main")
    if vkey not in cgg_cache:
        try:
            cgg_cache[vkey] = bv.cggmod.parse_cgg(info["cgg"])                 if info.get("cgg") else None
        except Exception:
            cgg_cache[vkey] = None
    cgg_frames = cgg_cache[vkey]
    if not cgg_frames:
        return True  # nothing to validate; other statuses apply
    if vkey not in sheet_cache:
        sheet_cache[vkey] = _sheet_sizes(subject,
                                        None if variant == "main"
                                        else variant)
    sizes = sheet_cache[vkey]
    if not sizes:
        return True
    try:
        cgs_frames = bv.cggmod.parse_cgs(info.get("cgs"),
                                         len(cgg_frames))
    except Exception:
        return True  # timing problems are reported elsewhere
    used = sorted({f["cgg_frame"] for f in cgs_frames})
    sub = [cgg_frames[i] for i in used]
    # validate_frame_bounds indexes parts by frame order — build a
    # lightweight frame list preserving original indices
    violations = []
    for fi, frame in enumerate(cgg_frames):
        if fi not in used:
            continue
        for pi, part in enumerate(frame["parts"]):
            size = sizes.get(part["page"])
            if size is None:
                violations.append("unknown page")
                continue
            w, h = size
            if part["img_x"] < 0 or part["img_y"] < 0 or \
                    part["img_x"] + part["img_w"] > w or \
                    part["img_y"] + part["img_h"] > h:
                violations.append("oob")
                break
        if violations:
            break
    return not violations

# ---------------------------------------------------------------- scan

def _classify(subject, variant, anim, info, frag, identity_status):
    """Map discover+cache state to an explicit scan category."""
    kind = subject.get("kind", "")
    if kind == "battlebg":
        return "static_only"
    st = info.get("status")
    if st == "missing_sheet":
        return "missing_sprite_sheet"
    if st == "missing_cgg":
        return "missing_cgg"
    if st == "no_timing_data":
        return "missing_cgs"
    if st == "unsupported_variant":
        return "unsupported_format"
    if st == "scan_error":
        return "error"
    if st != "ready":
        return "not_applicable"
    fs = (frag or {}).get("status")
    if fs == "baked":
        return "valid_cache"
    if fs == "stale_cache":
        return "stale_cache"
    if fs == "corrupt_cache":
        return "corrupt_cache"
    return "ready_but_not_reconstructed"


def scan_catalog(catalog=None, progress_cb=None):
    """Read-only scan of the full catalog. Returns report dict."""
    if catalog:
        subjects = bv._load_catalog(catalog)
    else:
        subjects = bv.subjmod.load_subjects()
        subjects = list(subjects) + list(bv._bg_subjects())
    vd = _viewer_dir()
    items = []
    counts = {}
    t0 = time.time()
    n = len(subjects)
    cgg_cache = {}
    sheet_cache = {}
    for idx, s in enumerate(subjects):
        variants = ([vs.get("variant") or "main"
                     for vs in s.get("animation_sets") or []]
                    or ["main"])
        if s.get("kind") == "battlebg":
            variants = []
        ident = str(s.get("identity_status", ""))
        for v in variants:
            varg = None if v == "main" else v
            try:
                discovered = bv.discover_anims(s, varg)
            except Exception as exc:
                discovered = {"__scan_error__": {
                    "cgg": None, "cgs": None, "status": "scan_error",
                    "error": str(exc)[:200]}}
            baked_dir = _baked_dir(s["key"], v, vd)
            for name, info in discovered.items():
                frag = bv._cache_fragment(baked_dir, name, info)
                cat = _classify(s, v, name, info, frag, ident)
                # invalid source bounds are a source defect — report
                # them even when a stale/corrupt cache exists, but a
                # valid baked cache still plays and stays valid_cache
                if cat != "valid_cache" and info.get("status") == "ready" \
                        and not _anim_bounds_ok(
                            s, varg, name, info, cgg_cache,
                            sheet_cache):
                    cat = "invalid_frame_bounds"
                counts[cat] = counts.get(cat, 0) + 1
                regions = s.get("regions") or []
                items.append({
                    "key": s["key"], "kind": s.get("kind"),
                    "master_id": s.get("master_id"),
                    "name": s.get("name"),
                    "identity_status": ident,
                    "group_id": s.get("group_id"),
                    "rarity": s.get("rarity"),
                    "regions": regions,
                    "variant": v, "anim": name,
                    "discover_status": info.get("status"),
                    "cache_status": frag.get("status"),
                    "category": cat,
                    "eligible": cat in ("ready_but_not_reconstructed",
                                        "stale_cache", "corrupt_cache"),
                })
        if progress_cb and idx % 200 == 0:
            progress_cb(idx, n)
    report = {
        "catalog": catalog or "",
        "generated_at": time.time(),
        "elapsed": round(time.time() - t0, 2),
        "catalog_subjects": len(subjects),
        "total_animations": len(items),
        "counts": counts,
        "unresolved_identities": sum(
            1 for s in subjects
            if str(s.get("identity_status", ""))
            in ("unresolved", "unresolved_asset_only")),
        "items": items,
    }
    return report


def cmd_scan(args):
    rep = scan_catalog(getattr(args, "catalog", "") or None)
    out = getattr(args, "report", "") or \
        os.path.join(_viewer_dir(), SCAN_JSON)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    tmp = out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(rep, fh)
    os.replace(tmp, out)
    # lightweight summary for the viewer — the full item list is large
    summ = {"generated_at": rep["generated_at"],
            "catalog": rep.get("catalog", ""),
            "catalog_subjects": rep["catalog_subjects"],
            "total_animations": rep["total_animations"],
            "counts": rep["counts"],
            "unresolved_identities": rep["unresolved_identities"],
            "report": out}
    sp = os.path.join(_viewer_dir(), "scan_summary.json")
    tmp2 = sp + ".tmp"
    with open(tmp2, "w", encoding="utf-8") as fh:
        json.dump(summ, fh)
    os.replace(tmp2, sp)
    print(json.dumps({"scan": {"subjects": rep["catalog_subjects"],
                               "animations": rep["total_animations"],
                               "counts": rep["counts"],
                               "elapsed": rep["elapsed"],
                               "report": out}}, indent=1))
    return 0


# ---------------------------------------------------------------- enqueue

def _iter_eligible(con, scope_args):
    """Yield scan items matching the requested scope."""
    scan_path = os.path.join(_viewer_dir(), SCAN_JSON)
    if not os.path.isfile(scan_path):
        return
    rep = json.load(open(scan_path))
    for it in rep.get("items", []):
        if scope_args.get("repair"):
            if it["category"] not in ("stale_cache", "corrupt_cache"):
                continue
        elif scope_args.get("retry"):
            continue  # handled via jobs table
        else:
            if not it.get("eligible"):
                continue
        if scope_args.get("key") and it["key"] != scope_args["key"]:
            continue
        if scope_args.get("kind") and it["kind"] != scope_args["kind"]:
            continue
        if scope_args.get("region") and \
                scope_args["region"] not in (it.get("regions") or []):
            continue
        if scope_args.get("anim") and it["anim"] != scope_args["anim"]:
            continue
        yield it


def cmd_enqueue(args):
    con = _connect()
    # remember which catalog produced the scan so `run` resolves the
    # same subjects (fixture mode stays isolated from real data)
    scan_path = os.path.join(_viewer_dir(), SCAN_JSON)
    if os.path.isfile(scan_path):
        try:
            cat = json.load(open(scan_path)).get("catalog", "")
            if cat:
                _set_meta(con, "catalog", cat)
        except Exception:
            pass
    scope = args.scope
    n_new = n_dup = 0
    now = time.time()
    if scope == "retry":
        # reset failed recoverable jobs
        rows = con.execute(
            "SELECT id, attempts, error_code FROM jobs "
            "WHERE status='failed'").fetchall()
        for jid, att, code in rows:
            if att >= MAX_ATTEMPTS or (code in PERMANENT_ERRORS):
                continue
            con.execute(
                "UPDATE jobs SET status='pending', error_code=NULL,"
                " error_message=NULL WHERE id=?", (jid,))
            n_new += 1
        con.commit()
        print(json.dumps({"enqueued": n_new, "duplicates": 0}))
        return 0
    sargs = {"repair": scope == "repair", "retry": False,
             "key": getattr(args, "key", "") or "",
             "kind": getattr(args, "kind", "") or "",
             "region": getattr(args, "region", "") or "",
             "anim": getattr(args, "anim", "") or ""}
    for it in _iter_eligible(con, sargs) or []:
        dk = "%s|%s|%s" % (it["key"], it["variant"], it["anim"])
        # dedupe: never create a second job for the same work item;
        # resurrect cancelled/failed rows so re-enqueue can resume them
        row = con.execute(
            "SELECT id,status,attempts FROM jobs WHERE dedupe_key=?",
            (dk,)).fetchone()
        if row is None:
            con.execute(
                "INSERT INTO jobs(dedupe_key,subject_key,kind,region,"
                "variant,anim,status,scope,created_at) "
                "VALUES(?,?,?,?,?,?,'pending',?,?)",
                (dk, it["key"], it["kind"],
                 ",".join(it.get("regions") or []),
                 it["variant"], it["anim"], scope, now))
            n_new += 1
        elif row[1] in ("cancelled", "failed") and                 (row[2] or 0) < MAX_ATTEMPTS:
            con.execute(
                "UPDATE jobs SET status='pending',error_code=NULL,"
                "error_message=NULL,finished_at=NULL WHERE id=?",
                (row[0],))
            n_new += 1
        else:
            n_dup += 1
    con.commit()
    print(json.dumps({"enqueued": n_new, "duplicates": n_dup}))
    return 0


# ---------------------------------------------------------------- run

def _validate_baked(vd, subject_key, variant, anim):
    """Verify a baked clip is structurally valid before marking done."""
    bdir = _baked_dir(subject_key, variant, vd)
    jp = os.path.join(bdir, anim + ".json")
    pp = os.path.join(bdir, anim + ".png")
    if not os.path.isfile(jp):
        # multi-page first page may be named <anim>_p0.png
        cand = os.path.join(bdir, anim + "_p0.png")
        if os.path.isfile(cand):
            pp = cand
        else:
            return False, "missing json/png"
    try:
        meta = json.load(open(jp))
    except Exception as exc:
        return False, "json parse: %s" % exc
    frames = meta.get("frames") or []
    if not frames:
        return False, "empty frames"
    pfiles = meta.get("page_files") or [os.path.basename(pp)]
    for pf in pfiles:
        if not os.path.isfile(os.path.join(bdir, str(pf))):
            return False, "missing page %s" % pf
    expect = str(meta.get("strip_sha256", ""))
    if expect:
        import hashlib
        h = hashlib.sha256()
        for pf in pfiles:
            h.update(bv.cggmod.sha256_file(
                os.path.join(bdir, str(pf))).encode())
        if h.hexdigest() != expect:
            return False, "strip_sha256 mismatch"
    return True, ""


def _subject_map(con=None):
    cat = _meta(con, "catalog") if con is not None else ""
    if cat:
        subs = bv._load_catalog(cat)
        out = {s2["key"]: s2 for s2 in subs}
        return out
    subs = bv.subjmod.load_subjects()
    out = {}
    for s in subs:
        out[s["key"]] = s
    for s in bv._bg_subjects():
        out[s["key"]] = s
    return out


def _write_status(con, state, current="", rate=0.0):
    vd = _viewer_dir()
    row = con.execute(
        "SELECT status, COUNT(*) FROM jobs GROUP BY status").fetchall()
    counts = {r[0]: r[1] for r in row}
    total = sum(counts.values())
    done = counts.get("done", 0)
    st = {"state": state, "total": total, "done": done,
          "failed": counts.get("failed", 0),
          "pending": counts.get("pending", 0),
          "running": counts.get("running", 0),
          "cancelled": counts.get("cancelled", 0),
          "current": current, "rate_per_s": round(rate, 3),
          "updated_at": time.time()}
    out = os.path.join(vd, STATUS_JSON)
    tmp = out + ".tmp"
    with open(tmp, "w") as fh:
        json.dump(st, fh)
    os.replace(tmp, out)
    return st


def cmd_run(args):
    con = _connect()
    vd = _viewer_dir()
    # interrupted-run recovery: running -> pending
    con.execute("UPDATE jobs SET status='pending', progress=0 "
                "WHERE status='running'")
    con.commit()
    if _meta(con, "paused") == "1" or _meta(con, "cancelled") == "1":
        print(json.dumps({"run": "not started — control flag set"}))
        return 0
    subjects = _subject_map(con)
    workers = max(1, int(getattr(args, "workers", 2) or 2))
    limit = int(getattr(args, "limit", 0) or 0)
    _set_meta(con, "run_state", "running")
    lock = threading.Lock()
    stats = {"done": 0, "failed": 0, "t0": time.time(), "last": time.time(),
             "last_done": 0}
    stop_flag = threading.Event()

    def paused_or_cancelled():
        with lock:
            return _meta(con, "paused") == "1" or \
                _meta(con, "cancelled") == "1"

    def worker():
        while not stop_flag.is_set():
            if paused_or_cancelled():
                return
            with lock:
                row = con.execute(
                    "SELECT id,dedupe_key,subject_key,variant,anim "
                    "FROM jobs WHERE status='pending' "
                    "ORDER BY priority,id LIMIT 1").fetchone()
                if row is None:
                    return
                jid = row[0]
                con.execute(
                    "UPDATE jobs SET status='running',progress=10,"
                    "started_at=?,attempts=attempts+1 WHERE id=?",
                    (time.time(), jid))
                con.commit()
            _, dk, skey, variant, anim = row
            subj = subjects.get(skey)
            varg = None if variant in ("", "main") else variant
            err = ""
            try:
                if subj is None:
                    raise bv.cggmod.AssetFormatError("subject missing")
                frag = bv.bake_anim(subj, varg, anim, viewer_dir=vd)
                ok, reason = _validate_baked(vd, skey, variant, anim)
                if not ok:
                    raise bv.cggmod.AssetFormatError(
                        "invalid output: %s" % reason)
                with lock:
                    con.execute(
                        "UPDATE jobs SET status='done',progress=100,"
                        "finished_at=?,output_png=?,output_json=?,"
                        "error_code=NULL,error_message=NULL WHERE id=?",
                        (time.time(), frag.get("png"), frag.get("json"),
                         jid))
                    con.commit()
                    stats["done"] += 1
            except Exception as exc:
                code = "error"
                msg = str(exc)[:300]
                if isinstance(exc, bv.cggmod.AssetFormatError):
                    code = "unsupported"
                with lock:
                    con.execute(
                        "UPDATE jobs SET status='failed',progress=0,"
                        "finished_at=?,error_code=?,error_message=?,"
                        "last_reason=? WHERE id=?",
                        (time.time(), code, msg, msg, jid))
                    con.commit()
                    stats["failed"] += 1
            with lock:
                now = time.time()
                rate = (stats["done"] + stats["failed"] -
                        stats["last_done"]) / max(now - stats["last"],
                                                  0.001)
                stats["last"] = now
                stats["last_done"] = stats["done"] + stats["failed"]
                cur = "%s/%s" % (skey, anim)
                _write_status(con, "running", cur, rate)
                if limit and stats["done"] + stats["failed"] >= limit:
                    stop_flag.set()

    threads = [threading.Thread(target=worker, daemon=True)
               for _ in range(workers)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    # final state
    if _meta(con, "cancelled") == "1":
        con.execute("UPDATE jobs SET status='cancelled' "
                    "WHERE status='pending'")
        con.commit()
        state = "cancelled"
    elif _meta(con, "paused") == "1":
        state = "paused"
    else:
        remaining = con.execute(
            "SELECT COUNT(*) FROM jobs WHERE status='pending'"
        ).fetchone()[0]
        state = "finished" if remaining == 0 else "interrupted"
    _set_meta(con, "run_state", state)
    st = _write_status(con, state)
    # one manifest rebuild at the end — never per job
    if st["done"] > 0:
        try:
            cat = _meta(con, "catalog")
            if cat:
                bv.build_manifest(bv._load_catalog(cat),
                                  manifest_name="fixture_manifest.json",
                                  include_bg=False)
            else:
                bv.build_manifest()
        except Exception as exc:
            print("manifest rebuild failed: %s" % exc, file=sys.stderr)
    print(json.dumps({"run": state, "status": st}))
    return 0


def cmd_status(args):
    con = _connect()
    st = _write_status(con, _meta(con, "run_state", "idle"))
    print(json.dumps(st, indent=1))
    return 0


def cmd_flag(args):
    con = _connect()
    flag = args.flag
    if flag == "pause":
        _set_meta(con, "paused", "1")
    elif flag == "resume":
        # resume continues interrupted work: clear pause AND the
        # cancel latch so a subsequent `run` is allowed again
        _set_meta(con, "paused", "0")
        _set_meta(con, "cancelled", "0")
    elif flag == "cancel":
        _set_meta(con, "cancelled", "1")
        _set_meta(con, "paused", "0")
        # queued jobs are cancelled immediately; a running job finishes
        # (bounded ~seconds) or is killed externally and recovered as
        # 'pending' on the next run
        con.execute("UPDATE jobs SET status='cancelled' "
                    "WHERE status='pending'")
        con.commit()
    print(json.dumps({flag: "ok"}))
    return 0


def cmd_report(args):
    con = _connect()
    rows = con.execute(
        "SELECT status, error_code, COUNT(*) FROM jobs "
        "GROUP BY status, error_code ORDER BY 3 DESC").fetchall()
    rep = {"generated_at": time.time(),
           "db": _db_path(),
           "by_status_error": [
               {"status": r[0], "error_code": r[1], "count": r[2]}
               for r in rows]}
    out = getattr(args, "out", "") or \
        os.path.join(_viewer_dir(), "job_report.json")
    with open(out, "w") as fh:
        json.dump(rep, fh, indent=1)
    print(json.dumps(rep, indent=1))
    return 0


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(prog="asset_jobs")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sc = sub.add_parser("scan")
    sc.add_argument("--report", default="")
    sc.add_argument("--catalog", default="")
    en = sub.add_parser("enqueue")
    en.add_argument("--scope", default="all",
                    choices=["all", "repair", "retry"])
    en.add_argument("--key", default="")
    en.add_argument("--kind", default="")
    en.add_argument("--region", default="")
    en.add_argument("--anim", default="")
    rn = sub.add_parser("run")
    rn.add_argument("--workers", type=int, default=2)
    rn.add_argument("--limit", type=int, default=0)
    sub.add_parser("status")
    for f in ("pause", "resume", "cancel"):
        sub.add_parser(f)
    rp = sub.add_parser("report")
    rp.add_argument("--out", default="")
    args = ap.parse_args(argv)
    args.flag = args.cmd if args.cmd in ("pause", "resume", "cancel") \
        else ""
    try:
        return {"scan": cmd_scan, "enqueue": cmd_enqueue,
                "run": cmd_run, "status": cmd_status,
                "report": cmd_report}.get(args.cmd, cmd_flag)(args)
    except Exception as exc:
        import traceback
        traceback.print_exc()
        # structured failure for the viewer
        rep = getattr(args, "report", "")
        if rep:
            try:
                os.makedirs(os.path.dirname(os.path.abspath(rep)),
                            exist_ok=True)
                with open(rep, "w") as fh:
                    json.dump({"jobs": {"error": str(exc)[:300],
                                        "trace": traceback.format_exc()
                                        [-1500:]}}, fh)
            except Exception:
                pass
        return 3


if __name__ == "__main__":
    raise SystemExit(main())
