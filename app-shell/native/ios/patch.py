# iPhone-Projekt nach „npx cap add ios“ anpassen (läuft im Ordner app-shell auf dem Mac-Runner)
# - Version und Build-Nummer, Hochformat auf dem iPhone (iPad dreht frei)
# - Deep-Link shop.bosselstuuv.fleuherut://login (Rückweg vom Google-Login)
# - keine eigene Verschlüsselung (spart die Exportfrage bei jedem Build), Statusleiste aus
# - „Mit Apple anmelden“: eigenes kleines Plugin FleuApple + Berechtigung in App.entitlements (v18.28)
# - Hinweistexte für Kamera/Fotos (sonst Absturz bei „Foto aufnehmen“ und „Bild sichern“, Apple-Ablehnung 12.12.2026)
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
# Spiel ist deutsch: Systemtexte (Apple-Anmeldung, Teilen, Hinweise) auf Deutsch statt Englisch
d['CFBundleDevelopmentRegion'] = 'de'
d['CFBundleLocalizations'] = ['de']
# Hinweistexte für Kamera und Fotos (v18.28, nach Ablehnung durch Apple am 12.12.2026, Guideline 2.1(a)):
# „Foto hochladen“/„Logo hochladen“ (<input type=file accept=image/*>) öffnet auf dem iPhone das System-Menü
# mit „Foto aufnehmen“. Ohne NSCameraUsageDescription beendet iOS die App sofort (Absturz beim Prüfer).
# Gleiches gilt für „Bild sichern“ im Teilen-Menü von „Ergebnis teilen“ (NSPhotoLibraryAddUsageDescription).
d['NSCameraUsageDescription'] = ('Fleu herut! nutzt die Kamera nur, wenn du selbst ein Foto für deinen Werfer '
                                 'oder ein Logo für deinen Verein aufnimmst.')
d['NSPhotoLibraryUsageDescription'] = ('Fleu herut! öffnet deine Fotos nur, wenn du selbst ein Bild für deinen Werfer '
                                       'oder ein Logo für deinen Verein auswählst.')
d['NSPhotoLibraryAddUsageDescription'] = ('Fleu herut! speichert nur dann ein Bild in deinen Fotos, wenn du dein '
                                          'Spielergebnis selbst sichern möchtest.')
types = d.setdefault('CFBundleURLTypes', [])
if not any(SCHEME in (t.get('CFBundleURLSchemes') or []) for t in types):
    types.append({'CFBundleURLName': SCHEME, 'CFBundleURLSchemes': [SCHEME]})

with open(p, 'wb') as f:
    plistlib.dump(d, f)
print('Info.plist:', p)
for k in ('CFBundleIdentifier', 'CFBundleDisplayName', 'CFBundleShortVersionString', 'CFBundleVersion',
          'UISupportedInterfaceOrientations', 'CFBundleURLTypes', 'ITSAppUsesNonExemptEncryption', 'CFBundleLocalizations',
          'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription', 'NSPhotoLibraryAddUsageDescription'):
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
import AuthenticationServices
import CryptoKit

/// „Mit Apple anmelden“ (v18.28, Bosselstuuv): zeigt das Apple-Fenster des Systems und gibt dem Spiel
/// den Anmelde-Schlüssel (identityToken) und den Einmal-Code (authorizationCode) zurück.
/// Abgefragt wird nur die E-Mail-Adresse (der Spieler kann sie bei Apple verbergen), kein Name.
@objc(FleuApplePlugin)
public class FleuApplePlugin: CAPPlugin, CAPBridgedPlugin, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    public let identifier = "FleuApplePlugin"
    public let jsName = "FleuApple"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "signIn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "buttonImage", returnType: CAPPluginReturnPromise)
    ]
    private var pending: CAPPluginCall?
    private weak var anchor: UIWindow?

    @objc func signIn(_ call: CAPPluginCall) {
        let raw = call.getString("nonce") ?? ""
        DispatchQueue.main.async {
            if let old = self.pending { old.reject("abgebrochen", "canceled") }
            self.pending = call
            self.anchor = self.bridge?.viewController?.view.window
            let req = ASAuthorizationAppleIDProvider().createRequest()
            req.requestedScopes = [.email]
            if !raw.isEmpty {
                // Apple bekommt den SHA-256-Wert, Supabase später den Rohwert (Schutz gegen Wiederverwendung)
                req.nonce = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
            }
            let ctl = ASAuthorizationController(authorizationRequests: [req])
            ctl.delegate = self
            ctl.presentationContextProvider = self
            ctl.performRequests()
        }
    }

    /// Bild des offiziellen Apple-Knopfs (Titel, Logo, Schrift und Farben vom System, wie Apple es verlangt)
    @objc func buttonImage(_ call: CAPPluginCall) {
        let w = CGFloat(call.getDouble("width") ?? 320), h = CGFloat(call.getDouble("height") ?? 56)
        let r = CGFloat(call.getDouble("radius") ?? 14), black = call.getBool("black") ?? false
        DispatchQueue.main.async {
            let b = ASAuthorizationAppleIDButton(authorizationButtonType: .signIn, authorizationButtonStyle: black ? .black : .white)
            b.cornerRadius = r
            b.frame = CGRect(x: 0, y: 0, width: w, height: h)
            b.setNeedsLayout()
            b.layoutIfNeeded()
            b.layer.setNeedsDisplay()
            b.layer.displayIfNeeded()
            b.layer.sublayers?.forEach { $0.displayIfNeeded() }
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = self.bridge?.viewController?.view.window?.screen.scale ?? 3
            fmt.opaque = false
            let img = UIGraphicsImageRenderer(bounds: b.bounds, format: fmt).image { ctx in b.layer.render(in: ctx.cgContext) }
            guard let png = img.pngData() else { call.reject("kein Bild", "noimage"); return }
            call.resolve(["src": "data:image/png;base64," + png.base64EncodedString()])
        }
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        return anchor ?? ASPresentationAnchor()
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let call = pending else { return }
        pending = nil
        guard let cred = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = cred.identityToken, let token = String(data: data, encoding: .utf8) else {
            call.reject("Apple hat keinen Anmelde-Schlüssel geschickt", "notoken")
            return
        }
        var res: [String: Any] = ["idToken": token, "user": cred.user]
        if let c = cred.authorizationCode, let code = String(data: c, encoding: .utf8) { res["code"] = code }
        if let mail = cred.email { res["email"] = mail }
        call.resolve(res)
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        guard let call = pending else { return }
        pending = nil
        let ns = error as NSError
        if ns.domain == ASAuthorizationError.errorDomain && ns.code == ASAuthorizationError.canceled.rawValue {
            call.reject("abgebrochen", "canceled")
        } else {
            call.reject(error.localizedDescription, "apple\\(ns.code)")
        }
    }
}

/// Webansicht mit weitergereichten Rändern (v18.27) und eigenem Apple-Plugin (v18.28, Bosselstuuv)
class FleuBridgeViewController: CAPBridgeViewController {
    private var lastInsets = UIEdgeInsets(top: -1, left: -1, bottom: -1, right: -1)
    private var lastSent = Date.distantPast
    private var timer: Timer?

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(FleuApplePlugin())
    }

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

# „Mit Apple anmelden“ braucht die Berechtigung com.apple.developer.applesignin (Datei App.entitlements,
# im Projekt als CODE_SIGN_ENTITLEMENTS eingetragen). Swift im Sprachstand 5 (Plugin-Aufrufe kommen aus
# Capacitors Hintergrund-Warteschlange und springen selbst auf den Haupt-Thread).
APPLE = 'com.apple.developer.applesignin'
for pbx in glob.glob('ios/App/*.xcodeproj/project.pbxproj'):
    s = open(pbx, encoding='utf-8').read()
    m = re.search(r'CODE_SIGN_ENTITLEMENTS = "?([^";]+)"?;', s)
    rel = m.group(1) if m else 'App/App.entitlements'
    ent = os.path.join(os.path.dirname(os.path.dirname(pbx)), rel)
    e = {}
    if os.path.exists(ent):
        with open(ent, 'rb') as f:
            try: e = plistlib.load(f)
            except Exception: e = {}
    e[APPLE] = ['Default']
    with open(ent, 'wb') as f:
        plistlib.dump(e, f)
    print('Berechtigungen:', ent, '=', e)
    n = s
    if not m:
        # in jede Build-Konfiguration des App-Ziels (erkennbar an der App-Kennung)
        n = re.sub(r'(buildSettings = \{)([^{}]*?PRODUCT_BUNDLE_IDENTIFIER = [^;]*;)',
                   lambda x: x.group(1) + '\n\t\t\t\tCODE_SIGN_ENTITLEMENTS = ' + rel + ';' + x.group(2), n)
    n = re.sub(r'SWIFT_VERSION = [^;]*;', 'SWIFT_VERSION = 5.0;', n)
    if n != s:
        open(pbx, 'w', encoding='utf-8').write(n)
    print('Projekt:', pbx, '· CODE_SIGN_ENTITLEMENTS', n.count('CODE_SIGN_ENTITLEMENTS'), 'x')
    for k in sorted(set(re.findall(r'(?:SWIFT_VERSION|SWIFT_DEFAULT_ACTOR_ISOLATION|SWIFT_STRICT_CONCURRENCY|SWIFT_APPROACHABLE_CONCURRENCY|CODE_SIGN_ENTITLEMENTS) = [^;]*;', n))):
        print(' ', k)
