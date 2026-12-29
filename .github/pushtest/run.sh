#!/bin/bash
# Kauf-Meldung im Emulator: Nachricht wird wie von Google zugestellt (Root darf das), geprüft wird, was das Handy anzeigt.
P=shop.bosselstuuv.fleuherut; F=0; mkdir -p out
ok(){ if [ "$2" = 1 ]; then echo "ok   $1"; else echo "FEHL $1"; F=1; fi; }
adb root; sleep 3; adb wait-for-device; adb install -r app.apk; adb logcat -c
sende(){ adb shell "am broadcast --include-stopped-packages -a com.google.android.c2dm.intent.RECEIVE -n $P/com.google.firebase.iid.FirebaseInstanceIdReceiver --es google.message_id m$1 --es google.priority high --es titel 'Katsching! 500 Kluntje' --es text '0,99 € · Google Play' --es art ${2:-kauf} --es nr $1"; sleep 6; }
bild(){ adb shell "am broadcast --include-stopped-packages -a com.google.android.c2dm.intent.RECEIVE -n $P/com.google.firebase.iid.FirebaseInstanceIdReceiver --es google.message_id b$1 --es google.priority high --es titel '$3' --es text '$4' --es art neues --es bild $2 --es nr $1"; sleep 5; }
da(){ adb shell dumpsys notification --noredact | grep -c "NotificationRecord.*$P.*id=$1 " ; }
prefs(){ adb shell "am force-stop $P; mkdir -p /data/data/$P/shared_prefs; echo '<?xml version=\"1.0\" encoding=\"utf-8\"?><map><boolean name=\"an\" value=\"$1\" /><string name=\"app\">1:2:android:3</string><string name=\"schluessel\">AIzaTest</string><string name=\"projekt\">p</string><string name=\"sender\">2</string></map>' > /data/data/$P/shared_prefs/fleu_push.xml; chown -R \$(stat -c %u:%g /data/data/$P) /data/data/$P/shared_prefs; restorecon -R /data/data/$P"; }
adb shell am start -W -n $P/.MainActivity; sleep 15
adb exec-out screencap -p > out/1-start.png
adb shell dumpsys activity activities | grep -q GrantPermissions && X=0 || X=1; ok "Normaler Start fragt nicht nach Benachrichtigungen" $X
adb logcat -d | grep -iE "firebase|FCM" | head -5
sende 1; [ "$(da 1)" = 0 ] && X=1 || X=0; ok "Ohne Admin-Anmeldung bleibt das Handy still" $X
[ "$1" -ge 33 ] && adb shell pm grant $P android.permission.POST_NOTIFICATIONS
prefs true; adb shell am start -W -n $P/.MainActivity; sleep 10
sende 2; [ "$(da 2)" -ge 1 ] && X=1 || X=0; ok "App offen: Meldung kommt" $X; adb exec-out screencap -p > out/2-offen.png
adb shell input keyevent 3; sleep 2; sleep 4; adb shell am kill $P; adb shell "kill -9 \$(pidof $P)"; sleep 2; echo "Prozess nach dem Beenden: $(adb shell pidof $P)"
sende 3; [ "$(da 3)" -ge 1 ] && X=1 || X=0; ok "App zu: Meldung kommt" $X
adb exec-out screencap -p > out/3-zu.png; adb shell cmd statusbar expand-notifications; sleep 2; adb exec-out screencap -p > out/4-leiste.png; adb shell cmd statusbar collapse
adb shell dumpsys notification --noredact > out/dump.txt; grep -o "NotificationChannel{mId='\(kaeufe1\|neues1\)'.*" out/dump.txt | head -2 | cut -c1-600
grep "mId='kaeufe1'" out/dump.txt | grep -q "mImportance=4.*android.resource://$P/" && X=1 || X=0; ok "Kanal: wichtig, mit eigenem Ton" $X
adb logcat -d | grep -iE "RingtonePlayer|NotificationService.*sound|Failed to (play|open)|kasse" | tail -8
sende 5 neues; [ "$(da 5)" -ge 1 ] && X=1 || X=0; ok "Neuigkeit kommt" $X; adb shell dumpsys notification --noredact | grep "mId='neues1'" | grep -q "mImportance=3" && X=1 || X=0; ok "Neuigkeit im eigenen, ruhigen Kanal" $X; adb shell cmd statusbar expand-notifications; sleep 2; adb exec-out screencap -p > out/5-beide.png; adb shell cmd statusbar collapse
n=20; while IFS='|' read -r b t x <&3; do n=$((n+1)); adb shell service call notification 1 >/dev/null; sleep 1; bild $n $b "$t" "$x"; [ "$(da $n)" -ge 1 ] && X=1 || X=0; ok "Bild-Meldung $b" $X
  adb shell dumpsys notification --noredact | grep -A60 "NotificationRecord.*$P.*id=$n " | grep -q "android.picture=" && X=1 || X=0; ok "Bild $b ist dabei" $X
  adb exec-out screencap -p > out/6-$n$b-oben.png; adb shell cmd statusbar expand-notifications; sleep 2; adb exec-out screencap -p > out/6-$n$b.png; adb exec-out screencap -p > out/6-$n$b-auf.png; adb shell cmd statusbar collapse; sleep 1
done 3< <(printf '%s\n' 'platz|🏆 Du wurdest überholt!|Du bist jetzt auf Platz 3 der Einzelmeisterschaft. Hol dir Platz 2 zurück!' 'em|🏁 Neue Woche, neue Strecke!|Die Einzelmeisterschaft geht wieder los. Dein erster Versuch am Tag ist gratis.' 'platz|🏆 Platz 1 ist weg!|Du bist jetzt auf Platz 12 der Einzelmeisterschaft. Hol dir Platz 1 zurück!' 'zurueck|👋 Vermisst du uns?|Deine Kugel setzt schon Staub an. Das erste Spiel am Tag bringt dir 20 Kluntje extra.' 'hand|Neue Strecke: Uttel|Ab heute könnt ihr auf der Strecke vom KBV Uttel werfen. Fleu herut!')
adb shell service call notification 1 >/dev/null; sende 40; bild 41 platz 'Du wurdest überholt!' 'Du bist jetzt auf Platz 3 der Einzelmeisterschaft. Hol dir Platz 2 zurück!'; bild 42 em 'Neue Woche, neue Strecke!' 'Die Einzelmeisterschaft geht wieder los.'; bild 43 zurueck 'Vermisst du uns?' 'Deine Kugel setzt schon Staub an.'; bild 44 hand 'Neue Strecke: Uttel' 'Ab heute könnt ihr dort werfen.'
adb shell cmd statusbar expand-notifications; sleep 2; adb shell input swipe 540 700 540 1500 400; sleep 2; adb exec-out screencap -p > out/6-zu-auf.png; adb shell cmd statusbar collapse
prefs false; adb shell am start -W -n $P/.MainActivity; sleep 6; sende 4; [ "$(da 4)" = 0 ] && X=1 || X=0; ok "Abgemeldet: still" $X
adb logcat -d | grep -A12 "FATAL EXCEPTION" | head -30; adb logcat -d | grep -A2 "FATAL EXCEPTION" | grep -q "$P" && X=0 || X=1; ok "Kein Absturz" $X
adb shell dumpsys notification --noredact | grep -i "bitmap.*alloc" | head -1; [ $F = 0 ] && echo "ALLES OK"; exit $F
