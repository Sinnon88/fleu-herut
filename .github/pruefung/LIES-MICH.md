# Wie das Spiel geprüft wird

1. **Ohne Mac, von selbst** („Spiel-Prüfung ohne Mac“): bei jeder Änderung auf einem Zweig, etwa 7 Minuten.
   Der lange Rundgang in WebKit in den Größen gross, klein und ipad, dazu 120 Zufallsstrecken auf Fehler in Karte und Gebäuden.
2. **Kurz im iPhone-Simulator** (Normalfall): Actions → iPhone-Simulator-Test → Run workflow, eigener Zweig, Umfang „kurz“.
   Zwei Geräte. Start, Ton, Bildrate, ein Wurf, Apple-Anmeldung, Karten, Gebäude, Hauptsponsoren.
3. **Lang im iPhone-Simulator**: einmal direkt vor dem Einreichen, Umfang „lang“. Drei Geräte, alle Seiten, Einführung, ganze Partie.

Nach dem Zusammenführen auf main läuft der kurze Test nur, wenn genau dieser Stand noch nicht bestanden hat.
**Sparmodus, sobald das Repository privat ist** (dann kosten die Minuten Geld, vorher ändert sich nichts):
- Ohne Mac läuft von selbst nur die Größe gross, dazu alle 120 Strecken. Alle drei Größen: Actions → Spiel-Prüfung ohne Mac → Run workflow.
- „kurz“ im iPhone-Simulator nimmt nur das große iPhone, „lang“ weiter alle drei Geräte.
- Nach dem Zusammenführen auf main startet kein iPhone-Test von selbst. Fehlt er noch, steht eine Warnung im Lauf.

Bekommt GitHub keinen freien Mac, fordert „Mac nochmal anfordern“ von selbst neue an.

- Schritte: `app-shell/native/ios/simtest-kurz.txt` und `simtest-lang.txt`, beide Prüfungen lesen dieselben Dateien.
- Neue Karte: `karte Nummer:Länge:Wetter:Ort` mit Ort `markt`, `turm`, `hof`, `haus`, `start` oder `weit` (`simtest-karten.js`).
  Neues Gebäude eines Hauptsponsors: dort in `ort()` und `fehlend()` ergänzen und in beide Listen aufnehmen.
- Auf dem eigenen Rechner: `bash app-shell/native/ios/simtest-packen.sh`, dann
  `node .github/pruefung/rundgang.js webkit gross kurz` oder `node .github/pruefung/strecken.js 0 30`.
- `grafik.js`: Hänger beim Rauszoomen im Wurf und beim schnellen Zoomen, mit nachgeahmtem Grafikchip. `tempo.js` sieht den Grafikteil nicht: Malt ein zweiter Rechenkern mit dem Chip, wartet das Bild auf ihn (S24, 31.12.2026).
- `maler.js`: Der zweite Rechenkern (18.44) muss laufen, auch mit der Inhaltsrichtlinie aus `version.js`, und dieselben Kacheln malen wie das Spiel selbst (Chromium, dazu Safari-Technik auf einem Mac). Im Rundgang ohne Mac ist er aus, weil WebKit unter Linux mit ihm abstürzt. Im iPhone-Simulator prüft ihn der Schritt `maler`.
- WebKit unter Linux ist nicht das echte Safari: Tempo, Apple-Anmeldung, Teilen und Käufe zeigt nur der Mac.

## Tempo: alt gegen neu („Tempo-Vergleich“)

Läuft von selbst bei jeder Änderung am Spiel auf einem Zweig. Die neue Fassung spielt gegen die letzte veröffentlichte aus `versionen/liste.json`, jeweils drei Mal abwechselnd, an einem gebremsten Handy-Nachbau.

- **GRÜN**: nicht langsamer. **GELB**: ansehen und erklären können. **ROT**: nicht einreichen.
- Szenen: `wurf`, `haupt` (Markt und Leuchtturm), `weit` (beim Rollen weit herausgezoomt, zählt neu gemalte Bodenkacheln; gemessen wird nur die Rechenzeit, nicht das Malen), `auto` (langsames Handy, die Schärfe-Automatik ist an), `online`, `netz` (Verbindung reißt still ab), von Hand dazu `dauer` (10 Minuten).
- Vor dem Einreichen einmal von Hand (Run workflow), zusätzlich mit einer älteren Fassung als „alt“: Viele kleine Verschlechterungen fallen gegen die letzte Version sonst nicht auf.
- `tempo-probe.js` prüft die Messung selbst: Jeder absichtlich eingebaute Fehler muss auffallen, alt gegen alt darf nicht rot sein. Läuft bei jeder Änderung an der Messung.
- Wird ein Ruckler gemeldet, den die Messung nicht sah: zuerst eine Szene oder Probe ergänzen, die ihn zeigt, dann beheben.
- **Sieht sie nicht**: Grafikchip und echte Auflösung, Wärme, Energiesparen, echte App-Hülle, echtes iPhone, volle Konten mit vielen Fotos. Dafür gibt es den Test auf echten Handys.

## Auf echten Handys messen

**In der App (ab 18.44)**: Admin-Konten sehen im Hauptmenü ganz unten „Ruckel-Test starten“. Er spielt gut eine Minute von allein, ohne Konto und ohne Server, und schickt den Bericht von selbst.
Bericht: Admin-Menü → Feedback, Text beginnt mit „RUCKELTEST“. Je Pause über 50 ms eine Zeile: Dauer, Stelle im Ablauf, Ursache (Code, Seite oder Chip). Geprüft von `ruckeltest.js`. „V“ am Ende heißt: hinter dem Ladebalken, also nicht zu sehen. Wie lange er stand, sagt die dritte Zeile.

`handytest.html` (nirgends verlinkt) im Browser des Handys öffnen: Das Spiel spielt von selbst, ohne Konto und ohne Server.
- **Vergleich** (4 Minuten): neue gegen alte Fassung auf demselben Handy, z. B. `handytest.html?neu=18.442&alt=18.43`.
- **Stresstest** (10 Minuten): lässt das Spiel mit der Zeit nach, wächst der Speicher, stürzt es ab?
- „An Bosselstuuv senden“ legt die Werte in der Tabelle `feedback` ab (Text beginnt mit `HANDYTEST`).
- iPhone: Modell von Hand eintragen (Safari verrät es nicht). Stromsparmodus begrenzt auf 30 Bilder je Sekunde, die Seite warnt davor.
- Gemessen wird im Browser, nicht in der Store-App. Die Technik ist dieselbe, das Tempo kann leicht abweichen.
- Die Seite selbst prüft „Handytest-Seite“ (`handytest-probe.js`) mit absichtlich eingebauten Fehlern.
