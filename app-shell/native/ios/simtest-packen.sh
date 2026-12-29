#!/bin/bash
# Spiel-Dateien und Test-Rundgang nach app-shell/www packen. Läuft im Hauptordner des Projekts (Simulator und Prüfung ohne Mac).
set -euo pipefail
W=app-shell/www; T=app-shell/native/ios
mkdir -p $W/sounds $W/nv
cp index.html manifest.webmanifest icon-192.png icon-512.png icon-maskable-512.png apple-touch-icon.png $W/
cp impressum.html datenschutz.html nutzungsbedingungen.html konto-loeschen.html OFL-Anton.txt OFL-DMSans.txt $W/
cp sounds/*.ogg sounds/*.mp3 $W/sounds/
cp nv/*.webp $W/nv/
cp $T/simtest.js $W/
python3 - <<'P'
p = 'app-shell/www/index.html'; T = 'app-shell/native/ios/'
s = open(p, encoding='utf-8').read()
# simtest-karten.js braucht die inneren Namen des Spiels, deshalb kommt es mitten hinein; __ev nutzt die Streckenprüfung ohne Mac
H = 'window.__draw = draw;'; assert s.count(H) == 1, 'Einbaustelle für simtest-karten.js nicht gefunden'
s = s.replace(H, H + '\nwindow.__ev = s => eval(s);\n' + open(T + 'simtest-karten.js', encoding='utf-8').read())
i = s.rindex('</body>')
open(p, 'w', encoding='utf-8').write(s[:i] + '<script src="simtest.js"></script>\n' + s[i:])
P
grep -c 'src="simtest.js"' $W/index.html
