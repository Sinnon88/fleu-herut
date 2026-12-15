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
