#!/usr/bin/env bash
# record_demo.sh — window-only gameplay capture for FFBE Remastered.
#
# Usage:
#   tools/qa/record_demo.sh <out.mp4> <duration_s> [extra godot args...]
#
# Env:
#   SCENARIO  absolute path to ffbe-battle-scenario/1 JSON
#   GODOT_ARGS extra args appended after -- (e.g. "--battle-auto")
#   LOAD_WAIT  seconds to wait for battle assets before recording
#              (default 75)
#
# Records ONLY the game window (x11grab -window_id) + game audio
# (PulseAudio monitor of the default sink). No desktop, no other
# apps, no microphone. Output: H.264 1920x1080@30 + AAC.
set -u
OUT="$1"; DUR="$2"; shift 2
LOAD_WAIT="${LOAD_WAIT:-75}"
SCENARIO="${SCENARIO:-}"
EXTRA="${GODOT_ARGS:-}"
CACHE="${FFBE_CACHE_ROOT:-/run/media/tuan/New Volume/FFBE-Remastered-Cache}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SINK_MON="$(pactl get-default-sink).monitor"

# stop any stale game/recorders
pkill -f "godot --path $ROOT/game" 2>/dev/null
sleep 1

ARGS=(--v2-screen=battle --v2-fs)
[ -n "$SCENARIO" ] && ARGS+=(--battle-scenario="$SCENARIO")
[ -n "$EXTRA" ] && read -ra EXTRA_ARR <<< "$EXTRA" && ARGS+=("${EXTRA_ARR[@]}")

FFBE_CACHE_ROOT="$CACHE" setsid nohup \
  godot --path "$ROOT/game" -- "${ARGS[@]}" \
  > /tmp/ffbe_rec_game.log 2>&1 < /dev/null &
GPID=$!
echo "game pid=$GPID args=${ARGS[*]}"

# wait for OUR game window — match by pid so stale instances from
# earlier runs can't be captured by mistake
WID=""
for i in $(seq 1 90); do
  for w in $(xdotool search --name "FFBE Remastered" 2>/dev/null); do
    if [ "$(xdotool getwindowpid "$w" 2>/dev/null)" = "$GPID" ]; then
      WID=$w; break
    fi
  done
  [ -n "$WID" ] && break
  sleep 1
done
if [ -z "$WID" ]; then echo "ERROR: game window never appeared"; exit 1; fi
echo "window id=$WID after ${i}s"

# wait for battle assets to finish loading
sleep "$LOAD_WAIT"
[ -d /proc/$GPID ] || { echo "ERROR: game exited during load"; exit 1; }

echo "recording ${DUR}s -> $OUT"
ffmpeg -y -hide_banner -loglevel warning \
  -f x11grab -framerate 30 -window_id "$WID" -i :0.0 \
  -f pulse -i "$SINK_MON" \
  -c:v libx264 -preset medium -crf 23 -pix_fmt yuv420p \
  -c:a aac -b:a 160k -t "$DUR" "$OUT"
RC=$?
echo "ffmpeg rc=$RC"
# leave game running state to caller; kill it to be safe
kill "$GPID" 2>/dev/null
exit $RC
