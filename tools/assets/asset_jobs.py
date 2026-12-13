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
import shutil
import sqlite3
import sys
import threading
import time

from tools.assets import build_viewer as bv
from tools.assets import storage as _storage

DB_NAME = "jobs.db"
STATUS_JSON = "job_status.json"
SCAN_JSON = "scan_report.json"
RUNLOCK_NAME = "jobs.runlock"
# manifest refresh cadence during a run (V2.11.1b §10): newly baked
# clips become visible without waiting for the whole batch
MANIFEST_EVERY_DONE = 100
MANIFEST_EVERY_SEC = 120.0
DEFAULT_RESERVE_GIB = 20.0

PERMANENT_ERRORS = {"unsupported", "rights_blocked", "subject_not_found",
                    "invalid_input", "precondition"}
MAX_ATTEMPTS = 3


def _viewer_dir():
    return _storage.viewer_dir()


def _db_path():
    return os.path.join(_viewer_dir(), DB_NAME)


def _connect():
    vd = _viewer_dir()
    # missing external volume must fail BEFORE makedirs can create the
    # cache path on the root filesystem (V2.11.1c §10)
    vol = _storage._external_volume_root(vd)
    if vol and not os.path.ismount(vol):
        raise _storage.CacheUnavailable(
            "external cache volume not mounted: %s "
            "(refusing to create cache dirs on root filesystem)" % vol)
    os.makedirs(vd, exist_ok=True)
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
    if st == "gif_only":
        # V2.12A.3: zero-delay CGS but provider GIF exists — bakeable
        # via the provider_gif alternate-source path
        fs = (frag or {}).get("status")
        if fs == "baked":
            return "valid_cache"
        if fs == "stale_cache":
            return "stale_cache"
        if fs == "corrupt_cache":
            return "corrupt_cache"
        return "ready_but_not_reconstructed"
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
        subjects = bv.all_subjects()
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


def _require_volume_for(path):
    """Refuse to create/write under an unmounted external volume —
    never let a missing SSD turn into root-filesystem writes."""
    vol = _storage._external_volume_root(os.path.abspath(path))
    if vol and not os.path.ismount(vol):
        raise _storage.CacheUnavailable(
            "external cache volume not mounted: %s "
            "(refusing to write under %s)" % (vol, path))


def cmd_scan(args):
    rep = scan_catalog(getattr(args, "catalog", "") or None)
    out = getattr(args, "report", "") or \
        os.path.join(_viewer_dir(), SCAN_JSON)
    _require_volume_for(out)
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
    _require_volume_for(sp)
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
    # Repair Cache must be able to rebuild clips whose job already
    # completed — a 'done' row for stale/corrupt output is requeued
    # (V2.11.1b §10); plain 'all' scope still treats done as duplicate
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
        elif row[1] == "done":
            # the scan only yields items that still need work, but the
            # scan may be stale — verify the recorded output live
            # before resurrecting a finished job (V2.11.1b §10)
            frag = bv._cache_fragment(
                _baked_dir(it["key"], it["variant"]), it["anim"],
                {"status": it.get("discover_status") or "ready"})
            if frag.get("status") == "baked":
                n_dup += 1
            else:
                con.execute(
                    "UPDATE jobs SET status='pending',error_code=NULL,"
                    "error_message=NULL,finished_at=NULL,progress=0 "
                    "WHERE id=?", (row[0],))
                n_new += 1
        elif row[1] in ("cancelled", "failed") and \
                (row[2] or 0) < MAX_ATTEMPTS:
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

def _pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError):
        return False


def _acquire_run_lock(vd):
    """One active reconstruction coordinator per cache root.
    Returns True when this process owns jobs.runlock."""
    path = os.path.join(vd, RUNLOCK_NAME)
    for _ in range(2):
        try:
            fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            os.write(fd, str(os.getpid()).encode())
            os.close(fd)
            return True
        except FileExistsError:
            try:
                pid = int(open(path).read().strip() or "0")
            except Exception:
                pid = 0
            if pid and _pid_alive(pid):
                return False
            try:
                os.remove(path)  # stale lock from a dead run
            except OSError:
                return False
        except OSError:
            return False
    return False


def _release_run_lock(vd):
    try:
        os.remove(os.path.join(vd, RUNLOCK_NAME))
    except OSError:
        pass


def _reserve_gib(con, args):
    """Storage reserve in GiB: CLI flag > job meta > env > default 20."""
    val = getattr(args, "reserve_gib", None)
    if val:
        return float(val)
    m = _meta(con, "reserve_gib")
    if m:
        try:
            return float(m)
        except ValueError:
            pass
    env = os.environ.get("FFBE_CACHE_RESERVE_GIB", "")
    if env:
        try:
            return float(env)
        except ValueError:
            pass
    return DEFAULT_RESERVE_GIB


def _free_bytes(path):
    try:
        return shutil.disk_usage(path).free
    except OSError:
        return 0


def _avg_clip_bytes(vd, sample=200):
    """Rough per-clip output size estimate from existing baked files."""
    baked = os.path.join(vd, "baked")
    total = 0
    n = 0
    for root, _dirs, files in os.walk(baked):
        for fn in files:
            if fn.endswith(".png"):
                try:
                    total += os.path.getsize(os.path.join(root, fn))
                    n += 1
                except OSError:
                    pass
                if n >= sample:
                    return total / n
        if n >= sample:
            break
    return (total / n) if n else 1_500_000  # ~1.5 MiB fallback


def _rebuild_manifest(con):
    try:
        cat = _meta(con, "catalog")
        if cat:
            bv.build_manifest(bv._load_catalog(cat),
                              manifest_name="fixture_manifest.json")
        else:
            bv.build_manifest()
    except Exception as exc:
        print("manifest rebuild failed: %s" % exc, file=sys.stderr)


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
    return {s["key"]: s for s in bv.all_subjects(cat)}


def _write_status(con, state, current="", rate=0.0):
    vd = _viewer_dir()
    row = con.execute(
        "SELECT status, COUNT(*) FROM jobs GROUP BY status").fetchall()
    counts = {r[0]: r[1] for r in row}
    total = sum(counts.values())
    done = counts.get("done", 0)
    # average throughput for the CURRENT run (V2.11.1c §8): baseline
    # counters are captured when `run` starts so ETA estimates are not
    # skewed by historical batches
    avg_rate = 0.0
    try:
        base = int(_meta(con, "run_baseline", "0") or 0)
        t0 = float(_meta(con, "run_t0", "0") or 0)
        if t0 > 0:
            avg_rate = (done + counts.get("failed", 0) - base) \
                / max(time.time() - t0, 0.001)
    except (TypeError, ValueError):
        avg_rate = 0.0
    st = {"state": state, "total": total, "done": done,
          "failed": counts.get("failed", 0),
          "pending": counts.get("pending", 0),
          "running": counts.get("running", 0),
          "cancelled": counts.get("cancelled", 0),
          "workers": int(_meta(con, "run_workers", "0") or 0),
          "avg_rate_per_s": round(avg_rate, 3),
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
    # one active coordinator per cache root — a second `run` (or a
    # concurrent viewer/batch invocation) exits instead of double-writing
    if not _acquire_run_lock(vd):
        print(json.dumps({"run": "already_running",
                          "detail": "another reconstruction coordinator "
                                    "holds %s" % RUNLOCK_NAME}))
        return 0
    try:
        return _cmd_run_locked(con, vd, args)
    finally:
        _release_run_lock(vd)


def _cmd_run_locked(con, vd, args):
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
    # throughput baseline for avg_rate_per_s in job_status.json
    _set_meta(con, "run_workers", str(workers))
    _set_meta(con, "run_t0", str(time.time()))
    _set_meta(con, "run_baseline", str(
        con.execute("SELECT COUNT(*) FROM jobs WHERE status IN "
                    "('done','failed')").fetchone()[0]))
    reserve_gib = _reserve_gib(con, args)
    reserve_bytes = int(reserve_gib * (1 << 30))
    pending_est = con.execute(
        "SELECT COUNT(*) FROM jobs WHERE status='pending'").fetchone()[0]
    avg_clip = _avg_clip_bytes(vd)
    est_need = int(pending_est * avg_clip)
    free = _free_bytes(vd)
    # pre-flight disk budget: refuse only when the reserve itself is
    # already breached; the projected need is reported for transparency
    if free < reserve_bytes:
        _set_meta(con, "run_state", "storage_hold")
        _write_status(con, "storage_hold")
        print(json.dumps({"run": "storage_hold",
                          "free_gib": round(free / (1 << 30), 1),
                          "reserve_gib": reserve_gib}))
        return 0
    _set_meta(con, "run_state", "running")
    lock = threading.Lock()
    stats = {"done": 0, "failed": 0, "t0": time.time(), "last": time.time(),
             "last_done": 0, "storage_hold": False, "hit_limit": False,
             "last_manifest": time.time(), "last_manifest_done": 0}
    stop_flag = threading.Event()
    manifest_lock = threading.Lock()

    def paused_or_cancelled():
        with lock:
            return _meta(con, "paused") == "1" or \
                _meta(con, "cancelled") == "1"

    def storage_ok():
        return _free_bytes(vd) >= reserve_bytes

    def maybe_refresh_manifest():
        """Rebuild the manifest periodically so finished clips become
        visible during the batch — single-flight, off the job path."""
        if manifest_lock.locked():
            return
        if not manifest_lock.acquire(blocking=False):
            return
        def _do():
            try:
                _rebuild_manifest(con)
            finally:
                manifest_lock.release()
        threading.Thread(target=_do, daemon=True).start()

    def worker():
        while not stop_flag.is_set():
            if paused_or_cancelled() or stats["storage_hold"]:
                return
            # disk reserve enforced before claiming each job
            if not storage_ok():
                with lock:
                    stats["storage_hold"] = True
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
                    # incremental visibility: refresh manifest every
                    # N completions or T seconds, whichever first
                    if stats["done"] - stats["last_manifest_done"] \
                            >= MANIFEST_EVERY_DONE or \
                            time.time() - stats["last_manifest"] \
                            >= MANIFEST_EVERY_SEC:
                        stats["last_manifest"] = time.time()
                        stats["last_manifest_done"] = stats["done"]
                        maybe_refresh_manifest()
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
                    stats["hit_limit"] = True  # already inside lock
                    stop_flag.set()

    threads = [threading.Thread(target=worker, daemon=True)
               for _ in range(workers)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    # storage hold: pause cleanly, leave pending jobs for resume
    if stats["storage_hold"]:
        _set_meta(con, "paused", "1")
        _set_meta(con, "run_state", "storage_hold")
        st = _write_status(con, "storage_hold")
        print(json.dumps({"run": "storage_hold", "status": st,
                          "reserve_gib": reserve_gib,
                          "free_gib": round(_free_bytes(vd) / (1 << 30), 1)}))
        return 0
    # final state
    if _meta(con, "cancelled") == "1":
        con.execute("UPDATE jobs SET status='cancelled' "
                    "WHERE status='pending'")
        con.commit()
        state = "cancelled"
    elif _meta(con, "paused") == "1":
        state = "paused"
    elif stats["hit_limit"]:
        # bounded run finished its limit with work still pending —
        # resumable, not an interruption (V2.11.1c §8)
        state = "limit_reached"
    else:
        remaining = con.execute(
            "SELECT COUNT(*) FROM jobs WHERE status='pending'"
        ).fetchone()[0]
        state = "finished" if remaining == 0 else "interrupted"
    _set_meta(con, "run_state", state)
    st = _write_status(con, state)
    # final manifest rebuild — wait out any in-flight periodic refresh,
    # then rebuild synchronously so the tail jobs are always included
    if st["done"] > 0:
        for _ in range(600):
            if not manifest_lock.locked():
                break
            time.sleep(0.1)
        _rebuild_manifest(con)
    print(json.dumps({"run": state, "status": st,
                      "reserve_gib": reserve_gib,
                      "est_pending_gib": round(
                          est_need / (1 << 30), 1)}))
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
    rn.add_argument("--reserve-gib", type=float, default=0.0,
                    help="free-space reserve in GiB (0 = config/default "
                         "20 GiB)")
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
