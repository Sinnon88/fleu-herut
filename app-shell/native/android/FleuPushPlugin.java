package shop.bosselstuuv.fleuherut;

import android.Manifest;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import androidx.core.app.NotificationManagerCompat;
import com.getcapacitor.JSObject;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.messaging.FirebaseMessaging;

// v18.44: Push-Nachrichten – Neuigkeiten für Spieler, die sie einschalten, und für Admin-Konten jeder Kauf mit Kassen-Sound.
// Firebase startet nie von selbst: Erst „an“ meldet das Handy bei Google an. Wer nichts einschaltet, wird nichts gefragt,
// und von diesem Handy geht nichts an Firebase. Gleiche Schnittstelle wie auf dem iPhone (FleuPushPlugin in native/ios/patch.py).
@CapacitorPlugin(name = "FleuPush", permissions = @Permission(strings = { Manifest.permission.POST_NOTIFICATIONS }, alias = "meldung"))
public class FleuPushPlugin extends Plugin {

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("fleu_push", Context.MODE_PRIVATE); }

    // Auch der Dienst ruft das auf, wenn Android die App nur für eine Meldung weckt
    static boolean firebase(Context c) {
        if (!FirebaseApp.getApps(c).isEmpty()) return true;
        SharedPreferences p = prefs(c);
        String app = p.getString("app", ""), key = p.getString("schluessel", ""), projekt = p.getString("projekt", ""), sender = p.getString("sender", "");
        if (app.isEmpty() || key.isEmpty() || projekt.isEmpty() || sender.isEmpty()) return false;
        FirebaseApp.initializeApp(c.getApplicationContext(), new FirebaseOptions.Builder()
            .setApplicationId(app).setApiKey(key).setProjectId(projekt).setGcmSenderId(sender).build());
        return true;
    }

    // { projekt, app, schluessel, sender } → { status: "ok", token } oder { status: "nein" } (Benachrichtigungen nicht erlaubt)
    @PluginMethod
    public void an(PluginCall call) {
        prefs(getContext()).edit()
            .putString("projekt", call.getString("projekt", "")).putString("app", call.getString("app", ""))
            .putString("schluessel", call.getString("schluessel", "")).putString("sender", call.getString("sender", "")).apply();
        if (Build.VERSION.SDK_INT >= 33 && getPermissionState("meldung") != PermissionState.GRANTED) requestPermissionForAlias("meldung", call, "gefragt");
        else weiter(call);
    }

    @PermissionCallback
    private void gefragt(PluginCall call) { weiter(call); }

    private void weiter(PluginCall call) {
        if (!NotificationManagerCompat.from(getContext()).areNotificationsEnabled()) {
            JSObject r = new JSObject(); r.put("status", "nein"); call.resolve(r); return;
        }
        try {
            if (!firebase(getContext())) { call.reject("Kennungen fehlen", "args"); return; }
            FirebaseMessaging.getInstance().getToken().addOnCompleteListener(t -> {
                if (!t.isSuccessful() || t.getResult() == null) {
                    call.reject(t.getException() != null ? String.valueOf(t.getException().getMessage()) : "kein Token", "token"); return;
                }
                prefs(getContext()).edit().putBoolean("an", true).apply();
                JSObject r = new JSObject(); r.put("status", "ok"); r.put("token", t.getResult()); call.resolve(r);
            });
        } catch (Exception e) { call.reject(String.valueOf(e.getMessage()), "firebase"); }
    }

    // Abgemeldet oder ausgeschaltet: ab sofort zeigt dieses Handy nichts mehr, auch wenn der Server es noch nicht weiß
    @PluginMethod
    public void aus(PluginCall call) {
        prefs(getContext()).edit().putBoolean("an", false).apply();
        try { if (firebase(getContext())) FirebaseMessaging.getInstance().deleteToken(); } catch (Exception e) { /* egal, „an“ ist schon aus */ }
        call.resolve();
    }
}
