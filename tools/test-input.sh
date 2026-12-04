#!/bin/bash
# test-input.sh "<input script>" — запускает рантайм с retry при краше, шлёт ввод, возвращает лог POS
SCRIPT="$1"
DURATION="${2:-1500}"
for attempt in 1 2 3 4 5 6; do
  bash tools/sri.sh stop >/dev/null 2>&1
  (cd editor/runtime && ./sri_runtime.exe > run.log 2>&1 &)
  sleep 3
  if ! powershell -NoProfile -Command "Get-Process sri_runtime -ErrorAction SilentlyContinue" >/dev/null 2>&1; then
    echo "crash at boot (attempt $attempt)"; continue
  fi
  powershell -NoProfile -ExecutionPolicy Bypass -File tools/focus-input.ps1 -Script "$SCRIPT" >/dev/null 2>&1
  sleep 0.5
  if powershell -NoProfile -Command "Get-Process sri_runtime -ErrorAction SilentlyContinue" >/dev/null 2>&1; then
    echo "survived (attempt $attempt)"
    bash tools/sri.sh stop >/dev/null 2>&1
    grep -E "\[POS\]|capture|error" editor/runtime/run.log | head -12
    exit 0
  fi
  echo "crashed mid-run (attempt $attempt)"
done
echo "all attempts crashed"
bash tools/sri.sh stop >/dev/null 2>&1
