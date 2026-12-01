#!/usr/bin/env bash
# sync-runtime.sh <project-dir>
# Links/copies a game project into editor/runtime so sri_runtime.exe runs it.
# - content/ is linked via directory junction (single source of truth, no copying)
# - the .sriproject file is copied as game.sriproject
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME="$ROOT/editor/runtime"

PROJECT_DIR="${1:?usage: sync-runtime.sh <project-dir>}"
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"

PROJECT_FILE="$(ls "$PROJECT_DIR"/*.sriproject | head -1)"
if [ -z "$PROJECT_FILE" ]; then
    echo "error: no .sriproject in $PROJECT_DIR" >&2
    exit 1
fi

W_LINK="$(cygpath -w "$RUNTIME/content")"
W_TARGET="$(cygpath -w "$PROJECT_DIR/content")"

# Drop the old junction without touching its target (rmdir is reparse-point safe).
if [ -d "$RUNTIME/content" ]; then
    cmd //c rmdir "$W_LINK" >/dev/null 2>&1 || rm -rf "$RUNTIME/content"
fi

powershell -NoProfile -Command "New-Item -ItemType Junction -Path '$W_LINK' -Target '$W_TARGET' | Out-Null" 
cp "$PROJECT_FILE" "$RUNTIME/game.sriproject"
echo "synced: $(basename "$PROJECT_FILE") -> runtime (content junctioned)"
# test harness для автономных прогонов (не входит в шипped-билд)
cp tools/test_input.lua editor/runtime/content/test_input.lua 2>/dev/null || true
