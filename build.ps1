# build.ps1 — автосборка EXFIL для Windows: контент → рантайм → пакет dist/exfil_test → смоук-тест.
#
# Использование (PowerShell):
#   .\build.ps1              обычная сборка (контент + пакет + смоук)
#   .\build.ps1 -Engine      сначала пересобрать движок (cmake, долго)
#   .\build.ps1 -Nav         перезапечь navmesh (нужно после изменения геометрии карт)
#   .\build.ps1 -NoSmoke     пропустить смоук-тест
#
# Двойной клик — через build.cmd (обёртка).

param(
    [switch]$Engine,
    [switch]$Nav,
    [switch]$NoSmoke
)

# UTF-8 вывод — кириллица читается в любой консоли (Windows Terminal, cmd, VSCode)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ErrorActionPreference = 'Stop'
$ROOT = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ROOT

function Step($msg) { Write-Host ""; Write-Host "=== $msg ===" }

# запущенная игра держит exe пакета - сборка в процессе игры не обновит dist
if (Get-Process exfil -ErrorAction SilentlyContinue) {
    Write-Host ""
    Write-Host "ИГРА ЗАПУЩЕНА - закрой exfil перед сборкой, иначе пакет не обновится!"
    exit 1
}

try {
    # --- 0. движок (опционально) ---
    if ($Engine) {
        Step "движок: cmake build"
        & cmd /c tools\build-engine.cmd
        if ($LASTEXITCODE -ne 0) { throw "сборка движка упала" }
    }

    # --- 1. карты и убежище ---
    Step "карты и убежище: регенерация"
    $mapout = & python tools\genmap.py all 2>&1
    $mapout | Select-String -Pattern "zastava|zavod" | Select-Object -First 4 | ForEach-Object { $_.Line }
    $hubout = & python tools\genhub.py 2>&1
    $hubout | ForEach-Object { $_.ToString() }

    # --- 2. мета-саидкары ---
    Step "ассеты: .meta"
    $metaout = & .\build_out\sri-asset-meta.exe generate exfil\content 2>&1
    $metaout | Select-Object -Last 1

    # --- 3. синк в dev-рантайм ---
    Step "рантайм: синхронизация контента и шейдеров"
    if (Test-Path engine_build\bin\content) { Remove-Item -Recurse -Force engine_build\bin\content }
    Copy-Item -Recurse exfil\content engine_build\bin\content
    Copy-Item engine_src\engine\shaders\*.hlsl engine_build\bin\engine\shaders\ -ErrorAction SilentlyContinue
    Copy-Item exfil\exfil.sriproject engine_build\bin\game.sriproject
    Write-Host "синхронизировано"

    # --- 3b. navmesh (опционально) ---
    if ($Nav) {
        Step "navmesh: перезапечение"
        foreach ($scene in @('zastava.scene.json', 'zavod.scene.json')) {
            $navout = & .\build_out\sri-navbake.exe --project "$ROOT\exfil\exfil.sriproject" --scene $scene 2>&1
            $navout | Select-Object -Last 1
        }
        Copy-Item -Recurse -Force exfil\content engine_build\bin\content
    }

    # --- 4. пакет ---
    Step "пакет: dist/exfil_test"
    # не удаляем дерево целиком: Windows держит саму папку (Explorer, индексер, cwd),
    # а файлы внутри перезаписываются свободно. robocopy /MIR синкает содержимое на месте.
    New-Item -ItemType Directory -Force -Path dist\exfil_test | Out-Null
    Copy-Item -Force engine_build\bin\sri_runtime.exe dist\exfil_test\exfil.exe
    Copy-Item -Force engine_build\bin\*.dll dist\exfil_test\
    & robocopy "engine_build\bin\engine" "dist\exfil_test\engine" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    & robocopy "exfil\content" "dist\exfil_test\content" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -gt 7) { throw "robocopy упал: $LASTEXITCODE" }
    # тестовый харнесс в пакет не входит
    Remove-Item dist\exfil_test\content\test_input.lua -ErrorAction SilentlyContinue
    Remove-Item dist\exfil_test\content\test_input.lua.meta -ErrorAction SilentlyContinue
    Copy-Item exfil\exfil.sriproject dist\exfil_test\game.sriproject
    $size = [math]::Round(((Get-ChildItem -Recurse dist\exfil_test | Measure-Object -Property Length -Sum).Sum / 1MB))
    Write-Host "пакет собран: ${size}M"

    # --- 5. смоук ---
    if (-not $NoSmoke) {
        Step "смоук-тест: скрытый запуск"
        Push-Location dist\exfil_test
        Remove-Item smoke.log -ErrorAction SilentlyContinue
        $env:SRI_HIDDEN = '1'
        $proc = Start-Process -FilePath ".\exfil.exe" -RedirectStandardOutput smoke.log -WindowStyle Hidden -PassThru
        Wait-Process -Id $proc.Id -Timeout 8 -ErrorAction SilentlyContinue
        if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
        $env:SRI_HIDDEN = $null
        Pop-Location

        $log = Get-Content dist\exfil_test\smoke.log -ErrorAction SilentlyContinue
        $errors = ($log | Select-String -Pattern '\[error\]' -AllMatches).Count
        $hub = ($log | Select-String -Pattern '\[HUB\] controller ready').Count -ge 1
        $profile = ($log | Select-String -Pattern '\[PROFILE\] loaded money=\d+' | Select-Object -First 1)

        Write-Host "ошибок в логе: $errors"
        Write-Host ("хаб загружен:  " + $(if ($hub) { 'да' } else { 'НЕТ' }))
        if ($profile) { Write-Host "профиль:       $($profile.Line.Trim())" }

        if ($errors -gt 0) {
            Write-Host "--- первые ошибки ---"
            $log | Select-String -Pattern '\[error\]' | Select-Object -First 5 | ForEach-Object { $_.Line }
        }
        if ($hub -and $errors -eq 0) {
            Write-Host ""
            Write-Host "СБОРКА ГОТОВА: dist/exfil_test/exfil.exe"
        } else {
            Write-Host ""
            Write-Host "СБОРКА С ПРОБЛЕМАМИ — смотри dist/exfil_test/smoke.log"
            exit 1
        }
    } else {
        Write-Host ""
        Write-Host "СБОРКА ГОТОВА (без смоука): dist/exfil_test/exfil.exe"
    }
} catch {
    Write-Host ""
    Write-Host "СБОРКА УПАЛА: $_"
    exit 1
}
