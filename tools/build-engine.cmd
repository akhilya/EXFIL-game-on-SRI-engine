@echo off
rem build-engine.cmd - configure + build the SRI engine tools (no editor/Qt/tests).
setlocal

set "ROOT=%~dp0.."
set "SRC=%ROOT%\engine_src"
set "BUILD=%ROOT%\engine_build"
set "PIPSCRIPTS=%USERPROFILE%\AppData\Roaming\Python\Python312\Scripts"
set "CMAKE=%PIPSCRIPTS%\cmake.exe"

if not exist "%CMAKE%" ( echo cmake not found & exit /b 1 )

call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 ( echo vcvars64 failed & exit /b 1 )

set "PATH=%PIPSCRIPTS%;%PATH%"
set "VCPKG_ROOT=C:\tools\vcpkg"

"%CMAKE%" -S "%SRC%" -B "%BUILD%" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER="C:/Program Files/Microsoft Visual Studio/18/Community/VC/Tools/MSVC/14.52.37025/bin/Hostx64/x64/cl.exe" -DCMAKE_CXX_COMPILER="C:/Program Files/Microsoft Visual Studio/18/Community/VC/Tools/MSVC/14.52.37025/bin/Hostx64/x64/cl.exe" -DCMAKE_MAKE_PROGRAM="%PIPSCRIPTS%\ninja.exe" -DVCPKG_TARGET_TRIPLET=x64-windows -DSRI_BUILD_EDITOR=OFF -DSRI_BUILD_EXAMPLE_GAME=OFF -DSRI_BUILD_TESTS=OFF -DSRI_BUILD_RUNTIME=ON
if errorlevel 1 ( echo configure failed & exit /b 1 )

"%CMAKE%" --build "%BUILD%" --target sri_runtime sri-asset-meta sri-build sri-navbake
if errorlevel 1 ( echo build failed & exit /b 1 )

set "OUT=%ROOT%\build_out"
if not exist "%OUT%" mkdir "%OUT%"
rem copy every built exe into build_out, excluding cmake/vcpkg scratch dirs
for /r "%BUILD%" %%F in (*.exe) do (
  echo %%F | findstr /v /i "CMakeFiles vcpkg_installed buildtrees packages" >nul && copy /y "%%F" "%OUT%\" >nul 2>nul
)
rem make build_out self-sufficient: runtime DLLs + engine assets
copy /y "%BUILD%\bin\*.dll" "%OUT%\" >nul 2>nul
if not exist "%OUT%\engine" xcopy /e /i /q /y "%ROOT%\editor
untime\engine" "%OUT%\engine" >nul
echo BUILD-OK - binaries in build_out
endlocal
