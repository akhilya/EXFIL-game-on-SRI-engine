#!/usr/bin/env bash
# sri.sh — autonomous test-loop orchestrator for the SRI runtime.
#
#   sri.sh sync <project-dir>   link project into editor/runtime
#   sri.sh start                start sri_runtime in background (logs to editor/runtime/run.log)
#   sri.sh stop                 kill all sri_runtime instances
#   sri.sh capture <out.png>    screenshot the runtime window
#   sri.sh log [lines]          tail of the runtime log
#   sri.sh test <project-dir> [--secs N] [--shot out.png]
#                               stop, sync, start, wait N, capture, stop, print log tail
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME="$ROOT/editor/runtime"
RUNLOG="$RUNTIME/run.log"

cmd="${1:?usage: sri.sh <sync|start|stop|capture|log|test> ...}"
shift || true

case "$cmd" in
sync)
    bash "$ROOT/tools/sync-runtime.sh" "$@"
    ;;
start)
    mkdir -p "$RUNTIME"
    ( cd "$RUNTIME" && ./sri_runtime.exe > run.log 2>&1 & ) 
    echo "runtime started"
    ;;
stop)
    powershell -NoProfile -Command "Get-Process sri_runtime -ErrorAction SilentlyContinue | Stop-Process -Force" >/dev/null 2>&1 || true
    echo "runtime stopped"
    ;;
capture)
    out="${1:?usage: sri.sh capture <out.png>}"
    ( cd "$ROOT" && powershell -NoProfile -ExecutionPolicy Bypass -File tools/capture.ps1 -Out "$out" )
    ;;
log)
    n="${1:-60}"
    tail -n "$n" "$RUNLOG" 2>/dev/null || echo "(no log yet)"
    ;;
test)
    project="${1:?usage: sri.sh test <project-dir> [--secs N] [--shot out.png]}"
    shift
    secs=8; shot=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --secs) secs="$2"; shift 2;;
            --shot) shot="$2"; shift 2;;
            *) echo "unknown arg: $1" >&2; exit 1;;
        esac
    done
    bash "$ROOT/tools/sri.sh" stop >/dev/null
    bash "$ROOT/tools/sri.sh" sync "$project"
    bash "$ROOT/tools/sri.sh" start >/dev/null
    sleep "$secs"
    if [ -n "$shot" ]; then
        bash "$ROOT/tools/sri.sh" capture "$shot" || true
    fi
    bash "$ROOT/tools/sri.sh" stop >/dev/null
    echo "--- log tail ---"
    tail -n 80 "$RUNLOG" 2>/dev/null || echo "(no log)"
    ;;
*)
    echo "unknown command: $cmd" >&2
    exit 1
    ;;
esac
