#!/usr/bin/env python3
"""V2.12A.6 — project storage audit & safe cleanup utility.

Classifies FFBE project storage into:
  original_source / required_runtime / regenerable_intermediate /
  obsolete_cache / temporary / protected_recovery

Dry-run by default. Deletion requires BOTH --apply AND an explicit
--target path (no blanket recursive cleanup). Before any delete the
external SSD UUID is verified against cache_config.json / the known
production UUID.

Usage:
  python3 tools/assets/storage_audit.py            # report only
  python3 tools/assets/storage_audit.py --apply --target <path>
"""

import argparse
import json
import os
import shutil
import sys

REPO = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools", "assets"))
import storage  # noqa: E402

EXPECTED_UUID = "E45A55635A553410"
MIN_EXTERNAL_FREE = 20 * 1024 ** 3   # 20 GiB guard
MIN_INTERNAL_FREE = 15 * 1024 ** 3   # 15 GiB guard

# Path-suffix rules -> classification. First match wins.
RULES = [
    # regenerable intermediates (derived decode outputs inside the
    # extracted source tree — originals remain in the .acb/.cpk and
    # in the pinned archives)
    ("extracted/elvlin", (".wav", ".ogg"), "regenerable_intermediate"),
    # extracted USM staging — every payload SHA-256 verified identical
    # to a retained CPK member (V2.12A.6 audit)
    ("extracted/ffbe-cinematics", (".usm",), "regenerable_intermediate"),
    # required runtime caches
    ("FFBE-Remastered-Cache/viewer/baked", (), "required_runtime"),
    ("FFBE-Remastered-Cache/audio/ogg", (), "required_runtime"),
    ("FFBE-Remastered-Cache/cinematics/ogv", (), "required_runtime"),
    ("FFBE-Remastered-Cache/audio/.work", (), "obsolete_cache"),
    # original source
    ("FFBE-Data/archives", (), "original_source"),
    ("FFBE-Data/extracted", (), "original_source"),
]


def classify(rel_path):
    rel = rel_path.replace(os.sep, "/")
    name = os.path.basename(rel_path)
    for prefix, exts, cls in RULES:
        if prefix in rel:
            if not exts or name.lower().endswith(exts):
                return cls
    if "/FFBE-Remastered-Cache/" in rel:
        return "required_runtime"
    if "/FFBE-Data/" in rel:
        return "original_source"
    return "unknown"


def dir_size(path):
    total = 0
    for dp, _dn, fns in os.walk(path):
        for fn in fns:
            try:
                total += os.path.getsize(os.path.join(dp, fn))
            except OSError:
                pass
    return total


def mounted_uuid(mount):
    import subprocess
    r = subprocess.run(["findmnt", "-no", "UUID", "--target", mount],
                       capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def scan_root(root, out):
    for dirpath, dirnames, filenames in os.walk(root):
        # prune nothing — we classify per file
        for fn in filenames:
            p = os.path.join(dirpath, fn)
            rel = os.path.relpath(p, os.path.dirname(root))
            cls = classify(p)
            try:
                sz = os.path.getsize(p)
            except OSError:
                continue
            e = out.setdefault(cls, {"files": 0, "bytes": 0, "samples": []})
            e["files"] += 1
            e["bytes"] += sz
            if len(e["samples"]) < 5:
                e["samples"].append(p)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true",
                    help="actually delete --target (default: dry-run)")
    ap.add_argument("--target", default="",
                    help="explicit directory/file to remove")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    report = {"dry_run": not args.apply, "classes": {}}
    roots = []
    try:
        data_dir = storage.data_dir()
        roots.append(("FFBE-Data", data_dir))
    except Exception as e:
        report["data_dir_error"] = str(e)
    try:
        roots.append(("FFBE-Remastered-Cache", storage.cache_root()))
    except Exception as e:
        report["cache_error"] = str(e)
    roots = [(n, os.path.normpath(p)) for n, p in roots if p]

    for name, root in roots:
        if not os.path.isdir(root):
            continue
        scan_root(root, report["classes"])

    # free space + thresholds
    for label, path in (("internal", "/"),
                        ("external", storage.data_dir())):
        try:
            u = shutil.disk_usage(path)
            report.setdefault("free_space", {})[label] = {
                "path": path, "free_bytes": u.free,
                "free_gib": round(u.free / 1024 ** 3, 2)}
        except OSError:
            pass

    # --- optional explicit-target deletion ---
    if args.target:
        tgt = os.path.normpath(args.target)
        cls = classify(tgt)
        if os.path.isdir(tgt):
            tsize = dir_size(tgt)
        elif os.path.exists(tgt):
            tsize = os.path.getsize(tgt)
        else:
            print("target does not exist: %s" % tgt, file=sys.stderr)
            return 2
        report["target"] = {"path": tgt, "class": cls,
                            "size_bytes": tsize}
        deletable = cls in ("regenerable_intermediate", "obsolete_cache")
        report["target"]["deletable"] = deletable
        if args.apply:
            if not deletable:
                report["target"]["result"] = \
                    "REFUSED: class %s is not deletable" % cls
            else:
                mnt = storage.data_dir()
                uuid = mounted_uuid(mnt)
                if uuid != EXPECTED_UUID:
                    report["target"]["result"] = \
                        "REFUSED: SSD UUID mismatch (%s)" % uuid
                else:
                    if os.path.isdir(tgt):
                        shutil.rmtree(tgt)
                    else:
                        os.remove(tgt)
                    report["target"]["result"] = "deleted"
        else:
            report["target"]["result"] = "dry-run (use --apply)"

    if args.json:
        print(json.dumps(report, indent=2))
        return 0

    print("=== STORAGE AUDIT (%s) ===" %
          ("APPLY" if args.apply else "DRY-RUN"))
    for cls, e in sorted(report["classes"].items()):
        gib = e["bytes"] / 1024 ** 3
        print("  %-26s %8.2f GiB  %6d files" % (cls, gib, e["files"]))
    for label, fs in report.get("free_space", {}).items():
        guard = MIN_EXTERNAL_FREE if label == "external" \
            else MIN_INTERNAL_FREE
        ok = "OK" if fs["free_bytes"] >= guard else "BELOW-GUARD"
        print("  free %-8s %8.2f GiB  [%s]" %
              (label, fs["free_gib"], ok))
    if "target" in report:
        t = report["target"]
        print("  target: %s [%s] %.2f GiB -> %s" %
              (t["path"], t["class"],
               t["size_bytes"] / 1024 ** 3, t["result"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
