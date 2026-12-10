#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

GODOT="${GODOT_BIN:-}"
if [ -z "$GODOT" ]; then
  for c in \
    "$(command -v godot 2>/dev/null || true)" \
    "$(command -v godot4 2>/dev/null || true)" \
    "$HOME/Desktop/项目与代码/Godot/Godot_v4.6.2-stable_win64_console.exe" \
    "/c/Program Files/Godot/Godot_v4.6.2-stable_win64_console.exe"; do
    if [ -n "$c" ] && [ -x "$c" ]; then GODOT="$c"; break; fi
  done
fi
if [ -z "$GODOT" ]; then
  echo "Godot not found. Set GODOT_BIN to Godot_v4.6.2-stable_win64_console.exe" >&2
  exit 1
fi

if [ "$#" -eq 0 ]; then
  set -- --games 1000 --out res://ai/rl/runs/auto
fi

echo "[RL] Godot: $GODOT"
exec "$GODOT" --headless -s res://ai/rl/train_headless.gd -- "$@"
