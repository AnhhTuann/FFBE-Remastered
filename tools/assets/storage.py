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


def data_root(create: bool = False) -> str:
    """Resolve the FFBE *data* root (archives/extracted/normalized/...).

    Resolution order:
      1. FFBE_DATA_ROOT env var
      2. <repo>/cache_config.json {"data_root": "...", "data_uuid": "..."}
      3. default: <repo>/content-local

    When the resolved root lives on a removable volume, the volume must be
    mounted AND (when ``data_uuid`` is configured) match the expected
    filesystem UUID — otherwise DataRootUnavailable is raised. We never
    silently fall back to writing large datasets onto the root filesystem.
    """
    root = os.environ.get("FFBE_DATA_ROOT")
    uuid = None
    if not root and os.path.isfile(CONFIG_PATH):
        try:
            cfg = json.load(open(CONFIG_PATH))
            root = str(cfg.get("data_root", "")) or None
            uuid = cfg.get("data_uuid") or None
        except (OSError, json.JSONDecodeError):
            root = None
            uuid = None
    if not root:
        root = DEFAULT_ROOT
    root = os.path.abspath(os.path.expanduser(root))
    vol = _external_volume_root(root)
    if vol:
        _verify_external_volume(vol, uuid)
    if create:
        ensure_writable(root)
    return root


def data_dir(*parts: str, create: bool = False) -> str:
    """Verified path under the data root, e.g. data_dir("archives").

    If ``parts`` resolves through a symlink (post-migration layout where
    ``content-local/archives`` links to the external data root), the
    *resolved* path is returned so callers always use the verified real
    location rather than the link path.
    """
    path = os.path.join(data_root(create=create), *parts)
    real = os.path.realpath(path)
    if real != path and _external_volume_root(real):
        _verify_external_volume(_external_volume_root(real))
        return real
    return path


def _verify_external_volume(vol: str, expected_uuid: str = None) -> None:
    """Fail closed unless ``vol`` is a mounted removable volume, and —
    when ``expected_uuid`` is given — the mounted filesystem UUID matches.
    """
    if not os.path.ismount(vol):
        raise CacheUnavailable(
            f"external data volume not mounted: {vol} "
            f"(refusing to fall back to internal storage)")
    if expected_uuid:
        actual = _volume_uuid(vol)
        if actual != expected_uuid:
            raise CacheUnavailable(
                f"external volume UUID mismatch at {vol}: "
                f"expected {expected_uuid}, found {actual}")


def _volume_uuid(path: str):
    """Filesystem UUID of the mounted filesystem containing ``path``.

    Uses findmnt (util-linux). Returns None when it cannot be determined —
    callers that require a UUID check treat None as a mismatch.
    """
    import subprocess
    try:
        out = subprocess.run(
            ["findmnt", "-n", "-o", "UUID", "--target", path],
            capture_output=True, text=True, timeout=10)
        val = out.stdout.strip().splitlines()
        return val[-1].strip() if val else None
    except (OSError, subprocess.SubprocessError):
        return None


def verify_data_layout() -> dict:
    """Enforce the migrated data layout before large dataset writes.

    When ``data_root`` is configured to an external (removable) volume,
    ``<repo>/content-local/archives`` and ``.../extracted`` MUST be symlinks
    resolving inside that mounted, UUID-verified volume. Anything else —
    missing links, real directories on the internal SSD, wrong mount,
    unmounted volume — raises CacheUnavailable so tools fail closed instead
    of silently recreating ~40 GB of datasets on the root filesystem.

    Returns a small report dict when the layout is valid (or when no
    external data_root is configured — legacy internal mode).
    """
    root = data_root()  # verifies mount+UUID when external
    cl = DEFAULT_ROOT
    vol = _external_volume_root(root)
    report = {"data_root": root, "external": bool(vol), "links": {}}
    if not vol:
        return report  # internal/legacy mode: nothing to enforce
    for name in ("archives", "extracted"):
        link = os.path.join(cl, name)
        if not os.path.islink(link):
            raise CacheUnavailable(
                f"data layout violation: {link} is not a symlink to the "
                f"external data root {root} (refusing internal fallback)")
        real = os.path.realpath(link)
        expected = os.path.join(root, name)
        if os.path.normpath(real) != os.path.normpath(expected):
            raise CacheUnavailable(
                f"data layout violation: {link} -> {real}, "
                f"expected {expected}")
        if not os.path.isdir(real):
            raise CacheUnavailable(
                f"external data dir missing: {real} "
                f"(volume {vol} mounted but dataset absent)")
        report["links"][name] = real
    return report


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
