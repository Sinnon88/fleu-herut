# Google-Play-Version: Versionsnummer setzen und mit dem Upload-Schlüssel signieren.
# Läuft nur im Release-Schritt von .github/workflows/android.yml.
# Erwartet: FLEU_VCODE, FLEU_VNAME, FLEU_KEYSTORE (Pfad), FLEU_KEYSTORE_PW
import os, re, sys

p = 'android/app/build.gradle'
s = open(p, encoding='utf-8').read()

vcode = int(os.environ['FLEU_VCODE'])
vname = os.environ['FLEU_VNAME']
ks = os.environ['FLEU_KEYSTORE']

s, n1 = re.subn(r'versionCode\s+\d+', f'versionCode {vcode}', s, count=1)
s, n2 = re.subn(r'versionName\s+"[^"]*"', f'versionName "{vname}"', s, count=1)
if not (n1 and n2):
    sys.exit('versionCode/versionName in build.gradle nicht gefunden')

if 'signingConfigs {' not in s:
    block = (
        '    signingConfigs {\n'
        '        release {\n'
        f'            storeFile file("{ks}")\n'
        '            storePassword System.getenv("FLEU_KEYSTORE_PW")\n'
        '            keyAlias "upload"\n'
        '            keyPassword System.getenv("FLEU_KEYSTORE_PW")\n'
        '        }\n'
        '    }\n'
    )
    i = s.find('    buildTypes {')
    if i < 0:
        sys.exit('buildTypes in build.gradle nicht gefunden')
    s = s[:i] + block + s[i:]
    j = s.find('release {', s.find('    buildTypes {'))
    if j < 0:
        sys.exit('buildTypes.release in build.gradle nicht gefunden')
    j += len('release {')
    s = s[:j] + '\n            signingConfig signingConfigs.release' + s[j:]

open(p, 'w', encoding='utf-8').write(s)
print(f'Release-Signatur eingetragen · versionCode {vcode} · versionName {vname}')
