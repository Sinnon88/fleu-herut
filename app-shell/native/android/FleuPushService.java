package shop.bosselstuuv.fleuherut;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.AudioAttributes;
import android.net.Uri;
import android.os.Build;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.Map;

// v18.44: nimmt Push-Nachrichten an und zeigt sie, auch wenn die App zu ist: Käufe mit Kassen-Sound, Neuigkeiten mit dem Ton des Handys (siehe FleuPushPlugin).
public class FleuPushService extends FirebaseMessagingService {
    // Ton und Wichtigkeit eines Kanals sind nach dem Anlegen fest: für einen anderen Ton eine neue Kennung nehmen
    static final String KAUF = "kaeufe1", NEUES = "neues1";

    @Override
    public void onCreate() {
        super.onCreate();
        try { FleuPushPlugin.firebase(this); } catch (Exception e) { /* Anzeigen geht auch ohne */ }
    }

    private static Uri ton(Context c) {
        return Uri.parse(ContentResolver.SCHEME_ANDROID_RESOURCE + "://" + c.getPackageName() + "/raw/kasse");   // über den Namen: Die Nummer kann sich mit jedem Update ändern, der Kanal behält aber die alte Adresse
    }

    // Der Kanal für Käufe entsteht erst mit dem ersten Kauf, damit Spieler ihn in den Handy-Einstellungen nie sehen
    static void kanal(Context c, boolean kauf) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationChannel k = new NotificationChannel(kauf ? KAUF : NEUES, kauf ? "Käufe im Shop" : "Neuigkeiten",
            kauf ? NotificationManager.IMPORTANCE_HIGH : NotificationManager.IMPORTANCE_DEFAULT);
        if (kauf) k.setSound(ton(c), new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
        else k.setDescription("Neue Strecken, Start der Einzelmeisterschaft und Aktionen");
        c.getSystemService(NotificationManager.class).createNotificationChannel(k);
    }

    // Rundes Bild neben dem Text, aufgeklappt ein großes Bild aus dem Spiel. Alle Bilder liegen in der App, nachgeladen wird nichts.
    private void aussehen(NotificationCompat.Builder b, String bild, String text) {
        int rund = R.drawable.push_i_kugel, gross = R.drawable.push_hand;
        if ("kauf".equals(bild)) { rund = R.drawable.push_i_kauf; gross = 0; }
        else if ("platz".equals(bild)) { rund = R.drawable.push_i_platz; gross = R.drawable.push_platz; }
        else if ("em".equals(bild)) { rund = R.drawable.push_i_em; gross = R.drawable.push_em; }
        else if ("zurueck".equals(bild)) gross = R.drawable.push_zurueck;
        b.setStyle(new NotificationCompat.BigTextStyle().bigText(text));
        try {
            b.setLargeIcon(BitmapFactory.decodeResource(getResources(), rund));
            Bitmap g = gross == 0 ? null : BitmapFactory.decodeResource(getResources(), gross);
            if (g != null) b.setStyle(new NotificationCompat.BigPictureStyle().bigPicture(g).bigLargeIcon((Bitmap) null).setSummaryText(text));
        } catch (Throwable e) { /* zu wenig Speicher: dann ohne Bild */ }
    }

    @Override
    public void onMessageReceived(RemoteMessage m) {
        Map<String, String> d = m.getData();
        String titel = d.get("titel");
        if (titel == null || !FleuPushPlugin.prefs(this).getBoolean("an", false)) return;
        boolean kauf = "kauf".equals(d.get("art"));
        kanal(this, kauf);
        Intent i = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        NotificationCompat.Builder b = new NotificationCompat.Builder(this, kauf ? KAUF : NEUES)
            .setSmallIcon(kauf ? R.drawable.ic_fleu_kasse : R.drawable.ic_fleu_kugel).setColor(0xFFD4202C)
            .setContentTitle(titel).setContentText(d.get("text"))
            .setPriority(kauf ? NotificationCompat.PRIORITY_HIGH : NotificationCompat.PRIORITY_DEFAULT).setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        aussehen(b, kauf ? "kauf" : String.valueOf(d.get("bild")), d.get("text"));
        if (kauf) b.setSound(ton(this)); else b.setDefaults(NotificationCompat.DEFAULT_SOUND);   // zählt nur bis Android 7
        int nr = 0;
        try { nr = Integer.parseInt(String.valueOf(d.get("nr"))); } catch (NumberFormatException e) { /* 0 */ }
        try { NotificationManagerCompat.from(this).notify(kauf ? "kauf" : "neues", nr, b.build()); } catch (SecurityException e) { /* Benachrichtigungen verboten */ }
    }
}
