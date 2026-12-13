#!/usr/bin/env python3
"""Convert FFBE USM cinematics to Godot-playable OGV (Theora+Vorbis).

Reads content-local/reports/v2.12b-cinematic/cinematic_inventory.json,
deduplicates video members by payload SHA-256 (identical USMs share one
transcode while every logical asset keeps its own catalog reference),
and encodes each unique payload once:

  ffmpeg -i <usm> -c:v libtheora -q:v 6 -c:a libvorbis -q:a 4 <sha16>.ogv

Output (external cache root, gitignored):
  <cache>/cinematics/ogv/<sha256[:16]>.ogv
  <cache>/cinematics/cinematic_files.jsonl — per-member -> ogv mapping

Atomic .tmp writes; resumable (existing outputs skipped); original USM
bytes are never modified.
"""

import argparse
import concurrent.futures as cf
import json
import os
import subprocess
import sys

REPO = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, REPO)
from tools.assets import storage  # noqa: E402

INVENTORY = os.path.join(
    REPO, "content-local", "reports", "v2.12b-cinematic",
    "cinematic_inventory.json")
CINE_ROOT = "cinematics"


def usm_abs(vm, cine_staging):
    p = vm.get("extracted_path") or ""
    if p:
        cand = os.path.join(REPO, "content-local", "extracted",
                            "elvlin", "39", p)
        # extracted_path is relative to elvlin root (../../ffbe-cinematics)
        cand = os.path.normpath(cand)
        if os.path.exists(cand):
            return cand
    # fallback: standalone usm path under elvlin root
    return None


def convert_one(usm_path, sha, ogv_dir):
    out = os.path.join(ogv_dir, sha[:16] + ".ogv")
    if os.path.exists(out) and os.path.getsize(out) > 0:
        return out, None
    tmp = out + ".tmp"
    cmd = ["ffmpeg", "-hide_banner", "-v", "error", "-y",
           "-i", usm_path,
           "-c:v", "libtheora", "-q:v", "6",
           "-c:a", "libvorbis", "-q:a", "4",
           "-f", "ogg", tmp]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
    if r.returncode != 0 or not os.path.exists(tmp):
        return None, (r.stderr or r.stdout or "ffmpeg failed")[-300:]
    os.replace(tmp, out)
    return out, None


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--inventory", default=INVENTORY)
    args = ap.parse_args(argv)

    cine = json.load(open(args.inventory))
    cache = storage.cache_root(create=True)
    cine_root = os.path.join(cache, CINE_ROOT)
    storage.ensure_writable(cine_root)
    ogv_dir = os.path.join(cine_root, "ogv")
    os.makedirs(ogv_dir, exist_ok=True)
    index_path = os.path.join(cine_root, "cinematic_files.jsonl")

    elvlin = os.path.join(storage.data_dir(), "extracted", "elvlin", "39")

    # unique payloads: sha -> representative member
    uniq = {}
    members = []
    for vm in cine.get("video_members", []):
        sha = vm.get("sha256")
        members.append(vm)
        if sha and sha not in uniq:
            uniq[sha] = vm
    # standalone usms
    for s in cine.get("standalone_usm", []):
        sha = s.get("sha256")
        if sha and sha not in uniq:
            uniq[sha] = {"cpk": "", "name": os.path.basename(s["file"]),
                         "sha256": sha,
                         "extracted_path": s["file"],
                         "standalone": True}

    jobs = []
    for sha, vm in sorted(uniq.items()):
        rel = vm.get("extracted_path") or ""
        path = os.path.join(elvlin, rel) if rel else ""
        path = os.path.normpath(path)
        if not os.path.exists(path):
            # extracted_path may already be relative differently
            alt = os.path.join(REPO, "content-local", rel)
            if os.path.exists(alt):
                path = alt
        if not os.path.exists(path):
            print(f"MISSING usm for {sha[:12]}: {rel}", flush=True)
            continue
        jobs.append((sha, path))
    if args.limit:
        jobs = jobs[:args.limit]
    print(f"{len(jobs)} unique payloads -> {ogv_dir}", flush=True)

    results = {}
    n_err = 0
    with cf.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = {ex.submit(convert_one, p, s, ogv_dir): s
                for s, p in jobs}
        for i, fut in enumerate(cf.as_completed(futs), 1):
            sha = futs[fut]
            out, err = fut.result()
            if err:
                n_err += 1
                print(f"ERR {sha[:12]}: {err[:200]}", flush=True)
            else:
                results[sha] = os.path.relpath(out, cache)
            if i % 20 == 0 or i == len(jobs):
                print(f"[{i}/{len(jobs)}] errors={n_err}", flush=True)

    # write per-member mapping
    with open(index_path, "w", encoding="utf-8") as out:
        for vm in members:
            sha = vm.get("sha256")
            ogv = results.get(sha)
            out.write(json.dumps({
                "cpk": vm.get("cpk"),
                "member": vm.get("name"),
                "sha256": sha,
                "ogv": ogv,
                "status": "decoded" if ogv else "failed_or_missing",
                "joins": vm.get("joins"),
                "probe": vm.get("probe"),
                "category": vm.get("category"),
            }, ensure_ascii=False) + "\n")
        for s in cine.get("standalone_usm", []):
            sha = s.get("sha256")
            ogv = results.get(sha)
            out.write(json.dumps({
                "cpk": "", "member": os.path.basename(s["file"]),
                "sha256": sha, "ogv": ogv,
                "status": "decoded" if ogv else "failed_or_missing",
                "standalone": True,
                "probe": s.get("probe"),
                "category": "standalone",
            }, ensure_ascii=False) + "\n")
    print(f"done. errors={n_err} wrote {index_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
