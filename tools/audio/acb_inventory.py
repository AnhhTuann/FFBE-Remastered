#!/usr/bin/env python3
"""Enumerate every audio stream inside FFBE CRI ACB containers.

Uses ``vgmstream-cli -I`` (metadata-only, no decode) to list subsongs
per ACB. FFBE ``.acb`` files are self-contained CRIWARE containers
holding embedded HCA waveforms; vgmstream exposes each waveform/cue as
a numbered subsong with name, codec, duration, channels and loop
points.

Output (local-only, gitignored):
  content-local/audio/catalog/acb_streams.jsonl  — one record per stream
  content-local/audio/catalog/acb_summary.json   — rollup statistics

Usage:
  python3 -m tools.audio.acb_inventory [--workers 8] [--limit N]
"""

import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", "..", "content-local",
    "extracted", "elvlin", "39"))
OUT_DIR = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", "..", "content-local",
    "audio", "catalog"))

DEFAULT_CLI = "/tmp/vgmstream/cli/vgmstream-cli"


def find_cli():
    env = os.environ.get("FFBE_VGMSTREAM_CLI", "")
    if env and os.path.exists(env):
        return env
    for cand in (DEFAULT_CLI, "vgmstream-cli"):
        if os.path.exists(cand):
            return cand
    return None


def sha256_file(path, _bufsize=1 << 20):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            b = fh.read(_bufsize)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def vgm_info(cli, path, subsong=None):
    cmd = [cli, "-I"]
    if subsong is not None:
        cmd += ["-s", str(subsong)]
    cmd.append(path)
    try:
        out = subprocess.run(cmd, capture_output=True, text=True,
                             timeout=120)
    except subprocess.TimeoutExpired:
        return {"error": "timeout"}
    line = out.stdout.strip().splitlines()
    if not line:
        return {"error": (out.stderr or "no output")[:200]}
    try:
        return json.loads(line[-1])
    except json.JSONDecodeError:
        return {"error": f"bad json: {line[-1][:120]}"}


def acb_category(rel_path, fname):
    parts = rel_path.lower().split(os.sep)
    if "sound/bgm" in "/".join(parts) or fname.lower().startswith("bgm"):
        return "bgm"
    if "sound/se" in "/".join(parts) or fname.lower().startswith("se"):
        return "sfx"
    return "unknown"


def scan_acb(cli, path, root=ROOT):
    """Return (acb_record, [stream_records])."""
    rel = os.path.relpath(path, root)
    fname = os.path.basename(path)
    rec = {
        "file": rel,
        "name": os.path.splitext(fname)[0],
        "size": os.path.getsize(path),
        "sha256": sha256_file(path),
        "category_hint": acb_category(rel, fname),
    }
    first = vgm_info(cli, path)
    if "error" in first:
        rec["error"] = first["error"]
        return rec, []
    total = (first.get("streamInfo") or {}).get("total", 0)
    streams = []
    seen = set()
    # -s is 1-based; subsong 0 aliases subsong 1 (verified) -> skip 0
    lo, hi = (1, max(total, 1))
    for s in range(lo, hi + 1):
        info = first if s == 1 and total <= 1 else vgm_info(cli, path, s)
        if "error" in info:
            continue
        si = info.get("streamInfo") or {}
        idx = si.get("index", s)
        if idx in seen:
            continue
        seen.add(idx)
        li = info.get("loopingInfo") or {}
        streams.append({
            "acb": rel,
            "acb_sha256": rec["sha256"],
            "subsong": s,
            "stream_index": idx,
            "stream_name": si.get("name") or "",
            "codec": info.get("encoding"),
            "sample_rate": info.get("sampleRate"),
            "channels": info.get("channels"),
            "layout": info.get("layout"),
            "bitrate": info.get("bitrate"),
            "duration_s": round(
                (info.get("numberOfSamples") or 0)
                / float(info.get("sampleRate") or 44100), 3),
            "num_samples": info.get("numberOfSamples"),
            "play_samples": info.get("playSamples"),
            "loop_start_sample": li.get("start"),
            "loop_end_sample": li.get("end"),
            "metadata_source": info.get("metadataSource"),
        })
    rec["stream_count"] = len(streams)
    return rec, streams


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--root", default=ROOT)
    ap.add_argument("--out-dir", default=OUT_DIR)
    args = ap.parse_args(argv)

    cli = find_cli()
    if not cli:
        print("vgmstream-cli not found; set FFBE_VGMSTREAM_CLI",
              file=sys.stderr)
        return 2

    acbs = []
    for dirpath, _dirs, files in os.walk(args.root):
        for fn in files:
            if fn.lower().endswith(".acb"):
                acbs.append(os.path.join(dirpath, fn))
    acbs.sort()
    if args.limit:
        acbs = acbs[:args.limit]
    print(f"{len(acbs)} ACB files, cli={cli}, workers={args.workers}",
          flush=True)

    os.makedirs(args.out_dir, exist_ok=True)
    streams_path = os.path.join(args.out_dir, "acb_streams.jsonl")
    summary_path = os.path.join(args.out_dir, "acb_summary.json")

    n_streams = 0
    n_err = 0
    done = 0
    with open(streams_path, "w", encoding="utf-8") as out, \
            cf.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = {ex.submit(scan_acb, cli, p, args.root): p for p in acbs}
        for fut in cf.as_completed(futs):
            rec, streams = fut.result()
            done += 1
            if "error" in rec:
                n_err += 1
                print(f"[{done}/{len(acbs)}] ERROR {rec['file']}: "
                      f"{rec['error']}", flush=True)
            else:
                for st in streams:
                    out.write(json.dumps(st, ensure_ascii=False) + "\n")
                n_streams += len(streams)
            if done % 25 == 0 or done == len(acbs):
                print(f"[{done}/{len(acbs)}] streams={n_streams} "
                      f"errors={n_err}", flush=True)
    out_summary = {
        "acb_files": len(acbs),
        "streams": n_streams,
        "acb_errors": n_err,
        "cli": cli,
    }
    with open(summary_path, "w", encoding="utf-8") as fh:
        json.dump(out_summary, fh, indent=1)
    print(json.dumps(out_summary))
    return 0


if __name__ == "__main__":
    sys.exit(main())
