"""V2.11.1b — hotfix regression tests.

Covers: manifest duplication/idempotence, unique subject keys,
collision reporting, atomic rebuild cache preservation, worker startup
failure reporting, storage reserve enforcement and coordinator
exclusion.
"""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile

import pytest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(REPO, "tests", "fixtures", "anim_fixture",
                       "catalog.json")
WORKER = os.path.join(REPO, "tools", "assets", "bake_worker.py")
BV = os.path.join(REPO, "tools", "assets", "build_viewer.py")
# Real-catalog regression tests need the restricted local source tree
# (content-local/archives/...), which is never present in CI.
REAL_CATALOG_DIR = os.path.join(
    REPO, "content-local", "archives", "daddyraegen", "f82d603",
    "catalog")
requires_real_catalog = pytest.mark.skipif(
    not os.path.isdir(REAL_CATALOG_DIR),
    reason="requires restricted local catalog (content-local)")


def _env(vdir, reserve="0.05"):
    env = dict(os.environ)
    env["FFBE_VIEWER_DIR"] = vdir
    env["FFBE_CACHE_RESERVE_GIB"] = reserve
    return env


def _jobs(vdir, *args, check=True, reserve="0.05"):
    p = subprocess.run(
        [sys.executable, WORKER, REPO, "jobs"] + list(args),
        env=_env(vdir, reserve), capture_output=True, text=True,
        timeout=300)
    if check and p.returncode != 0:
        raise AssertionError("jobs %s failed rc=%d\n%s\n%s" % (
            args, p.returncode, p.stdout[-2000:], p.stderr[-2000:]))
    return p


@pytest.fixture()
def vdir(tmp_path):
    return str(tmp_path / "viewer")


# ---------------------------------------------------------- manifest

@requires_real_catalog
def test_manifest_subjects_included_exactly_once(vdir, tmp_path):
    """Regression: main()/build_manifest() used to append battle
    backgrounds twice (13,432 subjects). all_subjects() is the single
    composition point."""
    sys.path.insert(0, REPO)
    from tools.assets import build_viewer as bv
    subs = bv.all_subjects()
    kinds = {}
    for s in subs:
        kinds[s["kind"]] = kinds.get(s["kind"], 0) + 1
    # real catalog baseline (verified V2.11.1a): 10,692 subjects,
    # 2,740 battle backgrounds — each file exactly once
    assert kinds.get("battlebg") == 2740
    assert sum(kinds.values()) == 10692
    keys = [s["key"] for s in subs]
    assert len(keys) == len(set(keys)), "duplicate subject keys"


@requires_real_catalog
def test_manifest_generation_idempotent(vdir):
    vd = os.path.join(vdir, "viewer")
    os.makedirs(vd, exist_ok=True)
    sys.path.insert(0, REPO)
    from tools.assets import build_viewer as bv
    subs = bv.all_subjects()
    st1 = bv.build_manifest(list(subs), viewer_dir=vd,
                            manifest_name="m1.json")
    st2 = bv.build_manifest(list(subs), viewer_dir=vd,
                            manifest_name="m2.json")
    m1 = json.load(open(os.path.join(vd, "m1.json")))
    m2 = json.load(open(os.path.join(vd, "m2.json")))
    assert len(m1["subjects"]) == len(m2["subjects"]) == 10692
    assert st1["subjects"] == st2["subjects"] == 10692
    assert st1["kinds"]["battlebg"] == 2740
    # passing an already-complete list must NOT re-append backgrounds
    assert len(m1["subjects"]) == len(subs)


def test_manifest_collision_reporting(vdir, tmp_path):
    """Same key + different content is reported, never silently merged."""
    sys.path.insert(0, REPO)
    from tools.assets import build_viewer as bv
    vd = os.path.join(vdir, "viewer")
    os.makedirs(vd, exist_ok=True)
    fake = [
        {"key": "x:1", "kind": "enemy", "master_id": "1", "name": "A",
         "identity_status": "project_owned", "regions": [],
         "identities": {}, "anims": {}},
        {"key": "x:1", "kind": "enemy", "master_id": "1", "name": "B",
         "identity_status": "project_owned", "regions": [],
         "identities": {}, "anims": {}},
        {"key": "x:1", "kind": "enemy", "master_id": "1", "name": "A",
         "identity_status": "project_owned", "regions": [],
         "identities": {}, "anims": {}},
    ]
    st = bv.build_manifest(fake, viewer_dir=vd, manifest_name="c.json")
    assert st["key_collisions"] == ["x:1"]
    assert st["duplicate_keys_deduped"] == 1
    m = json.load(open(os.path.join(vd, "c.json")))
    # collision records are preserved (2 distinct), exact dup removed
    assert len(m["subjects"]) == 2


# ------------------------------------------------------- rebuild safety

def _bake_fixture(vdir):
    p = subprocess.run(
        [sys.executable, WORKER, REPO, "bake",
         "--catalog", CATALOG, "--key", "fixture:knight",
         "--variant", "main", "--anims", "attack",
         "--report", os.path.join(vdir, "r.json")],
        env=_env(vdir), capture_output=True, text=True, timeout=120)
    return p


def test_rebuild_preserves_cache_on_failure(vdir):
    """A failed rebuild must leave the previous valid cache intact."""
    p = _bake_fixture(vdir)
    assert p.returncode == 0, p.stderr[-500:]
    vd = os.path.join(vdir, "viewer")
    bdir = os.path.join(vd, "baked", "fixture__knight", "main")
    png = os.path.join(bdir, "attack.png")
    js = os.path.join(bdir, "attack.json")
    assert os.path.isfile(png) and os.path.isfile(js)
    before_png = open(png, "rb").read()
    # break the source sheet so the next bake fails mid-pipeline
    import glob
    sheets = glob.glob(os.path.join(
        REPO, "tests/fixtures/anim_fixture/files/**/*.png"),
        recursive=True)
    assert sheets, "fixture sheets missing"
    victim = sheets[0]
    os.rename(victim, victim + ".away")
    try:
        p2 = _bake_fixture(vdir)
        # bake may report failure via report rather than rc
        rep = json.load(open(os.path.join(vdir, "r.json")))
        st = rep["bake"]["jobs"][0]["status"]
        assert st != "ok", "bake unexpectedly succeeded"
    finally:
        os.rename(victim + ".away", victim)
    # previous cache fully preserved
    assert open(png, "rb").read() == before_png
    assert os.path.isfile(js)


def test_no_tmp_dirs_left_after_bake(vdir):
    _bake_fixture(vdir)
    bdir = os.path.join(vdir, "viewer", "baked", "fixture__knight",
                        "main")
    leftovers = [f for f in os.listdir(bdir) if ".tmp-" in f]
    assert leftovers == []


# ------------------------------------------------- worker diagnostics

def test_worker_argparse_failure_writes_report(vdir, tmp_path):
    """argparse SystemExit must still produce a structured report —
    previously a bare exit code surfaced as worker_exit."""
    rep = os.path.join(vdir, "bad_args.json")
    p = subprocess.run(
        [sys.executable, WORKER, REPO, "bake", "--catalog", CATALOG,
         "--key", "fixture:knight", "--bogus-flag", "--report", rep],
        env=_env(vdir), capture_output=True, text=True, timeout=60)
    assert os.path.isfile(rep), "no report written for argparse failure"
    data = json.load(open(rep))
    assert data["bake"]["failed"] == 1
    assert data["bake"]["jobs"][0]["status"] == "fail"


def test_worker_startup_failure_report(vdir):
    """A nonexistent repo root must not crash silently."""
    rep = os.path.join(vdir, "startup_fail.json")
    p = subprocess.run(
        [sys.executable, WORKER, "/nonexistent/repo/xyz", "bake",
         "--report", rep],
        env=_env(vdir), capture_output=True, text=True, timeout=60)
    assert os.path.isfile(rep + ".log") or os.path.isfile(rep)


# ------------------------------------------------------- batch safety

def test_storage_reserve_holds_run(vdir):
    _jobs(vdir, "scan", "--catalog", CATALOG)
    _jobs(vdir, "enqueue", "--scope", "all")
    p = _jobs(vdir, "run", "--workers", "1", reserve="99999")
    out = json.loads(p.stdout)
    assert out["run"] == "storage_hold"
    con = sqlite3.connect(os.path.join(vdir, "viewer", "jobs.db"))
    done = con.execute(
        "SELECT COUNT(*) FROM jobs WHERE status='done'").fetchone()[0]
    con.close()
    assert done == 0


def test_concurrent_run_excluded(vdir):
    _jobs(vdir, "scan", "--catalog", CATALOG)
    _jobs(vdir, "enqueue", "--scope", "all")
    lock = os.path.join(vdir, "viewer", "jobs.runlock")
    os.makedirs(os.path.dirname(lock), exist_ok=True)
    with open(lock, "w") as fh:
        fh.write(str(os.getpid()))  # this live test process
    p = _jobs(vdir, "run", "--workers", "1")
    assert json.loads(p.stdout)["run"] == "already_running"
    os.remove(lock)
    p2 = _jobs(vdir, "run", "--workers", "2")
    assert "status" in json.loads(p2.stdout)


def test_repair_requeues_done_jobs(vdir):
    _jobs(vdir, "scan", "--catalog", CATALOG)
    _jobs(vdir, "enqueue", "--scope", "all")
    _jobs(vdir, "run", "--workers", "2")
    vd = os.path.join(vdir, "viewer")
    con = sqlite3.connect(os.path.join(vd, "jobs.db"))
    done_before = con.execute(
        "SELECT COUNT(*) FROM jobs WHERE status='done'").fetchone()[0]
    con.close()
    assert done_before > 0
    # corrupt one baked json -> next scan reports corrupt_cache
    import glob
    metas = glob.glob(os.path.join(vd, "baked", "*", "*", "*.json"))
    assert metas
    victim = metas[0]
    saved = open(victim, "rb").read()
    os.remove(victim)
    try:
        _jobs(vdir, "scan", "--catalog", CATALOG)
        p = _jobs(vdir, "enqueue", "--scope", "repair")
        n = json.loads(p.stdout)["enqueued"]
        assert n >= 1, "repair did not requeue the corrupt done job"
        _jobs(vdir, "run", "--workers", "2")
    finally:
        with open(victim, "wb") as fh:
            fh.write(saved)
    con = sqlite3.connect(os.path.join(vd, "jobs.db"))
    row = con.execute(
        "SELECT status FROM jobs WHERE output_json=?", (victim,)
    ).fetchone()
    con.close()
    assert row and row[0] == "done"
