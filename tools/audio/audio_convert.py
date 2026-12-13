#!/usr/bin/env python3
"""Decode FFBE ACB audio streams to derived OGG Vorbis files.

Pipeline per catalog stream (content-local/audio/catalog/acb_streams.jsonl):

  vgmstream-cli -s <subsong> -i -o <tmp.wav> <acb>
  -> decode WAV (PCM) once per stream (resumable work dir)
  -> sha256 the decoded WAV for cross-stream dedup
  -> valid CRI loop points -> ``<base>.intro.ogg`` + ``<base>.loop.ogg``
     otherwise a single ``<base>.ogg``
  -> ffmpeg libvorbis encode (q=5)

Output (external cache root via tools.assets.storage, gitignored):
  <cache_root>/audio/ogg/<acb_stem>/<stream>__s<subsong>[.part].ogg
  <cache_root>/audio/audio_files.jsonl — append-only file records
  <cache_root>/audio/dedup_index.jsonl — pcm_sha256 -> canonical file

Atomic writes (.tmp + rename); original ACB bytes never modified.
"""

import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import subprocess
import sys
import wave

REPO = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, REPO)
from tools.assets import storage  # noqa: E402

STREAMS_JSONL = os.path.join(
    REPO, "content-local", "audio", "catalog", "acb_streams.jsonl")
AUDIO_ROOT = "audio"
DEFAULT_CLI = "/tmp/vgmstream/cli/vgmstream-cli"


def find_cli():
    env = os.environ.get("FFBE_VGMSTREAM_CLI", "")
    if env and os.path.exists(env):
        return env
    for cand in (DEFAULT_CLI, "vgmstream-cli"):
        if os.path.exists(cand):
            return cand
    return None


def stream_base(st):
    acb_stem = os.path.splitext(os.path.basename(st["acb"]))[0]
    raw = st.get("stream_name") or \
        f"idx{st.get('stream_index', 0)}"
    safe = "".join(c if c.isalnum() or c in "._-" else "_"
                   for c in raw)
    # bound the filename: cue names can be pathological (e.g. Ver36_SE
    # subsong 240 carries a "; "-joined name list >200 chars) and would
    # exceed NAME_MAX once combined with the bank prefix
    if len(safe) > 96:
        import hashlib
        safe = safe[:80] + "_" + hashlib.sha256(
            raw.encode("utf-8")).hexdigest()[:12]
    return f"{acb_stem}/{safe}__s{st.get('subsong', 0)}"


def ffmpeg_to_ogg(wav_path, ogg_path):
    tmp = ogg_path + ".tmp"
    cmd = ["ffmpeg", "-hide_banner", "-v", "error", "-y",
           "-i", wav_path, "-c:a", "libvorbis", "-q:a", "5",
           "-f", "ogg", tmp]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=900)
    if r.returncode != 0 or not os.path.exists(tmp):
        raise RuntimeError(f"ffmpeg: {(r.stderr or '')[-200:]}")
    os.replace(tmp, ogg_path)


def slice_wav(src_wav, parts, out_dir, tag):
    """parts: [(name, start_sample|None, end_sample|None)] -> wav paths."""
    with wave.open(src_wav, "rb") as w:
        params = w.getparams()
        frames = w.readframes(w.getnframes())
    sw = params.sampwidth * params.nchannels
    n = params.nframes
    outs = {}
    for name, a, b in parts:
        if a is None:
            dst = os.path.join(out_dir, f"{tag}.{name}.wav")
            with wave.open(dst, "wb") as w:
                w.setparams(params)
                w.writeframes(frames)
            outs[name] = (dst, n / float(params.framerate))
            continue
        a = max(0, min(int(a), n))
        b = max(a, min(int(b), n))
        if b - a < 256:
            continue
        dst = os.path.join(out_dir, f"{tag}.{name}.wav")
        with wave.open(dst, "wb") as w:
            w.setparams(params)
            w.writeframes(frames[a * sw:b * sw])
        outs[name] = (dst, (b - a) / float(params.framerate))
    return outs


def probe_duration(path):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries",
             "format=duration", "-of", "csv=p=0", path],
            capture_output=True, text=True, timeout=60)
        return round(float(out.stdout.strip()), 3)
    except Exception:
        return None


def expected_parts(st):
    ls, le = st.get("loop_start_sample"), st.get("loop_end_sample")
    ns = st.get("num_samples") or 0
    if ls is not None and le is not None and 0 < ls < le <= ns and ns > 0:
        return [("intro", 0, ls), ("loop", ls, le)]
    return [("full", None, None)]


def convert_one(cli, st, audio_root, workdir, dedup, results):
    """Decode+encode one stream; append file records to results."""
    base = stream_base(st)
    acb_path = os.path.join(
        storage.data_dir("extracted", "elvlin", "39"), st["acb"])
    if not os.path.exists(acb_path):
        return [{"error": f"missing acb: {st['acb']}",
                 "acb": st["acb"], "subsong": st.get("subsong")}]

    wav_path = os.path.join(workdir, base.replace("/", "_") + ".wav")
    if not (os.path.exists(wav_path) and os.path.getsize(wav_path) > 44):
        os.makedirs(os.path.dirname(wav_path), exist_ok=True)
        tmp_wav = wav_path + ".tmp"
        r = subprocess.run(
            [cli, "-s", str(st["subsong"]), "-i", "-o", tmp_wav, acb_path],
            capture_output=True, text=True, timeout=900)
        if r.returncode != 0 or not os.path.exists(tmp_wav):
            return [{"error": "decode failed: "
                    + (r.stderr or r.stdout or "")[-200:],
                     "acb": st["acb"], "subsong": st.get("subsong")}]
        os.replace(tmp_wav, wav_path)

    h = hashlib.sha256()
    with open(wav_path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    pcm_sha = h.hexdigest()

    parts = expected_parts(st)
    tag = base.replace("/", "_")
    sliced = slice_wav(wav_path, parts, workdir, tag) \
        if parts[0][1] is not None else {"full": (wav_path, None)}

    recs = []
    for name, _a, _b in parts:
        if name not in sliced:
            continue
        src_wav, _dur = sliced[name]
        ogg_rel = f"ogg/{base}.{name}.ogg"
        ogg_path = os.path.join(audio_root, ogg_rel)
        dedup_key = f"{pcm_sha}:{name}"
        canon = dedup.get(dedup_key)
        if canon and os.path.exists(os.path.join(audio_root, canon)):
            recs.append({
                "acb": st["acb"], "subsong": st["subsong"],
                "stream_name": st.get("stream_name"),
                "stream_index": st.get("stream_index"),
                "codec": st.get("codec"),
                "sample_rate": st.get("sample_rate"),
                "channels": st.get("channels"),
                "category_hint": st.get("category_hint"),
                "part": name,
                "file": canon,
                "dedup_of": canon,
                "pcm_sha256": pcm_sha,
            })
            continue
        os.makedirs(os.path.dirname(ogg_path), exist_ok=True)
        if src_wav != wav_path:
            ffmpeg_to_ogg(src_wav, ogg_path)
            os.remove(src_wav)
        else:
            ffmpeg_to_ogg(wav_path, ogg_path)
        dedup[dedup_key] = ogg_rel
        recs.append({
            "acb": st["acb"], "subsong": st["subsong"],
            "stream_name": st.get("stream_name"),
            "stream_index": st.get("stream_index"),
            "codec": st.get("codec"),
            "sample_rate": st.get("sample_rate"),
            "channels": st.get("channels"),
            "category_hint": st.get("category_hint"),
            "part": name,
            "file": ogg_rel,
            "size": os.path.getsize(ogg_path),
            "duration_s": probe_duration(ogg_path),
            "pcm_sha256": pcm_sha,
            "loop_start_sample": st.get("loop_start_sample"),
            "loop_end_sample": st.get("loop_end_sample"),
            "num_samples": st.get("num_samples"),
            "sample_rate_src": st.get("sample_rate"),
        })
    # free the large intermediate wav; re-decode is cheap on resume
    try:
        os.remove(wav_path)
    except OSError:
        pass
    return recs


def load_jsonl(path):
    out = []
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                try:
                    out.append(json.loads(line))
                except json.JSONDecodeError:
                    continue
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--streams", default=STREAMS_JSONL)
    ap.add_argument("--filter", default="",
                    help="substring filter on stream json")
    args = ap.parse_args(argv)

    cli = find_cli()
    if not cli:
        print("vgmstream-cli not found", file=sys.stderr)
        return 2
    if not os.path.exists(args.streams):
        print(f"streams jsonl missing: {args.streams}", file=sys.stderr)
        return 2

    audio_root = os.path.join(storage.cache_root(create=True), AUDIO_ROOT)
    storage.ensure_writable(audio_root)
    workdir = os.path.join(audio_root, ".work")
    os.makedirs(workdir, exist_ok=True)
    index_path = os.path.join(audio_root, "audio_files.jsonl")
    dedup_path = os.path.join(audio_root, "dedup_index.jsonl")

    streams = []
    with open(args.streams, encoding="utf-8") as fh:
        for line in fh:
            st = json.loads(line)
            if args.filter and args.filter.lower() not in line.lower():
                continue
            streams.append(st)
    if args.limit:
        streams = streams[:args.limit]
    print(f"{len(streams)} streams -> {audio_root}", flush=True)

    # resume: skip streams whose expected outputs all exist
    prior = load_jsonl(index_path)
    have = {}
    for r in prior:
        have.setdefault((r.get("acb"), r.get("subsong")), set()) \
            .add(r.get("part"))
    dedup = {}
    for r in load_jsonl(dedup_path):
        if r.get("key") and r.get("file"):
            dedup[r["key"]] = r["file"]

    todo = []
    for st in streams:
        want = {n for n, _a, _b in expected_parts(st)}
        got = have.get((st["acb"], st["subsong"]), set())
        # intro/loop pair counts as complete only if both present
        if want <= got:
            continue
        todo.append(st)
    print(f"todo={len(todo)} (skipped {len(streams) - len(todo)})",
          flush=True)

    lock = __import__("threading").Lock()
    n_err = 0
    with open(index_path, "a", encoding="utf-8") as out, \
            open(dedup_path, "a", encoding="utf-8") as dout, \
            cf.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = [ex.submit(convert_one, cli, st, audio_root, workdir,
                          dedup, None) for st in todo]
        for i, fut in enumerate(cf.as_completed(futs), 1):
            try:
                recs = fut.result()
            except Exception as exc:  # noqa: BLE001
                recs = [{"error": str(exc)[:200]}]
            with lock:
                for r in recs:
                    if "error" in r:
                        n_err += 1
                        print(f"ERR {r.get('acb','?')}"
                              f"#{r.get('subsong','?')}: {r['error'][:160]}",
                              flush=True)
                    else:
                        out.write(json.dumps(r, ensure_ascii=False) + "\n")
                        if r.get("pcm_sha256") and not r.get("dedup_of"):
                            dout.write(json.dumps({
                                "key": f"{r['pcm_sha256']}:{r['part']}",
                                "file": r["file"]},
                                ensure_ascii=False) + "\n")
                out.flush()
                dout.flush()
            if i % 50 == 0 or i == len(todo):
                print(f"[{i}/{len(todo)}] errors={n_err}", flush=True)
    print(f"done. errors={n_err}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
