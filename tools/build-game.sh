#!/bin/bash
# build-game.sh — полная сборка игры в dist/exfil (shippable)
# Требует собранные инструменты в build_out (tools/build-engine.cmd)
# Устойчивость к залоченным папкам Windows: собирает в dist/exfil_build и меняет местами если выходит.
set -e
cd "$(dirname "$0")/.."
# страж: тестовые инъекции харнесса никогда не должны попадать в shippable-сборку
for f in test_input.lua test_input.lua.meta raidprobe.lua raidprobe.lua.meta; do
    if [ -f "exfil/content/$f" ]; then
        echo "FATAL: test harness artifact exfil/content/$f must not ship" >&2
        exit 1
    fi
done
echo "== asset-meta =="
./build_out/sri-asset-meta.exe generate exfil/content
echo "== sri-build =="
rm -rf dist/exfil_build 2>/dev/null || true
./build_out/sri-build.exe --project exfil/exfil.sriproject --out dist/exfil_build --runtime editor/runtime | grep -v "^info: Cooked asset"
# попытка канонического имени dist/exfil; при залоченной папке остаётся exfil_build.
# ВАЖНО: дальше синхронизируемся именно из фактического свежего OUTDIR, а не из
# потенциально старой залоченной dist/exfil — иначе runtime-тесты проверяют прошлый билд.
OUTDIR="dist/exfil_build"
if rm -rf dist/exfil 2>/dev/null; then
  mv dist/exfil_build dist/exfil
  OUTDIR="dist/exfil"
  echo "== done: dist/exfil/exfil.exe =="
else
  echo "== WARNING: dist/exfil залочена (Explorer/антивирус?) — билд в dist/exfil_build/exfil.exe =="
fi
# test-харнесс не должен поставляться (autonomy-only)
rm -f "$OUTDIR/content/test_input.lua" "$OUTDIR/content/test_input.lua.meta" 2>/dev/null

# синхронизация тестового пакета целиком: бинарник + рантайм + проект + контент.
# раньше копировался только content — устаревший game.sriproject в exfil_test держал
# удалённые автозагрузки и пакет падал при старте ("missing Script UUID")
if [ -d "$OUTDIR" ]; then
  mkdir -p dist/exfil_test
  cp -r "$OUTDIR"/. dist/exfil_test/ 2>/dev/null
  rm -f dist/exfil_test/content/test_input.lua dist/exfil_test/content/test_input.lua.meta 2>/dev/null
  rm -f dist/exfil_test/run.log dist/exfil_test/uitest.log 2>/dev/null
  echo "== synced: dist/exfil_test from $OUTDIR =="
fi
