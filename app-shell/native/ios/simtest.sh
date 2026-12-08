#!/bin/bash
# Test-Build im iPhone-Simulator starten (großes iPhone, kleines iPhone, iPad), Rundgang aus simtest.js abwarten,
# Bildschirmfotos und Protokoll nach $OUT schreiben. Läuft im Ordner app-shell auf dem Mac-Runner.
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
DEVS=("$(pick 'iPhone 17 Pro Max' 'iPhone 16 Pro Max' 'iPhone 15 Pro Max')"
      "$(pick 'iPhone SE (3rd generation)' 'iPhone 16e' 'iPhone 13 mini')"
      "$(pick 'iPad Pro 13-inch (M5)' 'iPad Pro 13-inch (M4)' 'iPad Air 13-inch (M3)' 'iPad Air 13-inch (M2)')")

i=0
for DT in "${DEVS[@]}"; do
  [ -n "$DT" ] || continue
  i=$((i + 1)); TAG="$i-$(tr ' ()' '-' <<< "$DT" | tr -s '-' | sed 's/-$//')"
  echo "::group::$DT"
  UDID=$(xcrun simctl create "fh-$i" "$DT" "$RUNTIME")
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 >/dev/null 2>&1 || true
  xcrun simctl install "$UDID" "$APP"
  LOG="$OUT/$TAG.log"
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" > "$LOG" 2>&1 &
  LP=$!
  done_shots=" "; dl=""; t0=$SECONDS; last=0
  while (( SECONDS - t0 < 420 )); do
    for s in $(grep -a -o 'SIMTEST SHOT [0-9A-Za-z_-]*' "$LOG" 2>/dev/null | awk '{print $3}'); do
      case "$done_shots" in *" $s "*) ;; *)
        xcrun simctl io "$UDID" screenshot --type=png "$OUT/$TAG-$s.png" >/dev/null 2>&1; done_shots="$done_shots$s "; last=$SECONDS;;
      esac
    done
    if [ -z "$dl" ] && grep -a -q 'SIMTEST DO deeplink' "$LOG"; then
      dl=1; xcrun simctl openurl "$UDID" "shop.bosselstuuv.fleuherut://login#error=access_denied&error_description=Simulator-Test" || echo "openurl ging nicht"
    fi
    grep -a -q 'SIMTEST FERTIG' "$LOG" && break
    # kommt gar nichts aus der Konsole: alle 15 s ein Foto, damit man trotzdem etwas sieht
    if ! grep -a -q 'SIMTEST' "$LOG" && (( SECONDS - last >= 15 )); then
      xcrun simctl io "$UDID" screenshot --type=png "$OUT/$TAG-zeit-$((SECONDS - t0))s.png" >/dev/null 2>&1; last=$SECONDS
    fi
    sleep 0.5
  done
  grep -a -E 'SIMTEST|⚡️.*(error|ERROR|Error)|Fatal|crash' "$LOG" | sed 's/\r//' | head -80
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  kill "$LP" 2>/dev/null || true
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1; xcrun simctl delete "$UDID" >/dev/null 2>&1
  echo "::endgroup::"
  echo "$DT: $(ls "$OUT"/$TAG-*.png 2>/dev/null | wc -l | tr -d ' ') Bilder, $(grep -a -c 'SIMTEST ERR' "$LOG") JS-Fehler, $(grep -a -c 'SIMTEST FERTIG' "$LOG") × fertig"
done
ls -la "$OUT"
