# Rückweg vom Google-Login in die App: shop.bosselstuuv.fleuherut://login#access_token=…
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
f = '''
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="shop.bosselstuuv.fleuherut" android:host="login" />
            </intent-filter>
        '''
if 'android:scheme="shop.bosselstuuv.fleuherut"' not in s:
    i = s.index('</activity>')
    s = s[:i] + f + s[i:]
    open(p, 'w', encoding='utf-8').write(s)
print('Deep-Link eingetragen')

# v18.25: Vibration (Einstellung „Vibration bei Aufprall & Graben“) – die WebView braucht dafür die Berechtigung VIBRATE
# (normale Berechtigung, keine Abfrage beim Nutzer, keine Angabe in der Datensicherheit nötig)
s = open(p, encoding='utf-8').read()
if 'android.permission.VIBRATE' not in s:
    i = s.index('<application')
    s = s[:i] + '<uses-permission android:name="android.permission.VIBRATE" />\n    ' + s[i:]
    open(p, 'w', encoding='utf-8').write(s)
print('Vibration erlaubt')

# v18.30: Käufe über Google Play – Plugin FleuStore (FleuStorePlugin.java) und Play Billing Library.
# Die Bibliothek bringt die Berechtigung com.android.vending.BILLING selbst mit (Manifest wird zusammengeführt).
import re, shutil, sys
shutil.copy('native/android/FleuStorePlugin.java', 'android/app/src/main/java/shop/bosselstuuv/fleuherut/FleuStorePlugin.java')
g = 'android/app/build.gradle'
s = open(g, encoding='utf-8').read()
if 'com.android.billingclient:billing' not in s:
    s, n = re.subn(r'(?m)^dependencies \{', 'dependencies {\n    implementation "com.android.billingclient:billing:8.3.0"', s, count=1)
    if not n:
        sys.exit('dependencies-Block in app/build.gradle nicht gefunden')
    open(g, 'w', encoding='utf-8').write(s)
print('Google-Play-Käufe (Billing 8.3.0 + FleuStore) eingetragen')

# v18.31: „Ergebnis teilen“ / „Bild speichern“ – Plugin FleuShare mit eigenem FileProvider (Bild aus dem Cache teilen)
import os
shutil.copy('native/android/FleuSharePlugin.java', 'android/app/src/main/java/shop/bosselstuuv/fleuherut/FleuSharePlugin.java')
os.makedirs('android/app/src/main/res/xml', exist_ok=True)
open('android/app/src/main/res/xml/fleu_teilen.xml', 'w', encoding='utf-8').write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<paths xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <cache-path name="teilen" path="teilen/" />\n'
    '</paths>\n')
s = open(p, encoding='utf-8').read()
if 'FleuSharePlugin$Provider' not in s:
    prov = ('        <provider android:name=".FleuSharePlugin$Provider" android:authorities="${applicationId}.teilen" '
            'android:exported="false" android:grantUriPermissions="true">\n'
            '            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/fleu_teilen" />\n'
            '        </provider>\n    ')
    i = s.rindex('</application>')
    s = s[:i] + prov + s[i:]
    open(p, 'w', encoding='utf-8').write(s)
print('Teilen/Speichern (FleuShare) eingetragen')

# v18.44: Push-Nachrichten – Plugin FleuPush, Dienst FleuPushService, Firebase Cloud Messaging.
# Ohne google-services.json: Die Kennungen kommen zur Laufzeit vom Server, und erst, wenn jemand Benachrichtigungen einschaltet.
# auto_init aus, damit Firebase bei allen anderen nichts tut.
for f in ('FleuPushPlugin.java', 'FleuPushService.java'):
    shutil.copy('native/android/' + f, 'android/app/src/main/java/shop/bosselstuuv/fleuherut/' + f)
BILDER = [('drawable-nodpi', f'push_{n}.webp') for n in ('platz', 'em', 'zurueck', 'hand', 'i_platz', 'i_em', 'i_kugel', 'i_kauf')]
for ordner, datei in [('raw', 'kasse.ogg'), ('drawable', 'ic_fleu_kasse.xml'), ('drawable', 'ic_fleu_kugel.xml')] + BILDER:
    os.makedirs('android/app/src/main/res/' + ordner, exist_ok=True)
    shutil.copy('native/android/res/' + datei, f'android/app/src/main/res/{ordner}/{datei}')
s = open(g, encoding='utf-8').read()
if 'com.google.firebase:firebase-messaging' not in s:
    s = re.sub(r'(?m)^dependencies \{', 'dependencies {\n    implementation "com.google.firebase:firebase-messaging:26.0.3"', s, count=1)
    open(g, 'w', encoding='utf-8').write(s)
s = open(p, encoding='utf-8').read()
if 'FleuPushService' not in s:
    dienst = ('        <service android:name=".FleuPushService" android:exported="false">\n'
              '            <intent-filter>\n'
              '                <action android:name="com.google.firebase.MESSAGING_EVENT" />\n'
              '            </intent-filter>\n'
              '        </service>\n'
              '        <meta-data android:name="firebase_messaging_auto_init_enabled" android:value="false" />\n    ')
    i = s.rindex('</application>')
    s = s[:i] + dienst + s[i:]
    i = s.index('<application')
    s = s[:i] + '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n    ' + s[i:]
    open(p, 'w', encoding='utf-8').write(s)
print('Push-Nachrichten (Firebase Cloud Messaging 26.0.3 + FleuPush) eingetragen')
