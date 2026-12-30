#!/bin/bash
# iPhone-App bauen, mit Apple-Cloud-Signierung signieren und zu TestFlight hochladen.
# Läuft auf dem Mac-Runner von GitHub. Braucht: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (Secrets), TEAM_ID,
# FLEU_VNAME (z. B. 18.26) und FLEU_BUILD (z. B. 30491790.12).
set -uo pipefail
T="${RUNNER_TEMP:-/tmp}"
cd "$(dirname "$0")/../../ios/App" || exit 1

# --- API-Schlüssel (.p8) aus dem Secret: Zeilenumbrüche von Windows entfernen, Kopf/Fuß ergänzen falls beim Kopieren verloren
KEY="$T/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_KEY_P8" | tr -d '\r' > "$KEY"
if ! grep -q 'BEGIN PRIVATE KEY' "$KEY"; then
  { echo '-----BEGIN PRIVATE KEY-----'; tr -d ' \n' < "$KEY" | fold -w 64; echo; echo '-----END PRIVATE KEY-----'; } > "$KEY.tmp" && mv "$KEY.tmp" "$KEY"
fi
chmod 600 "$KEY"
mkdir -p ~/.appstoreconnect/private_keys && cp "$KEY" ~/.appstoreconnect/private_keys/

WS=$(ls -d *.xcworkspace 2>/dev/null | head -1)
if [ -n "$WS" ]; then SRC=(-workspace "$WS"); else SRC=(-project App.xcodeproj); fi
SCHEME=App
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
SET=(MARKETING_VERSION="$FLEU_VNAME" CURRENT_PROJECT_VERSION="$FLEU_BUILD" DEVELOPMENT_TEAM="$TEAM_ID")
ARCH="$T/App.xcarchive"; OUT="$T/export"
ENT="App/App.entitlements"   # von patch.py angelegt (Mit Apple anmelden)

opts() {   # $1 = export | upload
  cat > "$T/export-$1.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>$1</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
}
opts export; opts upload

archive() {   # $1 = unsigned | signed
  rm -rf "$ARCH"
  echo "::group::Archiv ($1)"
  if [ "$1" = unsigned ]; then
    xcodebuild "${SRC[@]}" -scheme "$SCHEME" -configuration Release -destination 'generic/platform=iOS' \
      -archivePath "$ARCH" "${SET[@]}" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet archive
  else
    xcodebuild "${SRC[@]}" -scheme "$SCHEME" -configuration Release -destination 'generic/platform=iOS' \
      -archivePath "$ARCH" "${SET[@]}" CODE_SIGN_STYLE=Automatic "${AUTH[@]}" -quiet archive
  fi
  local rc=$?
  # Weg A: das Archiv ist unsigniert, also fehlen ihm die Berechtigungen (z. B. „Mit Apple anmelden“).
  # Vorläufig ohne Zertifikat signieren („-“), damit sie drinstehen – Apple signiert beim Export richtig nach.
  if [ "$1" = unsigned ] && [ $rc = 0 ] && [ -f "$ENT" ]; then
    local app; app=$(ls -d "$ARCH"/Products/Applications/*.app 2>/dev/null | head -1)
    if [ -n "$app" ]; then
      find "$app" -depth \( -name '*.framework' -o -name '*.dylib' -o -name '*.appex' \) -print0 | xargs -0 -I{} codesign --force --sign - --timestamp=none {}
      codesign --force --sign - --timestamp=none --entitlements "$ENT" "$app" && echo "Berechtigungen ins Archiv übernommen: $ENT" || rc=1
    fi
  fi
  echo "::endgroup::"; return $rc
}
export_ipa() {
  rm -rf "$OUT"
  echo "::group::Export mit Apple-Cloud-Signierung"
  xcodebuild -exportArchive -archivePath "$ARCH" -exportPath "$OUT" -exportOptionsPlist "$T/export-export.plist" "${AUTH[@]}"
  local rc=$?; echo "::endgroup::"; return $rc
}
check_ipa() {   # signiert, mit App-Kennung und richtigem Team?
  IPA=$(ls "$OUT"/*.ipa 2>/dev/null | head -1); [ -n "$IPA" ] || return 1
  rm -rf "$T/ipa"; unzip -q -o "$IPA" -d "$T/ipa"
  local app; app=$(ls -d "$T"/ipa/Payload/*.app | head -1)
  codesign -d --entitlements - --xml "$app" > "$T/ent.xml" 2>/dev/null
  plutil -p "$T/ent.xml" 2>/dev/null || cat "$T/ent.xml"
  grep -q "$TEAM_ID.shop.bosselstuuv.fleuherut" "$T/ent.xml" || return 1
  if [ -f "$ENT" ] && grep -q applesignin "$ENT" && ! grep -q applesignin "$T/ent.xml"; then
    echo "::warning::In der signierten App fehlt die Berechtigung „Mit Apple anmelden“."; return 1
  fi
  # ohne diese Berechtigung gibt Apple kein Push-Token heraus (v18.44). Weg B lässt Xcode sie bei Apple für die App-Kennung einschalten.
  if [ "$(plutil -extract aps-environment raw "$T/ent.xml" 2>/dev/null)" != production ]; then
    echo "::warning::In der signierten App fehlt die Berechtigung für Push-Nachrichten."; [ "${PUSH_EGAL:-}" = 1 ] || return 1
  fi
  # ohne diese Texte stürzt die App bei „Foto aufnehmen“ bzw. „Bild sichern“ ab (Apple-Ablehnung 12.12.2026)
  local k
  for k in NSCameraUsageDescription NSPhotoLibraryUsageDescription NSPhotoLibraryAddUsageDescription; do
    plutil -extract "$k" raw "$app/Info.plist" >/dev/null 2>&1 || { echo "::error::In der Info.plist der App fehlt $k."; return 1; }
    echo "$k: $(plutil -extract "$k" raw "$app/Info.plist")"
  done
}

ok=0
if archive unsigned && export_ipa && check_ipa; then ok=1
else
  echo "::warning::Weg A (Archiv ohne Signatur) hat nicht geklappt – versuche Weg B (Archiv mit automatischer Signierung)."
  if archive signed && export_ipa && PUSH_EGAL=1 check_ipa; then ok=1; fi
fi
[ "$ok" = 1 ] || { echo "::error::Signieren/Exportieren fehlgeschlagen (Log oben)."; exit 1; }

mkdir -p "$GITHUB_WORKSPACE/out"
cp "$IPA" "$GITHUB_WORKSPACE/out/fleu-herut-ios.ipa"
echo "IPA: $(du -h "$IPA" | cut -f1) · Version $FLEU_VNAME ($FLEU_BUILD)"

echo "::group::Upload zu App Store Connect / TestFlight"
if xcrun altool --upload-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" --output-format normal; then
  echo "::endgroup::"; echo "Hochgeladen mit altool."
else
  echo "::endgroup::"; echo "::warning::altool ging nicht – lade direkt über xcodebuild hoch."
  xcodebuild -exportArchive -archivePath "$ARCH" -exportPath "$T/upload" -exportOptionsPlist "$T/export-upload.plist" "${AUTH[@]}" || exit 1
  echo "Hochgeladen mit xcodebuild."
fi
