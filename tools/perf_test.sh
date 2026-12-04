#!/usr/bin/env bash
# perf_test.sh <имя> [tune-lua] — замер времени кадра в тяжёлом ракурсе.
# статичная камера в центре деревни, вид через всю карту: костры+лампы+сосны+небо.
# результат — строка [PERF] в логе прогона. артефакты в _artifacts/perf/<имя>/
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$(pwd)"

NAME="${1:-baseline}"
TUNE="${2:-}"
DIST="$ROOT/dist/exfil_test"
OUT="$ROOT/_artifacts/perf/$NAME"

if [ -z "$TUNE" ]; then TUNE="{}"; fi

# --- инъекция харнесса ---
cat > "$DIST/content/test_input.lua" <<EOF
-- автогенерация perf_test.sh ($NAME)
return { map = "zastava", cmds = {
    { t = 0.4, tune = $TUNE },
    { t = 0.8, tp = { 0.0, 3.0, -30.0 } },
    { t = 1.0, yawAbs = 0.0, pitchAbs = 4.0 },
    { t = 3.0, perf = 8.0 },
} }
EOF
cat > "$DIST/content/test_input.lua.meta" <<'EOF'
{
  "version": 1,
  "id": "f1ecab1e-0000-4a11-b222-33c44d55e667",
  "kind": "script"
}
EOF

# --- чистый запуск ---
powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
sleep 0.5
rm -rf "$OUT"
mkdir -p "$OUT"
rm -f "$DIST/perf_run.log"

( cd "$DIST" && SRI_HIDDEN=1 ./exfil.exe > perf_run.log 2>&1 ) &
GAMEPID=$!

# ждём строки [PERF] в логе (замер стартует на 3с + 8с окно + запас на загрузку)
for i in $(seq 1 60); do
    sleep 1
    if [ -f "$DIST/perf_run.log" ] && grep -q "\[PERF\] frames=" "$DIST/perf_run.log" 2>/dev/null; then break; fi
done
sleep 0.5

# --- убить игру ---
powershell -NoProfile -Command "Get-Process exfil -ErrorAction SilentlyContinue | Stop-Process -Force" 2>/dev/null
wait $GAMEPID 2>/dev/null

if [ -f "$DIST/perf_run.log" ]; then
    cp "$DIST/perf_run.log" "$OUT/run.log"
    grep "\[PERF\]" "$DIST/perf_run.log" | head -3
    ERRS=$(grep -icE "\[error\]" "$DIST/perf_run.log" 2>/dev/null || echo 0)
    echo "errors=$ERRS"
else
    echo "ЛОГ НЕ НАЙДЕН — прогон мёртвый"
fi
