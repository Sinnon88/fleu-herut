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

## iPhone (später)
Braucht das Apple-Entwicklerkonto (D-U-N-S). Dann: macOS-Build in der Cloud (GitHub Actions oder Codemagic) mit Zertifikat und Provisioning-Profil, Upload zu TestFlight.

## Kennung der App
`shop.bosselstuuv.fleuherut` – kann bis zum ersten Store-Upload noch geändert werden, danach nie mehr.
