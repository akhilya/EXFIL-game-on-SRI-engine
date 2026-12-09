#!/usr/bin/env bash
# build.sh - автосборка EXFIL: контент → рантайм → пакет dist/exfil → смоук-тест.
#
# WINDOWS: используй build.cmd (двойной клик) или build.ps1 - это нативный порт этого скрипта.
#
# Использование:
#   ./build.sh              обычная сборка (контент + пакет + смоук)
#   ./build.sh --engine     сначала пересобрать движок (cmake, долго)
#   ./build.sh --nav        перезапечь navmesh (нужно после изменения геометрии карт)
#   ./build.sh --no-smoke   пропустить смоук-тест
#
# Что делает:
#   1. Регенерирует карты (tools/genmap.py - авторитетный источник сцен)
#   2. Генерирует .meta sidecar'ы для новых ассетов
#   3. Синхронизирует контент и шейдеры в engine_build/bin (dev-рантайм)
#   4. Собирает чистый пакет dist/exfil (exe=dвойной клик, без аргументов)
#   5. Смоук-тест: скрытый запуск хаба, ноль ошибок, controller ready

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
ROOT="$(pwd)"

WITH_ENGINE=0
WITH_NAV=0
WITH_SMOKE=1
for arg in "$@"; do
    case "$arg" in
        --engine)   WITH_ENGINE=1 ;;
        --nav)      WITH_NAV=1 ;;
        --no-smoke) WITH_SMOKE=0 ;;
        *) echo "неизвестный флаг: $arg" >&2; exit 1 ;;
    esac
done

step() { echo ""; echo "=== $1 ==="; }

# --- 0. движок (опционально) ---
if [ "$WITH_ENGINE" = 1 ]; then
    step "движок: cmake build"
    cmd //c tools\\build-engine.cmd
fi

# --- 1. карты ---
step "карты: регенерация"
python tools/genmap.py all 2>&1 | grep -E "zastava|zavod" | head -4

# --- 2. мета-саидкары ---
step "ассеты: .meta"
./build_out/sri-asset-meta.exe generate exfil/content 2>&1 | tail -1

# --- 3. синк в dev-рантайм ---
step "рантайм: синхронизация контента и шейдеров"
rm -rf engine_build/bin/content
cp -r exfil/content engine_build/bin/content
cp engine_src/engine/shaders/*.hlsl engine_build/bin/engine/shaders/ 2>/dev/null || true
cp exfil/exfil.sriproject engine_build/bin/game.sriproject
echo "синхронизировано"

# --- 3b. navmesh (опционально) ---
if [ "$WITH_NAV" = 1 ]; then
    step "navmesh: перезапечение"
    for scene in zastava.scene.json zavod.scene.json; do
        ./build_out/sri-navbake.exe --project "$(cygpath -m "$ROOT")/exfil/exfil.sriproject" --scene "$scene" --ticks 2000 2>&1 | tail -1
    done
    # запечённое тоже синкаем
    cp -r exfil/content engine_build/bin/content 2>/dev/null || true
fi

# --- 4. пакет ---
step "пакет: dist/exfil"
# не удаляем дерево целиком: Windows держит саму папку (Explorer, индексер, cwd-сессии),
# файлы внутри перезаписываются свободно - копируем поверх на месте.
if pgrep -x exfil.exe >/dev/null 2>&1; then
    echo "ИГРА ЗАПУЩЕНА - закрой exfil перед сборкой!" >&2
    exit 1
fi
mkdir -p dist/exfil
# мусор не копируется поверх вечно: дерево пакета полностью пересоздаётся из исходников.
# залоченные Windows-файлы переживают очистку - копирование поверх всё равно их обновит.
rm -rf dist/exfil/content dist/exfil/engine dist/exfil/bin 2>/dev/null || true
rm -f dist/exfil/*.log dist/exfil/*.dll dist/exfil/exfil.exe dist/exfil/game.sripak 2>/dev/null || true
cp -f engine_build/bin/sri_runtime.exe dist/exfil/exfil.exe
cp -f engine_build/bin/*.dll dist/exfil/
mkdir -p dist/exfil/engine
cp -rf engine_build/bin/engine/. dist/exfil/engine/
cp -r exfil/content/. dist/exfil/content/ 2>/dev/null || true
# тестовый харнесс в пакет не входит
rm -f dist/exfil/content/test_input.lua dist/exfil/content/test_input.lua.meta
cp exfil/exfil.sriproject dist/exfil/game.sriproject
cp exfil/game.json dist/exfil/game.json
SIZE=$(du -sh dist/exfil | cut -f1)
echo "пакет собран: $SIZE"

# --- 5. смоук ---
if [ "$WITH_SMOKE" = 1 ]; then
    step "смоук-тест: скрытый запуск"
    cd dist/exfil
    rm -f smoke.log
    SRI_HIDDEN=1 timeout 8 ./exfil.exe > smoke.log 2>&1 || true
    cd "$ROOT"

    ERRORS=$(grep -icE "\[error\]" dist/exfil/smoke.log 2>/dev/null || true)
    HUB=$(grep -c "\[HUB\] controller ready" dist/exfil/smoke.log 2>/dev/null || true)
    PROFILE=$(grep -oE "\[PROFILE\] loaded money=[0-9]+" dist/exfil/smoke.log 2>/dev/null | head -1 || echo "")

    echo "ошибок в логе: $ERRORS"
    echo "хаб загружен:  $([ "$HUB" -ge 1 ] && echo да || echo НЕТ)"
    [ -n "$PROFILE" ] && echo "профиль:       $PROFILE"

    if [ "$ERRORS" -gt 0 ]; then
        echo "--- первые ошибки ---"
        grep -iE "\[error\]" dist/exfil/smoke.log | head -5
    fi
    if [ "$HUB" -ge 1 ] && [ "$ERRORS" -eq 0 ]; then
        echo ""
        echo "СБОРКА ГОТОВА: dist/exfil/exfil.exe"
    else
        echo ""
        echo "СБОРКА С ПРОБЛЕМАМИ - смотри dist/exfil/smoke.log" >&2
        exit 1
    fi
else
    echo ""
    echo "СБОРКА ГОТОВА (без смоука): dist/exfil/exfil.exe"
fi
