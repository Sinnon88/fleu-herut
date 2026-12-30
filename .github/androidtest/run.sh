#!/bin/bash
# Echte Android-App im Emulator: öffnen, Partie gegen den Computer mit allen Wettern, Menüseiten, Hintergrund, Neustart
P=shop.bosselstuuv.fleuherut; mkdir -p out
adb wait-for-device; adb install -r app.apk; adb logcat -c
adb shell am start -W -n $P/.MainActivity | tee out/start.txt; sleep 15
verbinden(){ PID=$(adb shell pidof $P | tr -d '\r'); adb forward --remove-all; adb forward tcp:9222 localabstract:webview_devtools_remote_$PID; }
adb shell pidof $P; adb shell ps -A | grep -iE 'webview|sandbox' ; verbinden; F=0; node .github/androidtest/rund.js 1 || F=1
echo '--- nach Teil 1'; adb shell pidof $P; adb shell ps -A | grep -iE 'webview|sandbox'; adb logcat -d | grep -iE 'lowmemorykiller|am_kill|Killing|died|RenderProcess|crash|SIG[A-Z]+|tombstone|Fatal signal|libc |DEBUG  |OutOfMemory|ANR in' | tail -40
adb shell input keyevent 3; sleep 6; adb shell am start -n $P/.MainActivity; sleep 5; verbinden; node .github/androidtest/rund.js 2 || F=1
adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity; sleep 12; verbinden; node .github/androidtest/rund.js 3 || F=1
adb exec-out screencap -p > out/ende.png
adb logcat -d > out/logcat.txt; if grep -A3 "FATAL EXCEPTION" out/logcat.txt | grep -q $P; then echo "FEHL Absturz"; grep -A15 "FATAL EXCEPTION" out/logcat.txt | head -40; F=1; else echo "ok   kein Absturz"; fi
grep -i "chromium.*Uncaught" out/logcat.txt | head; adb shell dumpsys meminfo $P | grep -E "TOTAL PSS|TOTAL:" | head -2
[ $F = 0 ] && echo "ALLES OK"; exit $F
