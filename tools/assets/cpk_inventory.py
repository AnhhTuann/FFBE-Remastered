#!/usr/bin/env python3
"""V2.11.2 — CPK container inventory (filename-table level).

Read-only structural scan of CRIWARE ``.cpk`` archives. For each
container records size, SHA-256, ``@UTF`` chunk count, and the member
filenames recovered from embedded UTF string buffers (printable
NUL-terminated names such as ``LBM.usm``, ``*.tga``, ``*.wav``).

LIMITATIONS (documented, not hidden):
- The CPK TOC ``@UTF`` tables in this dataset use a non-standard
  (big-endian / variant) header layout; generic LE @UTF parsing does
  not apply. Member OFFSETS/SIZES are therefore NOT recovered here —
  filename-level inventory only. Full TOC decode is a V2.13 research
  item (see docs/v2/audit/CONTAINER_FORMAT_RESEARCH.md).
- Payload data is not decrypted or extracted.

Usage:
  python3 -m tools.assets.cpk_inventory --cpk <file.cpk> [--json]
  python3 -m tools.assets.cpk_inventory --lbmovie --out report.json
  python3 -m tools.assets.cpk_inventory --all-cpk --out report.json
"""

import argparse
import hashlib
import json
import os
import re
import sys

_NAME_RE = re.compile(rb"[A-Za-z0-9_\-./]{3,120}\.(?:usm|wav|tga|png|"
                      rb"jpg|jpeg|acb|awb|hca|adx|bin|dat|mp4|webm|"
                      rb"txt|xml|json|csv|skl|efx|efb)", re.I)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def scan_cpk(path, max_bytes=None):
    """Return filename members + @UTF count for one CPK."""
    size = os.path.getsize(path)
    names = {}
    utf_count = 0
    with open(path, "rb") as fh:
        data = fh.read() if max_bytes is None else fh.read(max_bytes)
    utf_count = data.count(b"@UTF")
    for m in _NAME_RE.finditer(data):
        name = m.group(0).decode("ascii", "replace").strip(".")
        # keep the longest match per basename position set
        names[name] = names.get(name, 0) + 1
    exts = {}
    for n in names:
        ext = n.rsplit(".", 1)[-1].lower()
        exts[ext] = exts.get(ext, 0) + 1
    return {"path": path, "size": size, "sha256": sha256_file(path),
            "utf_markers": utf_count,
            "member_names": sorted(names),
            "ext_counts": exts}


def _iter_cpk_files(root):
    for dirpath, _dirs, files in os.walk(root):
        for f in files:
            if f.lower().endswith(".cpk"):
                yield os.path.join(dirpath, f)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="cpk_inventory")
    ap.add_argument("--cpk", default="")
    ap.add_argument("--lbmovie", action="store_true")
    ap.add_argument("--all-cpk", action="store_true")
    ap.add_argument("--root", default="content-local/extracted")
    ap.add_argument("--out", default="")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    if args.cpk:
        r = scan_cpk(args.cpk)
        if args.json:
            print(json.dumps(r, indent=1, ensure_ascii=False))
        else:
            print(f"{r['path']}\n  size={r['size']} "
                  f"utf={r['utf_markers']} names={len(r['member_names'])} "
                  f"exts={r['ext_counts']}")
            for n in r["member_names"][:60]:
                print("   ", n)
        return 0

    targets = []
    if args.lbmovie:
        # LBMovie CPKs live under <pack>/native/common_lang/sd/unit in
        # each data-XXX pack — discover all of them under --root
        targets = []
        for dirpath, _dirs, files in os.walk(args.root):
            if os.path.basename(dirpath) != "unit":
                continue
            for f in files:
                if "LBMovie" in f and f.endswith(".cpk"):
                    targets.append(os.path.join(dirpath, f))
        targets.sort()
    elif args.all_cpk:
        targets = sorted(_iter_cpk_files(args.root))
    else:
        ap.error("need --cpk, --lbmovie or --all-cpk")
        return 2

    results = []
    for i, p in enumerate(targets, 1):
        rel = os.path.relpath(p, args.root)
        try:
            r = scan_cpk(p)
            rec = {"file": rel, "size": r["size"],
                   "sha256": r["sha256"],
                   "utf_markers": r["utf_markers"],
                   "ext_counts": r["ext_counts"],
                   "member_names": r["member_names"]}
        except Exception as exc:  # noqa: BLE001
            rec = {"file": rel, "error": str(exc)[:200]}
        mm = re.search(r"(\d{9})", os.path.basename(p))
        if mm:
            rec["unit_id"] = mm.group(1)
        results.append(rec)
        print(f"{i}/{len(targets)} {os.path.basename(p)} "
              f"names={len(rec.get('member_names', []))}", flush=True)

    out = args.out or os.path.join(
        "content-local/reports/v2.11.2/"
        + ("lbmovie_inventory.json" if args.lbmovie
           else "cpk_inventory.json"))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8") as fh:
        json.dump({"generated_by": "tools/assets/cpk_inventory.py",
                   "containers": len(results), "results": results},
                  fh, indent=1, ensure_ascii=False)
    print(f"wrote {out} ({len(results)} containers)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
