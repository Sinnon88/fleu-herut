#!/bin/bash
# Kompletter Test der iPhone-App im Simulator – ein Gerät pro Lauf (GERAET = gross | klein | ipad).
# Der Mac schreibt den nächsten Schritt in simstep.txt im App-Paket, wartet und macht dann das Foto.
# Ergebnis: Fotos + Protokoll in $OUT. Läuft im Ordner app-shell auf dem Mac-Runner.
set -uo pipefail
GERAET="${GERAET:-gross}"
OUT="${OUT:-$GITHUB_WORKSPACE/out/simtest}"; mkdir -p "$OUT"
BUNDLE=shop.bosselstuuv.fleuherut
APP=$(find "$RUNNER_TEMP/dd/Build/Products" -maxdepth 2 -name 'App.app' -path '*iphonesimulator*' | head -1)
[ -n "$APP" ] || { echo "::error::App.app für den Simulator fehlt"; exit 1; }
to() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }   # Befehl mit Zeitgrenze

# Gerät + passende Laufzeit wählen: neueste iOS-Laufzeit, die das Gerät auch unterstützt
# (Xcode 27 bringt zusätzlich gerätespezifische Laufzeiten mit, die nur für einzelne neue Modelle gehen)
case "$GERAET" in
  gross) WANT='iPhone 18 Pro Max|iPhone 17 Pro Max|iPhone 16 Pro Max|iPhone 15 Pro Max';;
  klein) WANT='iPhone SE (3rd generation)|iPhone 16e|iPhone 17e|iPhone 13 mini';;
  ipad)  WANT='iPad Pro 13-inch (M6)|iPad Pro 13-inch (M5)|iPad Pro 13-inch (M4)|iPad Air 13-inch (M4)|iPad Air 13-inch (M3)';;
esac
CANDS=$(xcrun simctl list runtimes -j | WANT="$WANT" python3 -c "
import json, os, re, sys
rs = [r for r in json.load(sys.stdin)['runtimes'] if r.get('platform') == 'iOS' and r.get('isAvailable')]
# normale Laufzeiten (…SimRuntime.iOS-27-2) vor gerätespezifischen, jeweils neueste zuerst
rs.sort(key=lambda r: (bool(re.search(r'iOS-[0-9-]+$', r['identifier'])), [int(p) for p in r['version'].split('.')]), reverse=True)
for name in os.environ['WANT'].split('|'):
    for r in rs:
        if any(d.get('name') == name for d in r.get('supportedDeviceTypes', [])):
            print(name + '|' + r['identifier'])
")
UDID=""
while IFS= read -r c; do
  [ -n "$c" ] || continue
  DT="${c%%|*}"; RUNTIME="${c#*|}"
  UDID=$(xcrun simctl create "fh-$GERAET" "$DT" "$RUNTIME" 2>/dev/null) && break
  echo "geht nicht: $DT mit $RUNTIME"; UDID=""
done <<< "$CANDS"
[ -n "$UDID" ] || { echo "::error::kein Simulator für $GERAET anlegbar"; xcrun simctl list runtimes; exit 1; }
TAG="$GERAET-$(tr ' ()' '-' <<< "$DT" | tr -s '-' | sed 's/-$//')"
echo "$(date +%T) Gerät: $DT · Laufzeit: $RUNTIME · Xcode: $(xcodebuild -version | head -1)"

# Aktion  Wert  Foto  Wartezeit(s)   („-“ = nichts)
STEPS=(
  "info - 01-start 8"                         "sound - - 11"
  "click bSettings 02-einstellungen 4"
  "legal impressum 03-impressum 4"            "legal datenschutz 04-datenschutz 4"
  "legal nutzung 05-nutzungsbedingungen 4"    "legal loeschen 06-konto-loeschen 4"
  "home - - 2"   "click bRules 07-so-geiht-dat 4"
  "shopTab 0 08-shop-angebote 5"   "shopTab 1 09-shop-vereinsheim 4"   "shopTab 2 10-shop-kluntje-fleu-pass 4"
  "best rk 11-bestenliste-wettkampf 7"        "best em 12-bestenliste-einzelmeisterschaft 7"
  "home - - 2"   "click bClubs 13-verein-werfer 4"
  "home - - 2"   "click bFeedback 14-feedback 4"
  "home - - 2"   "click bEM 15-einzelmeisterschaft-ohne-konto 4"
  "acct login 16-anmelden 5"                  "acct signup 17-registrieren 4"
  "apple - 17b-mit-apple-anmelden 7"          "home - - 2"
  "online - 18-gegen-freunde-raum 10"
  "tutorial - 19-einfuehrung-a 20"   "noop - 20-einfuehrung-b 30"   "noop - 21-einfuehrung-c 35"   "noop - 22-einfuehrung-d 45"
  "home - - 3"
  "fullgame - 23-partie-a 25"        "noop - 24-partie-b 40"         "noop - 25-partie-c 50"        "noop - 26-partie-ende 60"
  "bens - 27-bensersiel 24"          "pause - 28-pause 4"            "quit - - 3"
  "two - 29-zu-zweit 14"             "home - - 3"
  "done - - 3"
  "share - 30-teilen 6"
  "google - 31-google-anmeldung 10"
)

echo "::group::Simulator starten"
to 900 xcrun simctl boot "$UDID"; to 900 xcrun simctl bootstatus "$UDID" -b >/dev/null
echo "$(date +%T) bereit"
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 >/dev/null 2>&1 || true
to 300 xcrun simctl install "$UDID" "$APP"
AD=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" app)
PUB=$(dirname "$(find "$AD" -maxdepth 3 -name simtest.js | head -1)")
[ -d "$PUB" ] || { echo "::error::Spiel-Ordner im App-Paket nicht gefunden"; ls -R "$AD" | head -40; exit 1; }
echo "0 noop" > "$PUB/simstep.txt"
LOG="$OUT/$TAG.log"
xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" > "$LOG" 2>&1 &
LP=$!
t0=$SECONDS; while (( SECONDS - t0 < 90 )) && ! grep -a -q 'SIMTEST READY' "$LOG"; do sleep 1; done
if ! grep -a -q 'SIMTEST READY' "$LOG"; then
  echo "$(date +%T) App meldet sich nicht – starte sie neu"; kill "$LP" 2>/dev/null
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" >> "$LOG" 2>&1 &
  LP=$!; t0=$SECONDS; while (( SECONDS - t0 < 90 )) && ! grep -a -q 'SIMTEST READY' "$LOG"; do sleep 1; done
fi
echo "$(date +%T) App läuft"
echo "::endgroup::"
sleep 4

if [ -n "${MESSUNG:-1}" ]; then   # nur Bildraten vergleichen
  echo "1 mess" > "$PUB/simstep.txt"; t0=$SECONDS
  while (( SECONDS - t0 < 1300 )) && ! grep -a -q 'SIMTEST MESSENDE' "$LOG"; do sleep 3; done
  STEPS=("done - - 3")
  to 240 xcrun simctl spawn "$UDID" log show --last 15m --style compact --predicate 'process CONTAINS "WebKit" OR eventMessage CONTAINS "WebKit.GPU"' 2>/dev/null > "$OUT/gpu.txt" || true
  wc -l "$OUT/gpu.txt"
  grep -a -i -E 'timeout|timed out|unresponsive|jetsam|memory|exceed|terminat|crash|invalid|fail|lost|error' "$OUT/gpu.txt" | cut -c1-300 | sed -E 's/^([0-9-]+ [0-9:.]+) +/\1 /' | awk '{k=$0; sub(/^[^ ]+ [^ ]+ /,"",k); gsub(/[0-9a-fx]{4,}/,"#",k); if (n[k]++ < 3) print}' | head -120 | sed 's/^/SIMTEST MESS GPU /'
fi
n=1
for st in "${STEPS[@]}"; do
  read -r act arg shot wait <<< "$st"; n=$((n + 1))
  [ "$arg" = - ] && arg=""
  echo "$n $act $arg" > "$PUB/simstep.txt"
  sleep "$wait"
  [ "$shot" != - ] && to 60 xcrun simctl io "$UDID" screenshot --type=png "$OUT/$TAG-$shot.png" >/dev/null 2>&1
done
sleep 2
echo "$(date +%T) Rundgang fertig"
grep -a -E 'SIMTEST (INFO|STIL|TON|SEITE|SPIEL|MESS|MESSENDE|READY|ONLINE|TUT|LEISTUNG|WURF|TEILEN|GOOGLE|ERR|FEHLT|FERTIG)|Fatal|crash' "$LOG" | sed 's/\r//; s/^.*SIMTEST/SIMTEST/' | tee "$OUT/$TAG-kurz.txt"
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
kill "$LP" 2>/dev/null || true
echo "$DT: $(ls "$OUT"/$TAG-*.png 2>/dev/null | wc -l | tr -d ' ') Bilder, $(grep -a -c 'SIMTEST ERR' "$LOG") JS-Fehler, $(grep -a -c 'SIMTEST FERTIG' "$LOG") × fertig"
