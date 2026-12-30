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
import StoreKit
import UserNotifications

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

/// Käufe über den App Store (v18.29, Bosselstuuv): Kluntje-Pakete (Verbrauchsartikel) und Fleu-Pass (Abo), StoreKit 2.
/// Die App schreibt nichts selbst gut: jeder Kauf geht nur mit seiner Transaktions-Nummer an den Server
/// (Supabase-Funktion „iap“), der ihn direkt bei Apple prüft. Erst danach schließt das Spiel den Kauf ab (finish).
/// Beim Kauf geht die Konto-Kennung des Spielers als appAccountToken mit – so weiß der Server, wem er gehört.
@objc(FleuStorePlugin)
public class FleuStorePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FleuStorePlugin"
    public let jsName = "FleuStore"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "products", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "buy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "finish", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "unfinished", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "entitlements", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "restore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "manage", returnType: CAPPluginReturnPromise)
    ]
    private var cache: [String: Product] = [:]
    private var updates: Task<Void, Never>?

    override public func load() {
        listen()
    }

    /// Käufe, die außerhalb des Kauf-Fensters fertig werden: Verlängerung, „Kaufen erlauben“ (Familie),
    /// unterbrochener Kauf, Kauf auf einem anderen Gerät. Das Spiel bekommt sie als Ereignis „tx“.
    private func listen() {
        if updates != nil { return }
        updates = Task.detached { [weak self] in
            for await res in StoreKit.Transaction.updates {
                guard case .verified(let t) = res else { continue }
                self?.notifyListeners("tx", data: FleuStorePlugin.info(t))
            }
        }
    }

    static func info(_ t: StoreKit.Transaction) -> [String: Any] {
        var d: [String: Any] = [
            "tx": String(t.id), "orig": String(t.originalID), "id": t.productID,
            "env": t.environment.rawValue,
            "kind": t.productType == Product.ProductType.autoRenewable ? "sub" : (t.productType == Product.ProductType.consumable ? "pack" : "other"),
            "date": t.purchaseDate.timeIntervalSince1970 * 1000
        ]
        if let e = t.expirationDate { d["expires"] = e.timeIntervalSince1970 * 1000 }
        if let r = t.revocationDate { d["revoked"] = r.timeIntervalSince1970 * 1000 }
        if let a = t.appAccountToken { d["account"] = a.uuidString.lowercased() }
        return d
    }

    private func scene() async -> UIWindowScene? {
        return await MainActor.run { self.bridge?.viewController?.view.window?.windowScene }
    }

    /// Preise und Namen aus dem App Store (in der Währung des Spielers)
    @objc func products(_ call: CAPPluginCall) {
        listen()
        let ids = (call.getArray("ids") ?? []).compactMap { $0 as? String }
        Task {
            do {
                let list = try await Product.products(for: ids)
                var out: [[String: Any]] = []
                for p in list {
                    self.cache[p.id] = p
                    var d: [String: Any] = ["id": p.id, "price": p.displayPrice, "title": p.displayName, "desc": p.description,
                                            "value": NSDecimalNumber(decimal: p.price).doubleValue]
                    if let s = p.subscription { d["group"] = s.subscriptionGroupID }
                    out.append(d)
                }
                call.resolve(["products": out])
            } catch {
                call.reject(error.localizedDescription, "products")
            }
        }
    }

    @objc func buy(_ call: CAPPluginCall) {
        listen()
        guard let id = call.getString("id"), let acc = UUID(uuidString: call.getString("account") ?? "") else {
            call.reject("Produkt oder Konto fehlt", "args")
            return
        }
        Task {
            do {
                var found = self.cache[id]
                if found == nil { found = try await Product.products(for: [id]).first }
                guard let product = found else { call.reject("Produkt nicht gefunden", "noproduct"); return }
                let res: Product.PurchaseResult
                if #available(iOS 17.0, *), let s = await self.scene() {
                    res = try await product.purchase(confirmIn: s, options: [.appAccountToken(acc)])
                } else {
                    res = try await product.purchase(options: [.appAccountToken(acc)])
                }
                switch res {
                case .success(let v):
                    switch v {
                    case .verified(let t):
                        var d = FleuStorePlugin.info(t)
                        d["status"] = "ok"
                        call.resolve(d)
                    case .unverified(_, let err):
                        call.reject("Apple konnte den Kauf nicht bestätigen: " + err.localizedDescription, "unverified")
                    }
                case .userCancelled:
                    call.resolve(["status": "cancel"])
                case .pending:
                    call.resolve(["status": "pending"])
                @unknown default:
                    call.resolve(["status": "unknown"])
                }
            } catch {
                call.reject(error.localizedDescription, "buy")
            }
        }
    }

    /// Kauf abschließen, nachdem der Server ihn verbucht hat
    @objc func finish(_ call: CAPPluginCall) {
        let tx = call.getString("tx") ?? ""
        Task {
            for await res in StoreKit.Transaction.unfinished {
                if case .verified(let t) = res, String(t.id) == tx {
                    await t.finish()
                    call.resolve(["ok": true])
                    return
                }
            }
            call.resolve(["ok": false])
        }
    }

    /// Noch nicht abgeschlossene Käufe (z. B. Server war beim Kauf nicht erreichbar)
    @objc func unfinished(_ call: CAPPluginCall) {
        listen()
        Task {
            var out: [[String: Any]] = []
            for await res in StoreKit.Transaction.unfinished {
                if case .verified(let t) = res { out.append(FleuStorePlugin.info(t)) }
            }
            call.resolve(["list": out])
        }
    }

    /// Laufende Abos dieses Apple-Accounts
    @objc func entitlements(_ call: CAPPluginCall) {
        Task {
            var out: [[String: Any]] = []
            for await res in StoreKit.Transaction.currentEntitlements {
                if case .verified(let t) = res, t.productType == Product.ProductType.autoRenewable { out.append(FleuStorePlugin.info(t)) }
            }
            call.resolve(["list": out])
        }
    }

    /// „Käufe wiederherstellen“: mit dem App Store abgleichen, dann laufende Abos zurückgeben
    @objc func restore(_ call: CAPPluginCall) {
        Task {
            do {
                try await AppStore.sync()
            } catch {
                if let e = error as? StoreKitError, case .userCancelled = e { call.resolve(["status": "cancel", "list": []]); return }
                call.reject(error.localizedDescription, "restore")
                return
            }
            var out: [[String: Any]] = []
            for await res in StoreKit.Transaction.currentEntitlements {
                if case .verified(let t) = res, t.productType == Product.ProductType.autoRenewable { out.append(FleuStorePlugin.info(t)) }
            }
            call.resolve(["status": "ok", "list": out])
        }
    }

    /// Abo-Verwaltung von Apple (kündigen, wechseln) direkt in der App
    @objc func manage(_ call: CAPPluginCall) {
        Task {
            guard let s = await self.scene() else { call.reject("kein Fenster", "noscene"); return }
            do {
                try await AppStore.showManageSubscriptions(in: s)
                call.resolve(["ok": true])
            } catch {
                call.reject(error.localizedDescription, "manage")
            }
        }
    }
}

/// „Ergebnis teilen“ / „Bild speichern“ (v18.31, Bosselstuuv): Teilen-Menü des Systems mit Bild und Text bzw. Bild
/// direkt in die Fotos (braucht nur NSPhotoLibraryAddUsageDescription, steht in der Info.plist).
@objc(FleuSharePlugin)
public class FleuSharePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FleuSharePlugin"
    public let jsName = "FleuShare"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "save", returnType: CAPPluginReturnPromise)
    ]
    private var saveCall: CAPPluginCall?

    private func image(_ call: CAPPluginCall) -> UIImage? {
        var b64 = call.getString("data") ?? ""
        if let r = b64.range(of: "base64,") { b64 = String(b64[r.upperBound...]) }
        guard let d = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: d)
    }

    @objc func share(_ call: CAPPluginCall) {
        let img = image(call)
        let text = call.getString("text") ?? ""
        var items: [Any] = []
        if let i = img { items.append(i) }
        if !text.isEmpty { items.append(text) }
        if items.isEmpty { call.reject("nichts zu teilen", "empty"); return }
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else { call.reject("kein Fenster", "noview"); return }
            let av = UIActivityViewController(activityItems: items, applicationActivities: nil)
            if let pop = av.popoverPresentationController {
                pop.sourceView = vc.view
                pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.maxY - 80, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            av.completionWithItemsHandler = { _, done, _, err in
                if let e = err { call.reject(e.localizedDescription, "share"); return }
                call.resolve(["status": done ? "ok" : "cancel"])
            }
            vc.present(av, animated: true)
        }
    }

    @objc func save(_ call: CAPPluginCall) {
        guard let img = image(call) else { call.reject("kein Bild", "noimage"); return }
        if saveCall != nil { call.reject("Speichern läuft schon", "busy"); return }
        saveCall = call
        DispatchQueue.main.async {
            UIImageWriteToSavedPhotosAlbum(img, self, #selector(self.saved(_:didFinishSavingWithError:contextInfo:)), nil)
        }
    }

    @objc func saved(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        guard let c = saveCall else { return }
        saveCall = nil
        if let e = error { c.reject(e.localizedDescription, "save") } else { c.resolve(["ok": true]) }
    }
}

/// Handymodell und iOS-Version fürs Admin-Menü (v18.40, Bosselstuuv): Die Webansicht verrät beides nicht.
@objc(FleuGeraetPlugin)
public class FleuGeraetPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FleuGeraetPlugin"
    public let jsName = "FleuGeraet"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "info", returnType: CAPPluginReturnPromise)
    ]

    @objc func info(_ call: CAPPluginCall) {
        var s = utsname()
        uname(&s)
        let modell = withUnsafeBytes(of: s.machine) { roh in
            String(decoding: roh.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        DispatchQueue.main.async {
            call.resolve(["modell": modell, "os": UIDevice.current.systemVersion])
        }
    }
}

/// Push-Nachrichten (v18.44, Bosselstuuv): Neuigkeiten für Spieler, die sie einschalten. Erst „an“ fragt nach der Erlaubnis
/// und holt das Token bei Apple. Kein Firebase auf dem iPhone, unser Server schickt direkt über Apple. Der AppDelegate reicht das Token weiter.
@objc(FleuPushPlugin)
public class FleuPushPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FleuPushPlugin"
    public let jsName = "FleuPush"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "an", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "aus", returnType: CAPPluginReturnPromise)
    ]
    private static var wartet: CAPPluginCall?

    @objc func an(_ call: CAPPluginCall) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ja, _ in
            DispatchQueue.main.async {
                if !ja { call.resolve(["status": "nein"]); return }
                FleuPushPlugin.wartet?.reject("abgebrochen", "canceled")
                FleuPushPlugin.wartet = call
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    @objc func aus(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            UIApplication.shared.unregisterForRemoteNotifications()
            call.resolve()
        }
    }

    static func fertig(_ token: Data?, _ fehler: Error?) {
        guard let call = wartet else { return }
        wartet = nil
        if let t = token { call.resolve(["status": "ok", "token": t.map { String(format: "%02x", $0) }.joined()]) }
        else { call.reject(fehler?.localizedDescription ?? "kein Token", "token") }
    }
}

/// Webansicht mit weitergereichten Rändern (v18.27) und eigenen Plugins (Apple-Anmeldung v18.28, Käufe v18.29, Teilen v18.31, Bosselstuuv)
class FleuBridgeViewController: CAPBridgeViewController {
    private var lastInsets = UIEdgeInsets(top: -1, left: -1, bottom: -1, right: -1)
    private var lastSent = Date.distantPast
    private var timer: Timer?

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(FleuApplePlugin())
        bridge?.registerPluginInstance(FleuStorePlugin())
        bridge?.registerPluginInstance(FleuSharePlugin())
        bridge?.registerPluginInstance(FleuGeraetPlugin())
        bridge?.registerPluginInstance(FleuPushPlugin())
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

# Push (v18.44): Apple gibt das Token nur dem AppDelegate
DELEGATE = 'ios/App/App/AppDelegate.swift'
s = open(DELEGATE, encoding='utf-8').read()
if 'didRegisterForRemoteNotificationsWithDeviceToken' not in s:
    i = s.rindex('}')
    s = s[:i] + '''
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        FleuPushPlugin.fertig(deviceToken, nil)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        FleuPushPlugin.fertig(nil, error)
    }
''' + s[i:]
    open(DELEGATE, 'w', encoding='utf-8').write(s)
    print('Push: AppDelegate ergänzt')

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
    e['aps-environment'] = 'development'   # Push (v18.44): so will es Xcode, beim Export für den Store wird daraus „production“ (build.sh prüft das)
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
