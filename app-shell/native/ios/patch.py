# iPhone-Projekt nach „npx cap add ios“ anpassen (läuft im Ordner app-shell auf dem Mac-Runner)
# - Version und Build-Nummer, Hochformat auf dem iPhone (iPad dreht frei)
# - Deep-Link shop.bosselstuuv.fleuherut://login (Rückweg vom Google-Login)
# - keine eigene Verschlüsselung (spart die Exportfrage bei jedem Build), Statusleiste aus
import glob, os, plistlib, re

SCHEME = 'shop.bosselstuuv.fleuherut'
VNAME = os.environ.get('FLEU_VNAME', '1.0')
BUILD = os.environ.get('FLEU_BUILD', '1')

cands = glob.glob('ios/App/App/Info.plist') or [
    p for p in glob.glob('ios/App/**/Info.plist', recursive=True)
    if not re.search(r'(Pods|SourcePackages|/build/|\.build|Tests|CapApp-SPM)', p)]
if not cands:
    raise SystemExit('Info.plist nicht gefunden')
p = cands[0]
with open(p, 'rb') as f:
    d = plistlib.load(f)

d['CFBundleDisplayName'] = 'Fleu herut!'
d['CFBundleShortVersionString'] = VNAME
d['CFBundleVersion'] = BUILD
d['UISupportedInterfaceOrientations'] = ['UIInterfaceOrientationPortrait']
d['UISupportedInterfaceOrientations~ipad'] = [
    'UIInterfaceOrientationPortrait', 'UIInterfaceOrientationPortraitUpsideDown',
    'UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight']
d['ITSAppUsesNonExemptEncryption'] = False
d['UIStatusBarHidden'] = True
types = d.setdefault('CFBundleURLTypes', [])
if not any(SCHEME in (t.get('CFBundleURLSchemes') or []) for t in types):
    types.append({'CFBundleURLName': SCHEME, 'CFBundleURLSchemes': [SCHEME]})

with open(p, 'wb') as f:
    plistlib.dump(d, f)
print('Info.plist:', p)
for k in ('CFBundleIdentifier', 'CFBundleDisplayName', 'CFBundleShortVersionString', 'CFBundleVersion',
          'UISupportedInterfaceOrientations', 'CFBundleURLTypes', 'ITSAppUsesNonExemptEncryption'):
    print(' ', k, '=', d.get(k))

# Erzeugt Xcode Teile der Info.plist aus Build-Einstellungen, würden diese das Hochformat überschreiben
for pbx in glob.glob('ios/App/*.xcodeproj/project.pbxproj'):
    s = open(pbx, encoding='utf-8').read()
    n = re.sub(r'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = [^;]*;',
               'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = UIInterfaceOrientationPortrait;', s)
    if n != s:
        open(pbx, 'w', encoding='utf-8').write(n)
        print('Hochformat auch in', pbx)
    for m in sorted(set(re.findall(r'(?:CODE_SIGN_STYLE|DEVELOPMENT_TEAM|TARGETED_DEVICE_FAMILY|IPHONEOS_DEPLOYMENT_TARGET|GENERATE_INFOPLIST_FILE) = [^;]*;', n))):
        print(' ', m)
