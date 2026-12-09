@echo off
REM build.cmd - двойной клик / запуск из cmd. Пробрасывает флаги в build.ps1.
REM   build.cmd           обычная сборка
REM   build.cmd -Engine   с пересборкой движка
REM   build.cmd -NoSmoke  без смоук-теста
REM   build.cmd -Nav      с перезапечением navmesh
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*
if errorlevel 1 pause
