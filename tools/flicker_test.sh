#!/usr/bin/env bash
# flicker_test.sh <имя_прогона> [tune-таблица lua] — прогон замера мерцания.
# Инъектирует test_input.lua в dist/exfil_test, запускает игру, захватывает серию кадров,
# убивает процесс. Кадры в _artifacts/flicker/<имя>/.
# Пример: bash tools/flicker_test.sh baseline ""
#         bash tools/flicker_test.sh nobloom "{ bloom = 0.0, rays = 0.0, flare = 0.0 }"
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$(pwd)"

NAME="${1:-baseline}"
TUNE="${2:-}"
DIST="$ROOT/dist/exfil_test"
OUT="$ROOT/_artifacts/flicker/$NAME"

if [ -z "$TUNE" ]; then TUNE="{}"; fi

# --- 1. инъекция харнесса ---
cat > "$DIST/content/test_input.lua" <<EOF
-- автогенерация flicker_test.sh ($NAME)
return { map = "zastava", cmds = {
    { t = 0.4, tune = $TUNE },
    { t = 0.8, tp = { 60.0, 4.0, -60.0 } },
    { t = 1.2, yawAbs = 0.0, pitchAbs = 0.0 },
    { t = 2.2, yawRate = 18.0 },
    { t = 24.0, yawRateStop = true },
} }
EOF
cat > "$DIST/content/test_input.lua.meta" <<'EOF'
{
  "version": 1,
  "id": "f1ecab1e-0000-4a11-b222-33c44d55e667",
  "kind": "script"
}
EOF

# --- 2. чистый запуск ---
powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
sleep 0.5
rm -rf "$OUT"
mkdir -p "$OUT"
rm -f "$DIST/flicker_run.log"

( cd "$DIST" && ./exfil.exe > flicker_run.log 2>&1 ) &
GAMEPID=$!

# ждём окно (до 12с)
for i in $(seq 1 24); do
    sleep 0.5
    WND=$(powershell -NoProfile -Command "(Get-Process exfil -ErrorAction SilentlyContinue | Where-Object { \$_.MainWindowHandle -ne 0 }) -ne \$null" 2>/dev/null | tr -d '\r')
    if [ "$WND" = "True" ]; then break; fi
done

# --- 3. захват 30с ---
powershell -NoProfile -ExecutionPolicy Bypass -File tools/flicker_capture.ps1 \
    -ProcessName exfil -OutDir "$OUT" -Seconds 30 -IntervalMs 200 2>&1 | tail -1

# --- 4. убить игру ---
powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
wait $GAMEPID 2>/dev/null

# --- 5. проверка лога ---
if [ -f "$DIST/flicker_run.log" ]; then
    cp "$DIST/flicker_run.log" "$OUT/run.log"
    HARNESS=$(grep -c "test harness" "$DIST/flicker_run.log" 2>/dev/null || echo 0)
    OPENOK=$(grep -c "RAIDPROBE] open ok" "$DIST/flicker_run.log" 2>/dev/null || echo 0)
    ERRS=$(grep -icE "\[error\]" "$DIST/flicker_run.log" 2>/dev/null || echo 0)
    echo "harness=$HARNESS openok=$OPENOK errors=$ERRS"
else
    echo "ЛОГ НЕ НАЙДЕН — прогон мёртвый"
fi
ls "$OUT" | head -3
echo "прогон $NAME завершён"
