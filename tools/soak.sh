# soak.sh N — N прогонов по 8с на стенде engine_build/bin, считает краши
N=${1:-10}
rm -rf engine_build/bin/content 2>/dev/null
cp -r exfil/content engine_build/bin/content
crashes=0; ok=0
for i in $(seq 1 $N); do
  SRI_HIDDEN=1 timeout 9 ./engine_build/bin/sri_runtime.exe --project engine_build/bin --scene content/scenes/playground.scene.json --headless > engine_build/bin/run.log 2>&1
  if grep -q "CRASH code=" engine_build/bin/run.log 2>/dev/null; then
    crashes=$((crashes+1))
    grep -o "CRASH code.*module=Engine.dll+0x[0-9a-f]*" engine_build/bin/run.log | head -1 >> engine_build/bin/soak_crashes.txt
  else
    ok=$((ok+1))
  fi
done
echo "SOAK: ok=$ok crashes=$crashes / $N"
cat engine_build/bin/soak_crashes.txt 2>/dev/null | sort | uniq -c
