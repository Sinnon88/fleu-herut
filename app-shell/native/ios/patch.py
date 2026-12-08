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

# Ränder an Kamera-Insel und Home-Leiste: Capacitor 9 legt die Webansicht mit .ignoresSafeArea() randlos an,
# dadurch meldet env(safe-area-inset-*) überall 0. Die App reicht die echten Ränder des Fensters deshalb als
# CSS-Variablen --safe-area-inset-* an das Spiel weiter (das Spiel nimmt jeweils den größeren Wert).
CAPVIEW = 'ios/App/App/CapacitorView.swift'
SWIFT = """import SwiftUI
import Capacitor
import WebKit

/// Webansicht mit weitergereichten Rändern (v18.27, Bosselstuuv)
class FleuBridgeViewController: CAPBridgeViewController {
    private var lastInsets = UIEdgeInsets(top: -1, left: -1, bottom: -1, right: -1)
    private var lastSent = Date.distantPast
    private var timer: Timer?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pushInsets()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pushInsets()
        if timer == nil {
            // auch nach Neuladen der Seite und beim Drehen (iPad) wieder setzen
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.pushInsets() }
        }
    }

    private func pushInsets() {
        guard let win = view.window else { return }
        let i = win.safeAreaInsets
        if i == lastInsets && Date().timeIntervalSince(lastSent) < 3 { return }
        lastInsets = i
        lastSent = Date()
        let js = "(function(s){s.setProperty('--safe-area-inset-top','\\(i.top)px');s.setProperty('--safe-area-inset-right','\\(i.right)px');s.setProperty('--safe-area-inset-bottom','\\(i.bottom)px');s.setProperty('--safe-area-inset-left','\\(i.left)px');})(document.documentElement.style)"
        bridge?.webView?.evaluateJavaScript(js, completionHandler: nil)
    }
}

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        FleuBridgeViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
"""
if os.path.exists(CAPVIEW) and 'CAPBridgeViewController()' in open(CAPVIEW, encoding='utf-8').read():
    open(CAPVIEW, 'w', encoding='utf-8').write(SWIFT)
    print('Ränder: CapacitorView.swift ersetzt (FleuBridgeViewController)')
else:
    print('Ränder: CapacitorView.swift nicht im erwarteten Zustand – unverändert')
