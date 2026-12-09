# Fleu herut! als App (Capacitor)

Die App ist eine Hülle um dasselbe Spiel wie im Browser (index.html aus dem Hauptordner).
Gebaut wird in der Cloud über GitHub Actions – auf dem eigenen PC muss nichts installiert werden.

## Android-Test-App (jetzt schon)
1. GitHub → Repo **Sinnon88/fleu-herut** → Reiter **Actions** → „Android-Test-App“.
2. Läuft automatisch nach jeder neuen Spiel-Version; sonst rechts **Run workflow**.
3. Nach ca. 2 Minuten liegt die neue Version unter der festen Adresse https://github.com/Sinnon88/fleu-herut/releases/download/android-test/fleu-herut-test.apk (alternativ in Actions unter „Artifacts“).
4. Die `.apk` aufs Android-Handy schicken, antippen, „Aus unbekannten Quellen installieren“ erlauben.

Das ist eine Test-Version (nicht signiert für den Store).

## Google-Play-Version (.aab)
Derselbe Ablauf baut zusätzlich eine mit dem **Upload-Schlüssel** signierte `.aab` – sobald diese zwei Secrets im Repo hinterlegt sind (GitHub → Settings → Secrets and variables → Actions):
- `PLAY_UPLOAD_KEYSTORE` – der Schlüssel als Base64-Text
- `PLAY_UPLOAD_PASSWORD` – das Passwort dazu (Alias im Schlüssel: `upload`)

Fertige Datei: https://github.com/Sinnon88/fleu-herut/releases/download/play-release/fleu-herut-play.aab (daneben `build-info.txt` mit Version und Zertifikat).
- `versionCode` = Versionsstempel `FLEU_APP` als JJMMTTSS (z. B. 26120322) – steigt mit jeder Spiel-Version automatisch.
- `versionName` = die Spiel-Version aus der letzten Commit-Nachricht (z. B. 18.8).
- Google signiert die App beim Ausliefern selbst (Play App Signing). Geht der Upload-Schlüssel verloren, kann er über den Play-Support ersetzt werden – trotzdem die Sicherung gut aufbewahren.

## iPhone (TestFlight)
Läuft seit 08.12.2026 automatisch: GitHub → Actions → „iPhone-App (TestFlight)“ (bei jeder neuen Spiel-Version, sonst rechts **Run workflow**).
- Mac in der Cloud (neuestes Xcode), Capacitor-Projekt wird jedes Mal frisch erzeugt (`native/ios/patch.py`: Hochformat auf dem iPhone, Deep-Link, Version).
- Signiert wird über die Apple-Cloud-Signierung mit dem App-Store-Connect-API-Schlüssel (Team-Schlüssel „GitHub Build“, Rolle Admin), danach Upload zu App Store Connect (`native/ios/build.sh`). Ein eigener Mac oder ein Zertifikat zum Hochladen ist nicht nötig.
- Secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (Inhalt der .p8-Datei). Team-ID J6L4YL248D steht im Workflow.
- Version = Spiel-Version (z. B. 18.26), Build-Nummer = versionCode wie bei Android + Lauf-Nummer (z. B. 30491790.3).
- Die fertige .ipa liegt zusätzlich unter „Artifacts“ des Laufs (14 Tage).
- „Mit Apple anmelden“ (ab v18.28): eigenes kleines Plugin `FleuApple` (in `patch.py`, Swift) zeigt das Apple-Fenster und das offizielle Knopfbild; Berechtigung steht in `App/App.entitlements` und wird in `build.sh` vor dem Export ins Archiv übernommen. Anmeldung bei Supabase per `grant_type=id_token` (Anbieter Apple, Client-ID = App-Kennung). Beim Löschen eines Apple-Kontos widerruft die Supabase-Funktion `apple-revoke` die Verbindung bei Apple.
- Mac-Runner: `xcode-27` (Xcode 27); Simulator-Test: Workflow „iPhone-Simulator-Test“.

## Kennung der App
`shop.bosselstuuv.fleuherut` – kann bis zum ersten Store-Upload noch geändert werden, danach nie mehr.
