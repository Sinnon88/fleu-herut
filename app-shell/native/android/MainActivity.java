package shop.bosselstuuv.fleuherut;

import android.content.pm.ActivityInfo;
import android.os.Bundle;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

// Vollbild wie in Spielen: Status- und Navigationsleiste ausgeblendet, mit Wischen vom Rand kurz einblendbar.
// Nach Start, Rückkehr in die App und jedem Fokuswechsel (z. B. Tastatur, Benachrichtigungen) wieder ausblenden.
// Handys bleiben im Hochformat (v18.15); Tablets (ab 600 dp) dürfen weiter drehen. Text-Zoom fest 100 % (v18.18).
public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(FleuStorePlugin.class);   // v18.30: Käufe über Google Play (Kluntje-Pakete, Fleu-Pass)
        registerPlugin(FleuSharePlugin.class);   // v18.31: Ergebnis teilen / Bild speichern
        registerPlugin(FleuPushPlugin.class);    // v18.44: Push-Nachrichten (Neuigkeiten, Kauf-Meldung für Admins)
        super.onCreate(savedInstanceState);
        if (getResources().getConfiguration().smallestScreenWidthDp < 600) setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT);
        // v18.18: Schriftgröße des Handys nicht auf die Spiel-Oberfläche anwenden (sonst rutschen Anzeigen übereinander)
        try { if (getBridge() != null && getBridge().getWebView() != null) getBridge().getWebView().getSettings().setTextZoom(100); } catch (Exception e) { /* egal */ }
        hideBars();
        getWindow().getDecorView().postDelayed(this::hideBars, 400);
    }

    @Override
    public void onResume() {
        super.onResume();
        hideBars();
        getWindow().getDecorView().postDelayed(this::hideBars, 300);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) hideBars();
    }

    private void hideBars() {
        WindowInsetsControllerCompat c = WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        c.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        c.hide(WindowInsetsCompat.Type.systemBars());
    }
}
