"""Full generated-cache integrity audit (V2.11.1d §7).

Walks every baked animation clip under the viewer cache and validates:

  - animation JSON parses and declares a supported strip format
    (ffbe-strip-1 / ffbe-strip-2)
  - every referenced page PNG exists, opens and reports valid dimensions
  - strip_sha256 matches the recorded output digest (recomputed)
  - frame count / delays / page indices / frame rects are consistent
  - pivot + canvas + union metadata present and sane
  - recorded source hashes (cgg/cgs/sheets) match the source files
    (sheet digests are cached per subject+variant — sheets are shared
    across that variant's animations)
  - on-disk path agrees with manifest subject/variant/anim identity

Writes a machine-readable JSON report (default
<viewer>/cache_audit.json). Read-only: never modifies cache files.

Usage:
  python3 -m tools.assets.cache_audit [--report PATH] [--no-source-hashes]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys

from PIL import Image

from tools.assets import cgg as cggmod
from tools.assets import build_viewer as bv
from tools.assets import storage as _storage

Image.MAX_IMAGE_PIXELS = None  # audit must read real sprite strips


def _viewer_dir():
    return _storage.viewer_dir()


def _sha256(path):
    return cggmod.sha256_file(path)


def _check_png(path, errors, ctx):
    """PNG exists, decodes header, positive dimensions. Returns size."""
    if not os.path.isfile(path):
        errors.append(f"{ctx}: missing page {os.path.basename(path)}")
        return None
    try:
        with Image.open(path) as im:
            im.verify()
        with Image.open(path) as im:
            w, h = im.size
    except Exception as exc:
        errors.append(f"{ctx}: undecodable PNG "
                      f"{os.path.basename(path)}: {exc}")
        return None
    if w <= 0 or h <= 0:
        errors.append(f"{ctx}: invalid PNG dimensions {w}x{h}")
        return None
    return (w, h)


def _sheet_digest(subject, variant, sheets_rel_cache):
    """Combined sheet hash identical to bake_anim's construction."""
    vkey = (subject["key"], variant or "main")
    if vkey in sheets_rel_cache:
        return sheets_rel_cache[vkey]
    rel = bv.subjmod.sheet_paths(subject, variant)
    h = hashlib.sha256()
    for pid in sorted(rel):
        h.update(str(pid).encode())
        h.update(_sha256(rel[pid]).encode())
    sheets_rel_cache[vkey] = h.hexdigest()
    return h.hexdigest()


def audit_clip(json_path, baked_dir, anim, variant, subject=None,
               sheets_cache=None, check_sources=True):
    """Validate one baked clip. Returns (status, errors, meta)."""
    errors = []
    ctx = f"{os.path.basename(baked_dir)}/{variant}/{anim}"
    try:
        with open(json_path, encoding="utf-8") as fh:
            meta = json.load(fh)
    except (OSError, json.JSONDecodeError) as exc:
        return "invalid", [f"{ctx}: JSON parse failed: {exc}"], None
    fmt = str(meta.get("format", ""))
    if fmt not in ("ffbe-strip-1", "ffbe-strip-2"):
        return "invalid", [f"{ctx}: unsupported format {fmt!r}"], meta
    frames = meta.get("frames") or []
    fc = meta.get("frame_count")
    if fc is not None and fc != len(frames):
        errors.append(f"{ctx}: frame_count {fc} != {len(frames)} frames")
    if not frames:
        errors.append(f"{ctx}: no frames in metadata")
    is_strip2 = fmt == "ffbe-strip-2"
    # page files
    if is_strip2:
        pages = meta.get("page_files") or []
        if not pages:
            errors.append(f"{ctx}: strip-2 without page_files")
            pages = []
    else:
        # strip-1: single <anim>.png, strip_sha256 is the DIRECT file
        # digest (legacy schema — see _cache_fragment)
        pp = os.path.join(baked_dir, f"{anim}.png")
        pages = [os.path.basename(pp)] if os.path.isfile(pp) else []
        if not pages:
            errors.append(f"{ctx}: strip-1 missing {anim}.png")
    sizes = {}
    for pf in pages:
        sz = _check_png(os.path.join(baked_dir, pf), errors, ctx)
        if sz:
            sizes[pf] = sz
    # strip digest — scheme differs per format
    expect = str(meta.get("strip_sha256", ""))
    if expect:
        if is_strip2:
            h = hashlib.sha256()
            ok = True
            for pf in pages:
                p = os.path.join(baked_dir, pf)
                if not os.path.isfile(p):
                    ok = False
                    break
                h.update(_sha256(p).encode())
            if ok and h.hexdigest() != expect:
                errors.append(f"{ctx}: strip_sha256 mismatch")
        elif pages and os.path.isfile(os.path.join(baked_dir, pages[0])):
            if _sha256(os.path.join(baked_dir, pages[0])) != expect:
                errors.append(f"{ctx}: strip_sha256 mismatch")
    # frame-level consistency
    max_page = len(pages) - 1
    for i, fr in enumerate(frames):
        d = fr.get("delay")
        if not isinstance(d, int) or d <= 0:
            errors.append(f"{ctx}: frame {i} bad delay {d!r}")
        pg = fr.get("page")
        if is_strip2 and (not isinstance(pg, int)
                          or pg < 0 or pg > max_page):
            errors.append(f"{ctx}: frame {i} bad page {pg!r}")
        base_keys = ("x", "y", "w", "h")
        for k in base_keys:
            if k not in fr:
                errors.append(f"{ctx}: frame {i} missing {k}")
                break
        else:
            w, h = fr.get("w", 0), fr.get("h", 0)
            if is_strip2:
                need = ("pivot_x", "pivot_y")
                for k in need:
                    if k not in fr:
                        errors.append(f"{ctx}: frame {i} missing {k}")
                        break
                pgname = pages[pg] if isinstance(pg, int) and \
                    0 <= pg < len(pages) else None
                psz = sizes.get(pgname) if pgname else None
                if psz and (fr.get("x", 0) + w > psz[0] or
                            fr.get("y", 0) + h > psz[1]):
                    errors.append(
                        f"{ctx}: frame {i} rect outside page {pgname}")
            elif pages:
                psz = sizes.get(pages[0])
                if psz and (fr.get("x", 0) + w > psz[0] or
                            fr.get("y", 0) + h > psz[1]):
                    errors.append(
                        f"{ctx}: frame {i} rect outside strip PNG")
    # required metadata (strip-2 extras only apply to strip-2)
    for k in ("fps", "total_duration"):
        if k not in meta:
            errors.append(f"{ctx}: missing metadata {k}")
    if is_strip2:
        for k in ("pivot", "canvas", "union_bounds", "algo_version"):
            if k not in meta:
                errors.append(f"{ctx}: missing metadata {k}")
    # source hash verification (opt-in; sheets digest + discovered
    # anim info cached per subject+variant — shared across anims)
    if check_sources and subject is not None and sheets_cache is not None:
        try:
            vkey = (subject["key"], variant or "main")
            if vkey not in sheets_cache.setdefault("__info__", {}):
                sheets_cache["__info__"][vkey] = bv.discover_anims(
                    subject, None if variant == "main" else variant)
            info = sheets_cache["__info__"][vkey].get(anim) or {}
            for mkey, pkey in (("source_sha256_cgg", "cgg"),
                               ("source_sha256_cgs", "cgs")):
                rec = meta.get(mkey)
                src = info.get(pkey)
                if rec and src and os.path.isfile(src) and \
                        _sha256(src) != rec:
                    errors.append(f"{ctx}: {pkey} source hash mismatch")
            rec_sh = meta.get("source_sha256_sheets")
            if rec_sh:
                cur = _sheet_digest(subject,
                                    None if variant == "main" else variant,
                                    sheets_cache)
                if cur != rec_sh:
                    errors.append(f"{ctx}: sheets source hash mismatch")
        except Exception as exc:
            errors.append(f"{ctx}: source check error: {exc}")
    if errors:
        return "invalid", errors, meta
    return "valid", [], meta


def iter_clips(baked_root):
    """Yield (json_path, baked_dir, anim, variant, safe_subject_key)."""
    for dirpath, _dirs, files in os.walk(baked_root):
        for fn in files:
            if not fn.endswith(".json"):
                continue
            jp = os.path.join(dirpath, fn)
            anim = fn[:-5]
            # strip page jsons are per-anim only; page_files are PNGs
            variant = os.path.basename(dirpath)
            safe_subj = os.path.basename(os.path.dirname(dirpath))
            yield jp, dirpath, anim, variant, safe_subj


def main(argv=None):
    ap = argparse.ArgumentParser(prog="cache_audit")
    ap.add_argument("--report", default="")
    ap.add_argument("--no-source-hashes", action="store_true")
    ap.add_argument("--viewer-dir", default="")
    args = ap.parse_args(argv)

    vd = args.viewer_dir or _viewer_dir()
    baked = os.path.join(vd, "baked")
    out = args.report or os.path.join(vd, "cache_audit.json")

    # manifest for identity cross-check
    manifest = {}
    mp = os.path.join(vd, "manifest.json")
    msubjects = {}
    if os.path.isfile(mp):
        with open(mp, encoding="utf-8") as fh:
            mdata = json.load(fh)
        for s in mdata.get("subjects", []):
            msubjects[s["key"]] = s

    # subject lookup for source-hash checks: map safe key -> subject
    subject_by_safe = {}
    if not args.no_source_hashes:
        for s in bv.all_subjects():
            subject_by_safe[bv._safe_key(s["key"])] = s

    sheets_cache = {"__info__": {}}
    safe_to_key = {bv._safe_key(k): k for k in msubjects}
    stats = {"inspected": 0, "valid": 0, "invalid": 0,
             "manifest_mismatch": 0}
    invalid = []
    t0 = __import__("time").time()
    for jp, bdir, anim, variant, safe_subj in iter_clips(baked):
        stats["inspected"] += 1
        subject = subject_by_safe.get(safe_subj)
        status, errors, _meta = audit_clip(
            jp, bdir, anim, variant, subject=subject,
            sheets_cache=sheets_cache,
            check_sources=not args.no_source_hashes)
        # manifest consistency: clip must be reported baked under the
        # same variant:anim key
        real_key = safe_to_key.get(safe_subj)
        if real_key is not None:
            frag = (msubjects[real_key].get("anims") or {}).get(
                f"{variant}:{anim}") or {}
            if frag.get("status") != "baked":
                errors.append(
                    f"manifest reports {variant}:{anim} as "
                    f"{frag.get('status')!r}, disk has clip")
                stats["manifest_mismatch"] += 1
        if status == "valid" and errors:
            status = "invalid"
        if status == "valid":
            stats["valid"] += 1
        else:
            stats["invalid"] += 1
            invalid.append({"clip": os.path.relpath(jp, vd),
                            "subject": real_key or safe_subj,
                            "variant": variant, "anim": anim,
                            "errors": errors[:8]})
        if stats["inspected"] % 5000 == 0:
            print(f"  ... {stats['inspected']} inspected",
                  file=sys.stderr)
    stats["elapsed_sec"] = round(__import__("time").time() - t0, 1)
    stats["viewer_dir"] = vd
    report = {"audit": "ffbe-cache-audit-1", "stats": stats,
              "invalid_count": len(invalid), "invalid": invalid[:500]}
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    tmp = out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False)
    os.replace(tmp, out)
    print(json.dumps({"audit": stats, "report": out}, indent=1))
    return 0 if stats["invalid"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
