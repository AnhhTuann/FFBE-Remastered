"""Shared cache/storage configuration for FFBE asset tooling (V2.11).

Single authority for where regenerable derived data (viewer manifests,
baked strips, animation caches) lives. Resolution order:

  1. FFBE_CACHE_ROOT env var
  2. FFBE_VIEWER_DIR env var (V2.08 compat -> <root>/viewer)
  3. <repo>/cache_config.json {"cache_root": "..."}
  4. default: <repo>/content-local/viewer

If a configured root is on a removable/secondary volume that is missing
or read-only, callers get CacheUnavailable — never silently fall back to
filling the root filesystem for large writes.
"""

from __future__ import annotations

import json
import os
import shutil
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
DEFAULT_ROOT = os.path.join(REPO, "content-local")
CONFIG_PATH = os.path.join(REPO, "cache_config.json")


class CacheUnavailable(RuntimeError):
    """Configured cache location is missing or not writable."""


def cache_root(create: bool = False) -> str:
    """Resolve the configured cache root (no writes unless create)."""
    root = os.environ.get("FFBE_CACHE_ROOT")
    if not root:
        vdir = os.environ.get("FFBE_VIEWER_DIR")
        if vdir:
            root = vdir
    if not root and os.path.isfile(CONFIG_PATH):
        try:
            cfg = json.load(open(CONFIG_PATH))
            root = str(cfg.get("cache_root", "")) or None
        except (OSError, json.JSONDecodeError):
            root = None
    if not root:
        root = DEFAULT_ROOT
    root = os.path.abspath(os.path.expanduser(root))
    if create:
        ensure_writable(root)
    return root


def viewer_dir(create: bool = False) -> str:
    """Viewer output dir = <cache_root>/viewer (FFBE_VIEWER_DIR compat:
    if it points at a dir already containing manifest.json, use it
    directly)."""
    vdir = os.environ.get("FFBE_VIEWER_DIR")
    if vdir and not os.environ.get("FFBE_CACHE_ROOT"):
        vdir = os.path.abspath(os.path.expanduser(vdir))
        if os.path.isfile(os.path.join(vdir, "manifest.json")):
            return vdir
        return os.path.join(vdir, "viewer")
    return os.path.join(cache_root(create), "viewer")


def _external_volume_root(path: str):
    """Return the removable-volume root for /media|/run/media paths.

    ``/run/media/<user>/<vol>/…`` -> ``/run/media/<user>/<vol>``
    ``/media/<vol>/…``             -> ``/media/<vol>``
    Returns None for ordinary filesystem paths.
    """
    parts = os.path.abspath(path).split(os.sep)
    if len(parts) > 4 and parts[1] == "run" and parts[2] == "media":
        return os.sep + os.path.join(*parts[1:5])
    if len(parts) > 3 and parts[1] == "media":
        return os.sep + os.path.join(*parts[1:3])
    return None


def ensure_writable(root: str) -> None:
    """Raise CacheUnavailable if root cannot accept writes.

    For removable-volume paths the volume must actually be mounted —
    writability of a stale directory under /run/media is not proof the
    intended filesystem is present, and we must never create directories
    on the root filesystem in its place.
    """
    vol = _external_volume_root(root)
    if vol and not os.path.ismount(vol):
        raise CacheUnavailable(
            f"external volume not mounted: {vol} "
            f"(refusing to create cache dirs on root filesystem)")
    probe = os.path.join(root, ".write_probe")
    try:
        os.makedirs(root, exist_ok=True)
        with open(probe, "w") as fh:
            fh.write("ok")
        os.remove(probe)
    except OSError as exc:
        raise CacheUnavailable(
            f"cache root not writable: {root} ({exc})") from exc


def status() -> dict:
    """Inspection report for `python3 -m tools.assets.storage info`."""
    root = cache_root()
    usage = shutil.disk_usage(root) if os.path.exists(root) else None
    vol = _external_volume_root(root)
    return {
        "cache_root": root,
        "viewer_dir": viewer_dir(),
        "external_volume": vol,
        "external_mounted": (os.path.ismount(vol) if vol else None),
        "config_file": CONFIG_PATH if os.path.isfile(CONFIG_PATH)
        else None,
        "env": {"FFBE_CACHE_ROOT": os.environ.get("FFBE_CACHE_ROOT"),
                "FFBE_VIEWER_DIR": os.environ.get("FFBE_VIEWER_DIR")},
        "exists": os.path.isdir(root),
        "writable": _writable(root),
        "free_bytes": usage.free if usage else None,
        "total_bytes": usage.total if usage else None,
    }


def _writable(path: str) -> bool:
    try:
        probe = os.path.join(path, ".wp")
        os.makedirs(path, exist_ok=True)
        open(probe, "w").close()
        os.remove(probe)
        return True
    except OSError:
        return False


def main(argv=None) -> int:
    argv = argv if argv is not None else sys.argv[1:]
    cmd = argv[0] if argv else "info"
    if cmd == "info":
        print(json.dumps(status(), indent=2))
        return 0
    if cmd == "viewer-dir":
        print(viewer_dir())
        return 0
    if cmd == "set" and len(argv) >= 2:
        path = os.path.abspath(os.path.expanduser(argv[1]))
        try:
            ensure_writable(path)
        except CacheUnavailable as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 2
        with open(CONFIG_PATH, "w") as fh:
            json.dump({"cache_root": path}, fh, indent=1)
        print(f"cache_root set to {path}")
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
