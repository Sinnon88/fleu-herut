# Fleu herut! als App (Capacitor)

Die App ist eine Hülle um dasselbe Spiel wie im Browser (index.html aus dem Hauptordner).
Gebaut wird in der Cloud über GitHub Actions – auf dem eigenen PC muss nichts installiert werden.

## Android-Test-App (jetzt schon)
1. GitHub → Repo **Sinnon88/fleu-herut** → Reiter **Actions** → „Android-Test-App“.
2. Läuft automatisch nach jeder neuen Spiel-Version; sonst rechts **Run workflow**.
3. Nach ca. 5–8 Minuten unten bei **Artifacts** „fleu-herut-android-test“ herunterladen und entpacken.
4. Die `.apk` aufs Android-Handy schicken, antippen, „Aus unbekannten Quellen installieren“ erlauben.

Das ist eine Test-Version (nicht signiert für den Store). Für Google Play kommt später eine signierte `.aab` dazu (Upload-Schlüssel).

## iPhone (später)
Braucht das Apple-Entwicklerkonto (D-U-N-S). Dann: macOS-Build in der Cloud (GitHub Actions oder Codemagic) mit Zertifikat und Provisioning-Profil, Upload zu TestFlight.

## Kennung der App
`shop.bosselstuuv.fleuherut` – kann bis zum ersten Store-Upload noch geändert werden, danach nie mehr.
