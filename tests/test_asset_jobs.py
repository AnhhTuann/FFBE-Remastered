"""V2.11.1a — persistent asset job manager + scan tests."""
import json
import os
import sqlite3
import subprocess
import sys
import time

import pytest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(REPO, "tests", "fixtures", "anim_fixture",
                       "catalog.json")
WORKER = os.path.join(REPO, "tools", "assets", "bake_worker.py")


def _run(viewer_dir, *args, check=True):
    env = dict(os.environ)
    env["FFBE_VIEWER_DIR"] = viewer_dir
    # pytest tmpdirs live on small tmpfs — the default 20 GiB storage
    # reserve would (correctly) hold every run; tests override it
    env["FFBE_CACHE_RESERVE_GIB"] = "0.05"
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


def _db(vdir):
    return sqlite3.connect(os.path.join(vdir, "viewer", "jobs.db"))


def test_scan_writes_summary_and_report(vdir):
    p = _run(vdir, "scan", "--catalog", CATALOG)
    out = json.loads(p.stdout)
    assert out["scan"]["subjects"] == 2
    vd = os.path.join(vdir, "viewer")
    for name in ("scan_report.json", "scan_summary.json"):
        assert os.path.isfile(os.path.join(vd, name))
    summ = json.load(open(os.path.join(vd, "scan_summary.json")))
    assert summ["total_animations"] > 0
    assert "ready_but_not_reconstructed" in summ["counts"]


def test_enqueue_dedupe_and_run(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    p1 = _run(vdir, "enqueue", "--scope", "all")
    n1 = json.loads(p1.stdout)["enqueued"]
    assert n1 > 0
    p2 = _run(vdir, "enqueue", "--scope", "all")
    d = json.loads(p2.stdout)
    assert d["enqueued"] == 0 and d["duplicates"] == n1
    p3 = _run(vdir, "run", "--workers", "2")
    st = json.loads(p3.stdout)["status"]
    assert st["state"] == "finished"
    assert st["done"] == n1 and st["failed"] == 0
    # outputs exist and are valid
    baked = os.path.join(vdir, "viewer", "baked")
    assert os.path.isdir(baked)
    metas = [f for f in os.listdir(baked) if os.path.isdir(
        os.path.join(baked, f))]
    assert metas
    # fixture manifest rebuilt (catalog mode)
    assert os.path.isfile(os.path.join(vdir, "viewer",
                                       "fixture_manifest.json"))


def test_run_is_idempotent_done_jobs_not_redone(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    _run(vdir, "run", "--workers", "2")
    # second enqueue: done jobs must not be resurrected
    p = _run(vdir, "enqueue", "--scope", "all")
    assert json.loads(p.stdout)["enqueued"] == 0
    st = json.loads(_run(vdir, "status").stdout)
    assert st["done"] > 0 and st["pending"] == 0


def test_pause_blocks_run_and_resume_allows(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    _run(vdir, "pause")
    p = _run(vdir, "run", "--workers", "1")
    assert "not started" in p.stdout
    _run(vdir, "resume")
    p2 = _run(vdir, "run", "--workers", "2")
    assert json.loads(p2.stdout)["status"]["done"] > 0


def test_cancel_marks_pending_cancelled(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    _run(vdir, "cancel")
    con = _db(vdir)
    rows = con.execute(
        "SELECT status, COUNT(*) FROM jobs GROUP BY status").fetchall()
    con.close()
    assert rows == [("cancelled", rows[0][1])] or \
        all(r[0] == "cancelled" for r in rows)
    # re-enqueue resurrects cancelled jobs
    p = _run(vdir, "enqueue", "--scope", "all")
    assert json.loads(p.stdout)["enqueued"] > 0
    # resume clears the cancel latch so run works again
    _run(vdir, "resume")
    p2 = _run(vdir, "run", "--workers", "2")
    assert json.loads(p2.stdout)["status"]["done"] > 0


def test_interrupted_running_jobs_recover(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    con = _db(vdir)
    con.execute("UPDATE jobs SET status='running' WHERE id="
                "(SELECT MIN(id) FROM jobs)")
    con.commit()
    con.close()
    p = _run(vdir, "run", "--workers", "1")
    st = json.loads(p.stdout)["status"]
    # the interrupted job was reset to pending and completed
    assert st["done"] + st["failed"] == st["total"]


def test_retry_scope_only_recoverable(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    con = _db(vdir)
    # simulate: one recoverable failure, one permanent failure
    con.execute("UPDATE jobs SET status='failed', attempts=1,"
                " error_code='error', error_message='boom' "
                "WHERE id=(SELECT MIN(id) FROM jobs)")
    con.execute("UPDATE jobs SET status='failed', attempts=1,"
                " error_code='unsupported', error_message='fmt' "
                "WHERE id=(SELECT MAX(id) FROM jobs)")
    con.commit()
    con.close()
    p = _run(vdir, "enqueue", "--scope", "retry")
    assert json.loads(p.stdout)["enqueued"] == 1
    con = _db(vdir)
    rows = con.execute(
        "SELECT status FROM jobs WHERE error_code='unsupported'"
    ).fetchall()
    con.close()
    assert rows == [("failed",)]


def test_max_attempts_blocks_retry(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    _run(vdir, "enqueue", "--scope", "all")
    con = _db(vdir)
    con.execute("UPDATE jobs SET status='failed', attempts=3,"
                " error_code='error' ")
    con.commit()
    con.close()
    p = _run(vdir, "enqueue", "--scope", "retry")
    assert json.loads(p.stdout)["enqueued"] == 0


def test_scope_filters(vdir):
    _run(vdir, "scan", "--catalog", CATALOG)
    p = _run(vdir, "enqueue", "--scope", "all", "--key",
             "fixture:mage")
    assert json.loads(p.stdout)["enqueued"] > 0
    con = _db(vdir)
    keys = {r[0] for r in con.execute(
        "SELECT DISTINCT subject_key FROM jobs")}
    con.close()
    assert keys == {"fixture:mage"}


def test_status_shape(vdir):
    st = json.loads(_run(vdir, "status").stdout)
    for k in ("state", "total", "done", "failed", "pending",
              "running", "cancelled"):
        assert k in st


def test_scan_error_subject_isolated(vdir, tmp_path):
    """A subject that raises during discovery must not kill the scan."""
    cat = tmp_path / "bad_catalog.json"
    cat.write_text(json.dumps({"subjects": [
        {"key": "bad:1", "kind": "unitform", "master_id": "x",
         "name": "Bad", "identity_status": "project_owned",
         "regions": ["CUSTOM"], "identities": {},
         "asset_dir": str(tmp_path),
         "animation_sets": [{"variant": "main",
                             "sprite_sheets": ["nope.png"],
                             "frame_data": "nope.csv",
                             "animation_csvs": ["a.csv"]}]},
    ]}))
    p = _run(vdir, "scan", "--catalog", str(cat))
    out = json.loads(p.stdout)
    assert out["scan"]["subjects"] == 1
