#!/usr/bin/env bash
# uitest.sh — верификация UI: открывает лут-окно через харнесс, захватывает серию кадров.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$(pwd)"
DIST="$ROOT/dist/exfil_test"
OUT="$ROOT/_artifacts/uitest"

cat > "$DIST/content/test_input.lua" <<'LUA'
-- автогенерация uitest.sh: рейд застава, форс-открытие контейнера, осмотр предмета
return { map = "zastava", cmds = {
    { t = 0.8, tp = { 60.0, 4.0, -60.0 } },
    { t = 1.5, forceOpen = true },
    { t = 2.5, take = 1 },
} }
LUA
cat > "$DIST/content/test_input.lua.meta" <<'META'
{
  "version": 1,
  "id": "f1ecab1e-0000-4a11-b222-33c44d55e667",
  "kind": "script"
}
META

powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
sleep 0.5
rm -rf "$OUT"; mkdir -p "$OUT"
rm -f "$DIST/uitest.log"
( cd "$DIST" && ./exfil.exe > uitest.log 2>&1 ) &
GAMEPID=$!
for i in $(seq 1 24); do
    sleep 0.5
    WND=$(powershell -NoProfile -Command "(Get-Process exfil -ErrorAction SilentlyContinue | Where-Object { \$_.MainWindowHandle -ne 0 }) -ne \$null" 2>/dev/null | tr -d '\r')
    if [ "$WND" = "True" ]; then break; fi
done
powershell -NoProfile -ExecutionPolicy Bypass -File tools/flicker_capture.ps1 \
    -ProcessName exfil -OutDir "$OUT" -Seconds 8 -IntervalMs 300 2>&1 | tail -1
powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
wait $GAMEPID 2>/dev/null
# КРИТИЧНО: тестовые инъекции не должны переживать прогон — иначе следующий ручной запуск
# тестового пакета телепортирует игрока и открывает окна "сам по себе"
rm -f "$DIST/content/test_input.lua" "$DIST/content/test_input.lua.meta"
rm -f "$DIST/content/raidprobe.lua" "$DIST/content/raidprobe.lua.meta"
echo "frames: $(ls "$OUT" | wc -l) errors: $(grep -ci error "$DIST/uitest.log" 2>/dev/null || echo 0)"
