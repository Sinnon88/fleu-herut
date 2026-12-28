# Wie das Spiel geprüft wird

1. **Ohne Mac, von selbst** („Spiel-Prüfung ohne Mac“): bei jeder Änderung auf einem Zweig, etwa 7 Minuten.
   Der lange Rundgang in WebKit in den Größen gross, klein und ipad, dazu 120 Zufallsstrecken auf Fehler in Karte und Gebäuden.
2. **Kurz im iPhone-Simulator** (Normalfall): Actions → iPhone-Simulator-Test → Run workflow, eigener Zweig, Umfang „kurz“.
   Zwei Geräte. Start, Ton, Bildrate, ein Wurf, Apple-Anmeldung, Karten, Gebäude, Hauptsponsoren.
3. **Lang im iPhone-Simulator**: einmal direkt vor dem Einreichen, Umfang „lang“. Drei Geräte, alle Seiten, Einführung, ganze Partie.

Nach dem Zusammenführen auf main läuft der kurze Test nur, wenn genau dieser Stand noch nicht bestanden hat.
Bekommt GitHub keinen freien Mac, fordert „Mac nochmal anfordern“ von selbst neue an.

- Schritte: `app-shell/native/ios/simtest-kurz.txt` und `simtest-lang.txt`, beide Prüfungen lesen dieselben Dateien.
- Neue Karte: `karte Nummer:Länge:Wetter:Ort` mit Ort `markt`, `turm`, `hof`, `haus`, `start` oder `weit` (`simtest-karten.js`).
  Neues Gebäude eines Hauptsponsors: dort in `ort()` und `fehlend()` ergänzen und in beide Listen aufnehmen.
- Auf dem eigenen Rechner: `bash app-shell/native/ios/simtest-packen.sh`, dann
  `node .github/pruefung/rundgang.js webkit gross kurz` oder `node .github/pruefung/strecken.js 0 30`.
- WebKit unter Linux ist nicht das echte Safari: Tempo, Apple-Anmeldung, Teilen und Käufe zeigt nur der Mac.
