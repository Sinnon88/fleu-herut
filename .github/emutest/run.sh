#!/bin/bash
set -u
mkdir -p out
adb install -r app.apk
adb logcat -c
timeout 900 node .github/emutest/emutest.js 2>&1 | tee out/test.log
R=${PIPESTATUS[0]}
adb logcat -d > out/logcat.txt
grep -a -E 'FATAL EXCEPTION|ANR in shop.bosselstuuv' out/logcat.txt && R=1
exit $R
