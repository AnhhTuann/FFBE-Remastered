"""V2.11.1c — family-audit, bounded-run, storage-safety tests."""
import json
import os
import sqlite3
import subprocess
import sys

import pytest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(REPO, "tests", "fixtures", "anim_fixture",
                       "catalog.json")
WORKER = os.path.join(REPO, "tools", "assets", "bake_worker.py")
# Identity-extras tests need the restricted local evidence catalog
# (unit_identity_sources.json), never checked out in CI.
REAL_IDENTITY_SOURCES = os.path.join(
    REPO, "content-local", "archives", "daddyraegen", "f82d603",
    "catalog", "unit_identity_sources.json")
requires_real_catalog = pytest.mark.skipif(
    not os.path.isfile(REAL_IDENTITY_SOURCES),
    reason="requires restricted local catalog (content-local)")


def _run(viewer_dir, *args, check=True, extra_env=None):
    env = dict(os.environ)
    env["FFBE_VIEWER_DIR"] = viewer_dir
    env["FFBE_CACHE_RESERVE_GIB"] = "0.05"
    if extra_env:
        env.update(extra_env)
    p = subprocess.run(
        [sys.executable, WORKER, REPO, "jobs"] + list(args),
        env=env, capture_output=True, text=True, timeout=300)
    if check and p.returncode != 0:
        raise AssertionError("jobs %s failed rc=%d\n%s\n%s" % (
            args, p.returncode, p.stdout[-2000:], p.stderr[-2000:]))
    return p


@pytest.fixture()
def vdir(tmp_path):
    return str(tmp_path / "viewer")


def _scan_enqueue(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")


# ------------------------------------------------------------ queue

def test_run_limit_bounds_execution(vdir):
    """--limit N must stop after N completions and leave the rest
    pending under an honest 'limit_reached' state (V2.11.1c §8)."""
    _scan_enqueue(vdir)
    con = sqlite3.connect(os.path.join(vdir, "viewer", "jobs.db"))
    total = con.execute("SELECT COUNT(*) FROM jobs").fetchone()[0]
    con.close()
    assert total > 3
    db = os.path.join(vdir, "viewer", "jobs.db")

    def done_count():
        c = sqlite3.connect(db)
        n = c.execute("SELECT COUNT(*) FROM jobs WHERE status='done'"
                      ).fetchone()[0]
        c.close()
        return n

    d0 = done_count()
    p = _run(vdir, "run", "--workers", "2", "--limit", "2")
    st = json.loads(p.stdout)["status"]
    assert st["state"] == "limit_reached"
    # in-flight workers may overshoot the limit by < workers count
    d1 = done_count()
    assert 2 <= d1 - d0 <= 4
    assert st["pending"] == total - d1
    # a second bounded run continues where the first stopped
    d2 = done_count()
    p2 = _run(vdir, "run", "--workers", "2", "--limit", "2")
    assert json.loads(p2.stdout)["status"]["state"] == "limit_reached"
    d3 = done_count()
    assert 2 <= d3 - d2 <= 4
    # unbounded run finishes the remainder
    p3 = _run(vdir, "run", "--workers", "2")
    st3 = json.loads(p3.stdout)["status"]
    assert st3["state"] == "finished"
    assert done_count() + st3["failed"] == total


def test_status_reports_workers_and_avg_rate(vdir):
    _scan_enqueue(vdir)
    _run(vdir, "run", "--workers", "3", "--limit", "2")
    st = json.loads(_run(vdir, "status").stdout)
    assert st["workers"] == 3
    assert "avg_rate_per_s" in st


def test_missing_external_volume_refused(vdir):
    """A configured cache root on an unmounted /run/media volume must
    fail BEFORE any directory is created on the root filesystem."""
    fake_vol = "/run/media/ffbe-test-nonexistent-volume-zz"
    fake_root = fake_vol + "/FFBE-Cache"
    assert not os.path.exists(fake_vol)
    env = {"FFBE_CACHE_ROOT": fake_root}
    # status touches the DB -> must refuse
    p = _run(str(vdir), "status", check=False, extra_env=env)
    assert p.returncode != 0
    # scan with default report path -> must refuse before makedirs
    p2 = _run(str(vdir), "scan", "--catalog", CATALOG,
              check=False, extra_env=env)
    assert p2.returncode != 0
    assert not os.path.exists(fake_vol), \
        "refused command must not create dirs on root filesystem"


# ------------------------------------------------------- family audit

@requires_real_catalog
def test_cref_conflict_suppresses_unproven_link():
    """GL reports character_reference '0' for 401014507 while JP links
    it to Rain (100000102). Conflicting regional evidence must NOT
    merge the unit into Rain's family (V2.11.1c §5)."""
    from tools.assets import subjects as subjmod
    extras = subjmod._identity_extras()
    e = extras.get("401014507")
    assert e is not None
    assert e.get("character_reference") is None
    assert e.get("character_reference_conflict") is True
    ff = subjmod._family_fields({"GL": "401014507"})
    assert ff.get("group_id") == "401014507"
    assert ff.get("character_reference_conflict") is True


@requires_real_catalog
def test_unanimous_cref_still_groups():
    """Hyoh (100016205) has cref=100000102 in EVERY source — the link
    is proven and must keep grouping under Rain's family."""
    from tools.assets import subjects as subjmod
    extras = subjmod._identity_extras()
    e = extras.get("100016205")
    assert e is not None
    assert e.get("character_reference") == "100000102"
    assert not e.get("character_reference_conflict")
    ff = subjmod._family_fields({"GL": "100016205", "JP": "100016205"})
    assert ff.get("group_id") == "100000102"
