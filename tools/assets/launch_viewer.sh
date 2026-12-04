#!/usr/bin/env bash
# Launch the FFBE Remastered developer Asset Viewer (V2.08/V2.11/V2.11.1).
# Usage: tools/assets/launch_viewer.sh [godot args...]
#   e.g. tools/assets/launch_viewer.sh --res=1920x1080
# Cache root: FFBE_CACHE_ROOT env, cache_config.json, or
#   python3 -m tools.assets.storage set "/run/media/tuan/New Volume/FFBE-Remastered-Cache"
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# Resolve the viewer dir through the single storage authority. If an
# external cache was explicitly configured (env or cache_config.json)
# but cannot be resolved, warn loudly — never silently redirect writes
# to the root filesystem. The bake worker re-validates writability and
# mount state before writing anyway.
if VIEWER_DIR="$(python3 -m tools.assets.storage viewer-dir 2>/tmp/ffbe_storage_err)"; then
    :
else
    if [ -n "${FFBE_CACHE_ROOT:-}" ] || [ -n "${FFBE_VIEWER_DIR:-}" ] || \
       [ -f "$ROOT/tools/assets/cache_config.json" ] || \
       [ -f "$ROOT/cache_config.json" ]; then
        echo "WARNING: configured cache storage unavailable:" >&2
        cat /tmp/ffbe_storage_err >&2 || true
        echo "Falling back to $ROOT/content-local/viewer (read-only safe;" >&2
        echo "bake writes will be refused if the configured volume is" >&2
        echo "missing). Fix with: python3 -m tools.assets.storage info" >&2
    fi
    VIEWER_DIR="$ROOT/content-local/viewer"
fi
CONF="$ROOT/game/dev/asset_viewer/config.json"

mkdir -p "$VIEWER_DIR"
if [ ! -f "$VIEWER_DIR/manifest.json" ]; then
    echo "manifest.json missing — building…" >&2
    (cd "$ROOT" && python3 -m tools.assets.build_viewer manifest)
fi

python3 - "$CONF" "$VIEWER_DIR" <<'PY'
import json, sys
conf, root = sys.argv[1], sys.argv[2]
with open(conf, "w") as fh:
    json.dump({"content_root": root}, fh)
PY

GODOT="${GODOT:-godot}"
exec "$GODOT" --path "$ROOT/game" "res://dev/asset_viewer/asset_viewer.tscn" "$@"
