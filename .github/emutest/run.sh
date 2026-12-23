#!/bin/bash
set -u
mkdir -p out
adb install -r app.apk
adb shell wm size 720x1600; adb shell wm density 280
adb logcat -c
adb logcat > out/logcat.txt & 
(while sleep 20; do free -m | awk 'NR==2{print "Speicher frei",$7,"MB"}'; done) &
M=$!
timeout 600 node .github/emutest/emutest.js 2>&1 | tee out/test.log
R=${PIPESTATUS[0]}
kill $M
grep -a -E 'lowmemorykiller|am_kill|Out of memory|chromium.*(ERROR|FATAL)|F DEBUG' out/logcat.txt | cut -c1-220 | tail -15
grep -a -E 'FATAL EXCEPTION|ANR in shop.bosselstuuv' out/logcat.txt && R=1
grep -a -E 'Capacitor/Console|chromium' out/logcat.txt | grep -a -i -E 'error|uncaught' | cut -c1-300 | head -20
# Fotos klein ins Protokoll schreiben
node -e "
const sharp=require('./.github/emutest/node_modules/sharp'),fs=require('fs');(async()=>{for(const f of fs.readdirSync('out').filter(x=>x.endsWith('.png'))){const b=await sharp('out/'+f).resize({width:f.startsWith('ergebnis')?700:420}).jpeg({quality:62}).toBuffer();console.log('FOTO '+f+' '+b.toString('base64'))}})()"
exit $R
