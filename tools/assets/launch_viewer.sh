#!/usr/bin/env bash
# Launch the FFBE Remastered developer Asset Viewer (V2.08/V2.11).
# Usage: tools/assets/launch_viewer.sh [godot args...]
#   e.g. tools/assets/launch_viewer.sh --res=1920x1080
# Cache root: FFBE_CACHE_ROOT env, cache_config.json, or
#   python3 -m tools.assets.storage set "/run/media/tuan/New Volume/FFBE-Remastered-Cache"
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VIEWER_DIR="$(python3 -m tools.assets.storage viewer-dir 2>/dev/null || echo "$ROOT/content-local/viewer")"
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
