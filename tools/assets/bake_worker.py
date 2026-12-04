#!/usr/bin/env python3
"""Bake worker entry point for the Godot asset viewer.

Usage: python3 tools/assets/bake_worker.py <repo_root> <build_viewer args...>

Chdirs to <repo_root> and prepends it to sys.path so ``tools.assets``
resolves no matter which directory Godot (or the user) was launched from.
All arguments after <repo_root> are forwarded verbatim to
``tools.assets.build_viewer.main()`` — no shell is involved.

Diagnostics: if ``--report <path>`` is present, stdout/stderr are also
tee'd to ``<report>.log`` and any uncaught exception produces a minimal
structured report so the viewer never sees a bare worker_exit.
"""
import os
import sys
import traceback


def _report_path(argv):
    for i, a in enumerate(argv):
        if a == "--report" and i + 1 < len(argv):
            return argv[i + 1]
        if a.startswith("--report="):
            return a.split("=", 1)[1]
    return None


def _minimal_report(path, exc):
    import json
    try:
        os.makedirs(os.path.dirname(os.path.abspath(path)),
                    exist_ok=True)
        job = {"key": "", "variant": "main", "anim": "",
               "status": "fail", "png": None, "json": None,
               "error_code": "worker_crash",
               "error_message": f"{type(exc).__name__}: {exc}"[:400],
               "cache": "skip", "elapsed": 0.0}
        rep = {"bake": {"requested": 1, "ok": 0, "failed": 1,
                        "jobs": [job]},
               "manifest_stats": {},
               "worker_error": traceback.format_exc()[-2000:]}
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(rep, fh, indent=1)
        os.replace(tmp, path)
    except Exception:
        pass


def main() -> int:
    if len(sys.argv) < 3:
        print("usage: bake_worker.py <repo_root> <build_viewer args...>",
              file=sys.stderr)
        return 2
    repo = os.path.realpath(sys.argv[1])
    forwarded = sys.argv[2:]

    # Resolve the report path BEFORE any fallible startup work so even
    # chdir/import/argparse failures can produce a structured report.
    is_jobs = bool(forwarded) and forwarded[0] == "jobs"
    report = None if is_jobs else _report_path(forwarded)
    log_fh = None

    # Tee stdout/stderr as early as possible so startup exceptions,
    # argparse usage errors and import failures are all captured.
    try:
        if is_jobs:
            job_log = os.environ.get("FFBE_JOB_LOG", "")
            if job_log:
                os.makedirs(os.path.dirname(os.path.abspath(job_log)),
                            exist_ok=True)
                log_fh = open(job_log, "w", encoding="utf-8",
                              buffering=1)
        elif report:
            log_path = report + ".log"
            os.makedirs(os.path.dirname(os.path.abspath(log_path)),
                        exist_ok=True)
            log_fh = open(log_path, "w", encoding="utf-8",
                          buffering=1)
        if log_fh is not None:
            sys.stdout = sys.stderr = log_fh
    except Exception:
        log_fh = None

    try:
        os.chdir(repo)
        sys.path.insert(0, repo)
    except Exception as exc:
        traceback.print_exc()
        if report:
            _minimal_report(report, exc)
        return 3

    if is_jobs:
        sys.argv = [os.path.join(repo, "tools", "assets",
                                 "asset_jobs.py")] + forwarded[1:]
    else:
        sys.argv = [os.path.join(repo, "tools", "assets",
                                 "build_viewer.py")] + forwarded
    try:
        if is_jobs:
            from tools.assets.asset_jobs import main as aj_main
            return aj_main(forwarded[1:])
        from tools.assets.build_viewer import main as bv_main
        return bv_main()
    except SystemExit as exc:
        # argparse/--help paths exit via SystemExit; a nonzero exit with
        # a report path still owes the viewer a structured failure.
        code = exc.code if isinstance(exc.code, int) else 1
        if report and not os.path.exists(report):
            _minimal_report(report, RuntimeError(
                "worker SystemExit(%s) — see %s.log" % (code, report)))
        return code
    except Exception as exc:
        traceback.print_exc()
        if report:
            _minimal_report(report, exc)
        return 3
    finally:
        if log_fh is not None:
            try:
                log_fh.close()
            except Exception:
                pass


if __name__ == "__main__":
    raise SystemExit(main())
