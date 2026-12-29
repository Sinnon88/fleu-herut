package shop.bosselstuuv.fleuherut;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.media.AudioAttributes;
import android.net.Uri;
import android.os.Build;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.Map;

// v18.44: nimmt die Kauf-Meldung an und zeigt sie mit Kassen-Sound, auch wenn die App zu ist (siehe FleuPushPlugin).
public class FleuPushService extends FirebaseMessagingService {
    // Ton und Wichtigkeit eines Kanals sind nach dem Anlegen fest: für einen anderen Ton eine neue Kennung nehmen
    static final String KANAL = "kaeufe1";

    @Override
    public void onCreate() {
        super.onCreate();
        try { FleuPushPlugin.firebase(this); } catch (Exception e) { /* Anzeigen geht auch ohne */ }
    }

    private static Uri ton(Context c) {
        return Uri.parse(ContentResolver.SCHEME_ANDROID_RESOURCE + "://" + c.getPackageName() + "/" + R.raw.kasse);
    }

    static void kanal(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationChannel k = new NotificationChannel(KANAL, "Käufe im Shop", NotificationManager.IMPORTANCE_HIGH);
        k.setDescription("Nur für Admins: meldet jeden Kauf mit Kassen-Sound");
        k.setSound(ton(c), new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
        c.getSystemService(NotificationManager.class).createNotificationChannel(k);
    }

    @Override
    public void onMessageReceived(RemoteMessage m) {
        Map<String, String> d = m.getData();
        String titel = d.get("titel");
        if (titel == null || !FleuPushPlugin.prefs(this).getBoolean("an", false)) return;
        kanal(this);
        Intent i = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        NotificationCompat.Builder b = new NotificationCompat.Builder(this, KANAL)
            .setSmallIcon(R.drawable.ic_fleu_kasse).setColor(0xFFD4202C)
            .setContentTitle(titel).setContentText(d.get("text"))
            .setSound(ton(this)).setPriority(NotificationCompat.PRIORITY_HIGH).setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        int nr = 0;
        try { nr = Integer.parseInt(String.valueOf(d.get("nr"))); } catch (NumberFormatException e) { /* 0 */ }
        try { NotificationManagerCompat.from(this).notify("kauf", nr, b.build()); } catch (SecurityException e) { /* Benachrichtigungen verboten */ }
    }
}
