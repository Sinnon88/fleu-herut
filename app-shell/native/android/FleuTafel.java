package shop.bosselstuuv.fleuherut;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.graphics.Typeface;
import androidx.core.content.res.ResourcesCompat;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

// v18.44: zeichnet zu jeder Push-Meldung die Anzeigetafel (aufgeklappt, 1024 x 512) und das kleine Quadrat neben dem Text (192 x 192).
// Der Platz bei „überholt“ steht im Text vom Server („Du bist jetzt auf Platz 3 … Hol dir Platz 2 zurück!“, siehe _push_platz in push.sql).
final class FleuTafel {
    private static final int ROT = 0xFFD4202C, GELB = 0xFFFFD23F, WEISS = 0xFFFFFFFF, GRAU = 0xFF2F333A, DUNKEL = 0xFF1B1C1F, GRUEN = 0xFF7FE08A;
    private static final Pattern PLATZ = Pattern.compile("Platz (\\d{1,5})");
    private final Typeface anton, dm;

    FleuTafel(Context c) {
        anton = ResourcesCompat.getFont(c, R.font.fleu_anton);
        dm = ResourcesCompat.getFont(c, R.font.fleu_dm);
    }

    // { jetzt, vorher } oder null, wenn der Text anders aussieht
    private static int[] plaetze(String text) {
        Matcher m = PLATZ.matcher(text);
        int[] p = new int[2];
        for (int i = 0; i < 2; i++) { if (!m.find()) return null; p[i] = Integer.parseInt(m.group(1)); }
        return p[0] > p[1] ? p : null;
    }

    // Ohne Emoji am Anfang: Neben App-Symbol und Quadrat wäre es das dritte Bild (das iPhone zeigt es)
    static String ohneEmoji(String s) {
        int i = 0;
        while (i < s.length() && !Character.isLetterOrDigit(s.codePointAt(i)) && "„\"(+".indexOf(s.charAt(i)) < 0) i += Character.charCount(s.codePointAt(i));
        return i < s.length() ? s.substring(i) : s;
    }

    Bitmap tafel(String bild, String titel, String text) {
        Bitmap b = Bitmap.createBitmap(1024, 512, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setShader(new LinearGradient(0, 0, 0, 512, 0xFF23262B, 0xFF121316, Shader.TileMode.CLAMP));
        c.drawRect(0, 0, 1024, 512, p);
        p.setShader(null);
        p.setColor(ROT);
        c.drawRect(0, 0, 1024, 10, p);
        kugel(c, 950, 66, 34);
        int[] pl = "platz".equals(bild) ? plaetze(text) : null;
        if (pl != null) {
            kopf(c, "EINZELMEISTERSCHAFT");
            zeile(c, 0, String.valueOf(pl[0] - 1), pl[1] == pl[0] - 1 ? "Neu vor dir" : "Vor dir", "", false);
            pfeil(c, 924, 183, true, GRUEN);
            zeile(c, 1, String.valueOf(pl[0]), "Du", "", true);
            pfeil(c, 924, 309, false, WEISS);
            zeile(c, 2, "!", "Hol dir Platz " + pl[1] + " zurück", "", false);
        } else if ("em".equals(bild)) {   // Preise wie in em-preise-server.sql
            kopf(c, "NEUE WOCHE, NEUE STRECKE");
            zeile(c, 0, "1", "Platz 1", "400 Kluntje", true);
            zeile(c, 1, "2", "Platz 2", "200 Kluntje", false);
            zeile(c, 2, "3", "Platz 3", "100 Kluntje", false);
        } else if ("zurueck".equals(bild)) {
            kopf(c, "LUST AUF EINE RUNDE?");
            zeile(c, 0, "+", "Erstes Spiel am Tag", "20 Kluntje", true);
            zeile(c, 1, "1", "Einzelmeisterschaft", "400 Kluntje", false);
            zeile(c, 2, "!", "Die Straße ist frei", "", false);
        } else {
            kopf(c, "NEUIGKEITEN");
            zeile(c, 0, "!", ohneEmoji(titel), "", true);
            zeile(c, 1, "?", "Tippen und nachsehen", "", false);
            zeile(c, 2, "+", "Fleu herut!", "", false);
        }
        return b;
    }

    Bitmap quadrat(String bild, String text) {
        Bitmap b = Bitmap.createBitmap(192, 192, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        int[] pl = "platz".equals(bild) ? plaetze(text) : null;
        p.setColor("em".equals(bild) ? ROT : DUNKEL);
        c.drawRoundRect(0, 0, 192, 192, 44, 44, p);
        if (pl != null) schrift(c, pl[0] + ".", 96, 150, 150, GELB, anton, Paint.Align.CENTER, 160);
        else if ("em".equals(bild)) kluntje(c, "400", WEISS);
        else if ("zurueck".equals(bild)) kluntje(c, "+20", GELB);
        else if ("kauf".equals(bild)) schrift(c, "€", 96, 150, 150, GELB, anton, Paint.Align.CENTER, 160);
        else kugel(c, 96, 96, 62);
        return b;
    }

    private void kluntje(Canvas c, String zahl, int farbe) {
        schrift(c, zahl, 96, 112, 88, farbe, anton, Paint.Align.CENTER, 170);
        schrift(c, "Kluntje", 96, 154, 38, WEISS, dm, Paint.Align.CENTER, 170);
    }

    private void kopf(Canvas c, String t) { schrift(c, t, 48, 92, 54, WEISS, anton, Paint.Align.LEFT, 820); }

    private void zeile(Canvas c, int nr, String links, String t, String rechts, boolean rot) {
        float y = 124 + nr * 126;
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(rot ? ROT : GRAU);
        c.drawRoundRect(44, y, 980, y + 118, 22, 22, p);
        schrift(c, links, 112, y + 88, 82, rot ? WEISS : GELB, anton, Paint.Align.CENTER, 110);
        schrift(c, t, 188, y + 78, 54, WEISS, dm, Paint.Align.LEFT, rechts.isEmpty() ? 752 : 490);
        if (!rechts.isEmpty()) schrift(c, rechts, 940, y + 80, 58, rot ? WEISS : GELB, anton, Paint.Align.RIGHT, 260);
    }

    // Wird kleiner, bis der Text in die Breite passt
    private static void schrift(Canvas c, String t, float x, float y, float gross, int farbe, Typeface f, Paint.Align a, float breite) {
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        p.setTypeface(f);
        p.setColor(farbe);
        p.setTextAlign(a);
        p.setTextSize(gross);
        float w = p.measureText(t);
        if (w > breite) { p.setTextSize(gross * breite / w); y -= (gross - p.getTextSize()) * .36f; }   // bleibt in der Mitte der Zeile
        c.drawText(t, x, y, p);
    }

    private static void pfeil(Canvas c, float x, float y, boolean hoch, int farbe) {
        Path w = new Path();
        float s = hoch ? 1 : -1;
        w.moveTo(x, y - 17 * s); w.lineTo(x + 20, y + 17 * s); w.lineTo(x - 20, y + 17 * s); w.close();
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(farbe);
        c.drawPath(w, p);
    }

    private static void kugel(Canvas c, float x, float y, float r) {
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setShader(new RadialGradient(x - r * .28f, y - r * .4f, r * 1.6f, new int[] { 0xFFFF5A5F, 0xFFD9202C, 0xFF7D0C14 }, new float[] { 0, .45f, 1 }, Shader.TileMode.CLAMP));
        c.drawCircle(x, y, r, p);
        p.setShader(null);
        p.setColor(0xFF1A0507);
        float d = r * .23f;
        for (float[] l : new float[][] { { 0, -d }, { -d, 0 }, { d, 0 }, { 0, d } }) c.drawCircle(x + l[0], y + l[1], r * .09f, p);
        p.setColor(0x99FFFFFF);
        p.setStyle(Paint.Style.STROKE);
        p.setStrokeWidth(r * .12f);
        p.setStrokeCap(Paint.Cap.ROUND);
        c.drawArc(x - r * .74f, y - r * .74f, x + r * .74f, y + r * .74f, 195, 64, false, p);
    }
}
