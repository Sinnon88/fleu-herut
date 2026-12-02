package shop.bosselstuuv.fleuherut;

import android.os.Bundle;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

// Vollbild wie in Spielen: Status- und Navigationsleiste ausgeblendet, mit Wischen vom Rand kurz einblendbar.
// Nach Start, Rückkehr in die App und jedem Fokuswechsel (z. B. Tastatur, Benachrichtigungen) wieder ausblenden.
public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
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
