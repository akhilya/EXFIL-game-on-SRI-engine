@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
cd /d "C:\Users\ARTEM\Documents\semestr_3\engine_architecture\engine_build\bin"
dumpbin /disasm:bytes Engine.dll /out:engine_disasm.txt
echo done
