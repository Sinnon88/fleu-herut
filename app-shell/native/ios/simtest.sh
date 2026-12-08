#!/bin/bash
# Test-Build im iPhone-Simulator starten (großes iPhone, kleines iPhone, iPad) und Schritt für Schritt steuern:
# Der Mac schreibt den nächsten Schritt in simstep.txt im App-Paket, wartet und macht dann das Foto.
# Ergebnis: Fotos + Protokoll in $OUT. Läuft im Ordner app-shell auf dem Mac-Runner.
set -uo pipefail
OUT="${OUT:-$GITHUB_WORKSPACE/out/simtest}"; mkdir -p "$OUT"
BUNDLE=shop.bosselstuuv.fleuherut
APP=$(find "$RUNNER_TEMP/dd/Build/Products" -maxdepth 2 -name 'App.app' -path '*iphonesimulator*' | head -1)
[ -n "$APP" ] || { echo "::error::App.app für den Simulator fehlt"; exit 1; }

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c "
import json, sys
r = [x for x in json.load(sys.stdin)['runtimes'] if x.get('platform') == 'iOS' and x.get('isAvailable')]
r.sort(key=lambda x: [int(p) for p in x['version'].split('.')])
print(r[-1]['identifier'] if r else '')")
[ -n "$RUNTIME" ] || { echo "::error::keine iOS-Simulator-Laufzeit"; exit 1; }
echo "Laufzeit: $RUNTIME"
TYPES=$(xcrun simctl list devicetypes)
pick() { for n in "$@"; do if grep -q "^$n (" <<< "$TYPES"; then echo "$n"; return; fi; done; }
DEVS=("$(pick 'iPhone 18 Pro Max' 'iPhone 17 Pro Max' 'iPhone 16 Pro Max')"
      "$(pick 'iPhone SE (3rd generation)' 'iPhone 16e' 'iPhone 13 mini')"
      "$(pick 'iPad Pro 13-inch (M6)' 'iPad Pro 13-inch (M5)' 'iPad Pro 13-inch (M4)' 'iPad Air 13-inch (M4)' 'iPad Air 13-inch (M3)')")

# Aktion  Wert  Foto  Wartezeit(s)   („deeplink“ macht der Mac selbst, „-“ = nichts)
STEPS=(
  "info - 01-hauptmenue 6"
  "click bSettings 02-einstellungen 3"   "home - - 2"
  "click bRules 03-regeln 3"             "home - - 2"
  "click bShop 04-shop 3"                "home - - 2"
  "click bBest 05-bestenliste 4"         "home - - 2"
  "click bOnline 06-gegen-freunde 3"     "home - - 2"
  "click bClubs 07-verein 3"             "home - - 2"
  "click bFeedback 08-feedback 3"        "home - - 2"
  "click bEM 09-einzelmeisterschaft 3"   "home - - 2"
  "game - 10-spiel-zielen 7"
  "throws 3 11-spiel-nach-wuerfen 17"
  "home - - 2"
  "sound - - 11"
  "done - - 2"
  "google - 12-google-anmeldung 8"
)

declare -a UDIDS
i=0
for DT in "${DEVS[@]}"; do
  i=$((i + 1)); [ -n "$DT" ] || continue
  UDIDS[$i]=$(xcrun simctl create "fh-$i" "$DT" "$RUNTIME"); xcrun simctl boot "${UDIDS[$i]}" &
done
wait; echo "$(date +%T) Simulatoren gestartet"

i=0
for DT in "${DEVS[@]}"; do
  i=$((i + 1)); [ -n "$DT" ] || continue
  TAG="$i-$(tr ' ()' '-' <<< "$DT" | tr -s '-' | sed 's/-$//')"
  echo "::group::$DT"
  UDID=${UDIDS[$i]}
  xcrun simctl bootstatus "$UDID" -b >/dev/null; echo "$(date +%T) bereit"
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 >/dev/null 2>&1 || true
  xcrun simctl install "$UDID" "$APP"
  AD=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" app)
  PUB=$(dirname "$(find "$AD" -name simtest.js -maxdepth 3 | head -1)")
  [ -d "$PUB" ] || { echo "::error::Spiel-Ordner im App-Paket nicht gefunden"; ls -R "$AD" | head -40; exit 1; }
  echo "0 noop" > "$PUB/simstep.txt"
  LOG="$OUT/$TAG.log"
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" > "$LOG" 2>&1 &
  LP=$!
  t0=$SECONDS; while (( SECONDS - t0 < 60 )) && ! grep -a -q 'SIMTEST READY' "$LOG"; do sleep 1; done
  if ! grep -a -q 'SIMTEST READY' "$LOG"; then
    echo "$(date +%T) App meldet sich nicht – starte sie neu"; kill "$LP" 2>/dev/null
    xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" >> "$LOG" 2>&1 &
    LP=$!; t0=$SECONDS; while (( SECONDS - t0 < 60 )) && ! grep -a -q 'SIMTEST READY' "$LOG"; do sleep 1; done
  fi
  sleep 4
  n=0
  for st in "${STEPS[@]}"; do
    read -r act arg shot wait <<< "$st"; n=$((n + 1))
    if [ "$act" = deeplink ]; then
      xcrun simctl openurl "$UDID" "shop.bosselstuuv.fleuherut://login#error=access_denied&error_description=Simulator-Test" || echo "openurl ging nicht"
    else
      [ "$arg" = - ] && arg=""
      echo "$n $act $arg" > "$PUB/simstep.txt"
    fi
    sleep "$wait"
    [ "$shot" != - ] && xcrun simctl io "$UDID" screenshot --type=png "$OUT/$TAG-$shot.png" >/dev/null 2>&1
  done
  sleep 2; echo "$(date +%T) fertig"
  grep -a -E 'SIMTEST (INFO|STIL|TON|SEITE|SPIEL|GOOGLE|BROWSER|ERR|FEHLT|FERTIG)|Fatal|crash' "$LOG" | sed 's/\r//' | tee "$OUT/$TAG-kurz.txt"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  kill "$LP" 2>/dev/null || true
  # Herunterfahren dauert auf dem Runner sehr lange – der Runner wird ohnehin verworfen
  echo "::endgroup::"
  echo "$DT: $(ls "$OUT"/$TAG-*.png 2>/dev/null | wc -l | tr -d ' ') Bilder, $(grep -a -c 'SIMTEST ERR' "$LOG") JS-Fehler, $(grep -a -c 'SIMTEST FERTIG' "$LOG") × fertig"
done
