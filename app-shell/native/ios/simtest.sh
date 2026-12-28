#!/bin/bash
# Test der iPhone-App im Simulator – ein Gerät pro Lauf (GERAET = gross | klein | ipad).
# UMFANG = kurz (Normalfall) | lang (einmal direkt vor dem Einreichen); die Schritte stehen in simtest-kurz.txt und simtest-lang.txt.
# „simtest.sh vorab“ startet nur schon den Simulator, das geht nebenher, während die App noch gebaut wird.
# Der Mac schreibt den nächsten Schritt in simstep.txt im App-Paket, wartet und macht dann das Foto.
# Ergebnis: Fotos + Protokoll in $OUT. Läuft im Ordner app-shell auf dem Mac-Runner.
set -uo pipefail
GERAET="${GERAET:-gross}"; UMFANG="${UMFANG:-kurz}"
SIM="$RUNNER_TEMP/sim-$GERAET"
OUT="${OUT:-$GITHUB_WORKSPACE/out/simtest}"; mkdir -p "$OUT"
BUNDLE=shop.bosselstuuv.fleuherut
to() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }   # Befehl mit Zeitgrenze

vorab() {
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
  printf 'UDID=%q\nDT=%q\nRUNTIME=%q\n' "$UDID" "$DT" "$RUNTIME" > "$SIM.env"
  to 900 xcrun simctl boot "$UDID"; to 900 xcrun simctl bootstatus "$UDID" -b >/dev/null
  echo "$(date +%T) Simulator bereit"
}
if [ "${1:-}" = vorab ]; then vorab; exit; fi
APP=$(find "$RUNNER_TEMP/dd/Build/Products" -maxdepth 2 -name 'App.app' -path '*iphonesimulator*' | head -1)
[ -n "$APP" ] || { echo "::error::App.app für den Simulator fehlt"; exit 1; }
# Läuft der Simulator schon (vorab)? Dann nur noch warten, sonst jetzt starten
if [ -f "$SIM.pid" ]; then
  P=$(cat "$SIM.pid"); t0=$SECONDS; while kill -0 "$P" 2>/dev/null && (( SECONDS - t0 < 900 )); do sleep 1; done
  cat "$SIM.log"
fi
[ -f "$SIM.env" ] || vorab
. "$SIM.env"
xcrun simctl list devices booted | grep -q "$UDID" || { xcrun simctl boot "$UDID"; to 900 xcrun simctl bootstatus "$UDID" -b >/dev/null; }
TAG="$GERAET-$(tr ' ()' '-' <<< "$DT" | tr -s '-' | sed 's/-$//')"
echo "$(date +%T) Gerät: $DT · Laufzeit: $RUNTIME · Xcode: $(xcodebuild -version | head -1)"

# Warten je Schritt: „+2“ = bis das Spiel den Schritt gemeldet hat, dann 2 s; „20“ = genau 20 s (Zwischenbilder langer Abläufe);
# „bis:SPIEL_ende:300“ = bis „SPIEL ende“ im Protokoll steht, höchstens 300 s
SCHRITTE="native/ios/simtest-$UMFANG.txt"; [ -f "$SCHRITTE" ] || { echo "::error::$SCHRITTE fehlt"; exit 1; }
warte() { local muster=$1 max=$2 t0=$SECONDS; while (( SECONDS - t0 < max )); do grep -a -E -q "$muster" "$LOG" && return 0; sleep 0.3; done; return 1; }

echo "::group::Simulator starten"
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

n=0; FEHLER=0
while read -r act arg shot wait <&3; do
  case "$act" in ''|'#'*) continue;; esac
  n=$((n + 1)); [ "$arg" = - ] && arg=""
  s0=$SECONDS; echo "$n $act $arg" > "$PUB/simstep.txt"
  case "$wait" in
    +*) if warte "SIMTEST DONE $n([^0-9]|$)" 120; then sleep "${wait#+}"; else echo "::error::Schritt $n ($act $arg) meldet sich nicht"; FEHLER=1; fi;;
    bis:*) IFS=: read -r _ muster max <<< "$wait"; if warte "SIMTEST ${muster//_/ }" "$max"; then sleep 2; else echo "::error::„${muster//_/ }“ kam nicht in $max s"; FEHLER=1; fi;;
    *) sleep "$wait";;
  esac
  s1=$SECONDS; [ "$shot" != - ] && to 60 xcrun simctl io "$UDID" screenshot --type=png "$OUT/$TAG-$shot.png" >/dev/null 2>&1
  echo "$(date +%T) $n $act $arg · $((s1 - s0)) s, Foto $((SECONDS - s1)) s"
done 3< "$SCHRITTE"
sleep 2
echo "$(date +%T) Rundgang fertig"
grep -a -E 'SIMTEST (INFO|STIL|TON|SEITE|SPIEL|ONLINE|TUT|LEISTUNG|WURF|KARTE|MANGEL|TEILEN|GOOGLE|ERR|FEHLT|FERTIG)|Fatal|crash' "$LOG" | sed 's/\r//; s/^.*SIMTEST/SIMTEST/' | tee "$OUT/$TAG-kurz.txt"
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
kill "$LP" 2>/dev/null || true
echo "$DT: $(ls "$OUT"/$TAG-*.png 2>/dev/null | wc -l | tr -d ' ') Bilder, $(grep -a -c 'SIMTEST ERR' "$LOG") JS-Fehler, $(grep -a -c 'SIMTEST FERTIG' "$LOG") × fertig"
# Fehler nicht nur aufschreiben: der Lauf wird rot
SCHLECHT=$(grep -a -E 'SIMTEST (ERR|FEHLT|MANGEL)|ZU BREIT|RAGT RAUS' "$LOG" | sed 's/\r//; s/^.*SIMTEST/SIMTEST/' | head -20)
[ -z "$SCHLECHT" ] || { FEHLER=1; while IFS= read -r z; do echo "::error::$GERAET: $z"; done <<< "$SCHLECHT"; }
grep -a -q 'SIMTEST FERTIG' "$LOG" || { FEHLER=1; echo "::error::$GERAET: Rundgang nicht bis zum Ende gekommen"; }
exit $FEHLER
