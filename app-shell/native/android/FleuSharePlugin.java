package shop.bosselstuuv.fleuherut;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

// v18.31: „Ergebnis teilen“ und „Bild speichern“. Die Android-Webansicht kennt weder navigator.share noch Downloads
// über <a download>, deshalb macht das die App selbst: Teilen-Menü des Systems mit Bild + Text bzw. Bild direkt in
// die Galerie (Bilder/Fleu herut). Gleiche Schnittstelle wie auf dem iPhone: FleuShare.share / FleuShare.save.
@CapacitorPlugin(name = "FleuShare")
public class FleuSharePlugin extends Plugin {

    // eigener FileProvider (eigener Name), damit er sich nicht mit dem von Capacitor beißt
    public static class Provider extends FileProvider {}

    private static byte[] bytes(PluginCall call) {
        String d = call.getString("data", "");
        if (d == null) return new byte[0];
        int i = d.indexOf("base64,");
        if (i >= 0) d = d.substring(i + 7);
        try { return Base64.decode(d, Base64.DEFAULT); } catch (Exception e) { return new byte[0]; }
    }

    private static String fileName() {
        return "Fleu herut " + new SimpleDateFormat("yyyy-MM-dd HH.mm.ss", Locale.GERMANY).format(new Date()) + ".png";
    }

    @PluginMethod
    public void share(PluginCall call) {
        String text = call.getString("text", "");
        byte[] b = bytes(call);
        Activity a = getActivity();
        if (a == null) { call.reject("App ist nicht im Vordergrund", "noactivity"); return; }
        try {
            Intent send = new Intent(Intent.ACTION_SEND);
            if (b.length > 0) {
                File dir = new File(getContext().getCacheDir(), "teilen");
                if (!dir.exists()) dir.mkdirs();
                File f = new File(dir, "fleu-herut-ergebnis.png");
                try (FileOutputStream o = new FileOutputStream(f)) { o.write(b); }
                Uri uri = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".teilen", f);
                send.setType("image/png");
                send.putExtra(Intent.EXTRA_STREAM, uri);
                send.setClipData(ClipData.newRawUri("Fleu herut!", uri));
                send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            } else {
                send.setType("text/plain");
            }
            if (text != null && !text.isEmpty()) send.putExtra(Intent.EXTRA_TEXT, text);
            Intent chooser = Intent.createChooser(send, "Ergebnis teilen");
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            a.runOnUiThread(() -> {
                try {
                    a.startActivity(chooser);
                    JSObject r = new JSObject();
                    r.put("status", "ok");
                    call.resolve(r);
                } catch (Exception e) {
                    call.reject("Teilen ging nicht: " + e.getMessage(), "share");
                }
            });
        } catch (Exception e) {
            call.reject("Teilen ging nicht: " + e.getMessage(), "share");
        }
    }

    /** Bild in die Galerie (Bilder/Fleu herut). Ab Android 10 ohne Berechtigung; darunter meldet es „alt“. */
    @PluginMethod
    public void save(PluginCall call) {
        byte[] b = bytes(call);
        if (b.length == 0) { call.reject("kein Bild", "noimage"); return; }
        if (Build.VERSION.SDK_INT < 29) { call.reject("Speichern geht hier über „Teilen“", "old"); return; }
        try {
            ContentResolver r = getContext().getContentResolver();
            ContentValues v = new ContentValues();
            v.put(MediaStore.Images.Media.DISPLAY_NAME, fileName());
            v.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
            v.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Fleu herut");
            v.put(MediaStore.Images.Media.IS_PENDING, 1);
            Uri uri = r.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v);
            if (uri == null) { call.reject("Galerie nicht erreichbar", "save"); return; }
            try (OutputStream o = r.openOutputStream(uri)) {
                if (o == null) { call.reject("Galerie nicht erreichbar", "save"); return; }
                o.write(b);
            }
            v.clear();
            v.put(MediaStore.Images.Media.IS_PENDING, 0);
            r.update(uri, v, null, null);
            JSObject res = new JSObject();
            res.put("ok", true);
            call.resolve(res);
        } catch (Exception e) {
            call.reject("Speichern ging nicht: " + e.getMessage(), "save");
        }
    }
}
