package shop.bosselstuuv.fleuherut;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import com.android.billingclient.api.AccountIdentifiers;
import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.ConsumeParams;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;

// v18.30: Käufe über Google Play (Play Billing Library). Gleiche Schnittstelle wie das iPhone-Plugin „FleuStore“:
// products, buy, finish, unfinished, entitlements, restore, manage + Ereignis „tx“.
// tx = purchaseToken. Gutgeschrieben wird nur über den Server (Supabase-Funktion „iap“ fragt Google selbst);
// erst danach schließt das Spiel den Kauf ab (finish: Paket verbrauchen bzw. Abo bestätigen).
@CapacitorPlugin(name = "FleuStore")
public class FleuStorePlugin extends Plugin implements PurchasesUpdatedListener {
    private static final int OK = BillingClient.BillingResponseCode.OK;
    private BillingClient client;
    private final List<Runnable> waiting = new ArrayList<>();
    private final List<PluginCall> waitingCalls = new ArrayList<>();
    private boolean connecting = false;
    private final Map<String, ProductDetails> cache = new HashMap<>();
    private final Map<String, Purchase> known = new HashMap<>();
    private final Set<String> subIds = new HashSet<>();
    private PluginCall buyCall;
    private String buyId;

    @Override
    public void load() {
        client = BillingClient.newBuilder(getContext())
            .setListener(this)
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .build();
    }

    // Verbindung zu Google Play herstellen (bzw. nach einer Unterbrechung neu), dann r ausführen
    private void ready(PluginCall call, Runnable r) {
        synchronized (this) {
            if (client.isReady()) { r.run(); return; }
            waiting.add(r);
            waitingCalls.add(call);
            if (connecting) return;
            connecting = true;
        }
        client.startConnection(new BillingClientStateListener() {
            @Override
            public void onBillingSetupFinished(BillingResult res) {
                List<Runnable> rs;
                List<PluginCall> cs;
                synchronized (FleuStorePlugin.this) {
                    connecting = false;
                    rs = new ArrayList<>(waiting);
                    cs = new ArrayList<>(waitingCalls);
                    waiting.clear();
                    waitingCalls.clear();
                }
                if (res.getResponseCode() == OK) {
                    for (Runnable x : rs) x.run();
                } else {
                    for (PluginCall c : cs) if (c != null) c.reject("Google Play ist gerade nicht erreichbar (" + res.getResponseCode() + ")", "unavailable");
                }
            }

            @Override
            public void onBillingServiceDisconnected() {
                synchronized (FleuStorePlugin.this) { connecting = false; }
            }
        });
    }

    private static List<String> strings(JSArray a) {
        List<String> out = new ArrayList<>();
        if (a == null) return out;
        for (int i = 0; i < a.length(); i++) {
            String s = a.optString(i, null);
            if (s != null && !s.isEmpty()) out.add(s);
        }
        return out;
    }

    private void details(List<String> ids, String type, Consumer<List<ProductDetails>> done) {
        if (ids.isEmpty()) { done.accept(new ArrayList<>()); return; }
        List<QueryProductDetailsParams.Product> ps = new ArrayList<>();
        for (String id : ids) ps.add(QueryProductDetailsParams.Product.newBuilder().setProductId(id).setProductType(type).build());
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(ps).build(), (res, result) -> {
            List<ProductDetails> l = new ArrayList<>();
            if (res.getResponseCode() == OK && result != null && result.getProductDetailsList() != null) l.addAll(result.getProductDetailsList());
            for (ProductDetails d : l) {
                cache.put(d.getProductId(), d);
                if (BillingClient.ProductType.SUBS.equals(d.getProductType())) subIds.add(d.getProductId());
            }
            done.accept(l);
        });
    }

    // Abo: Basis-Abo (ohne Sonderangebot) nehmen
    private static ProductDetails.SubscriptionOfferDetails baseOffer(ProductDetails d) {
        List<ProductDetails.SubscriptionOfferDetails> l = d.getSubscriptionOfferDetails();
        if (l == null || l.isEmpty()) return null;
        for (ProductDetails.SubscriptionOfferDetails o : l) if (o.getOfferId() == null) return o;
        return l.get(0);
    }

    private static JSObject productJson(ProductDetails d) {
        JSObject o = new JSObject();
        o.put("id", d.getProductId());
        o.put("title", d.getName());
        if (BillingClient.ProductType.SUBS.equals(d.getProductType())) {
            o.put("kind", "sub");
            ProductDetails.SubscriptionOfferDetails b = baseOffer(d);
            if (b != null) {
                List<ProductDetails.PricingPhase> ph = b.getPricingPhases().getPricingPhaseList();
                if (!ph.isEmpty()) {
                    ProductDetails.PricingPhase last = ph.get(ph.size() - 1);
                    o.put("price", last.getFormattedPrice());
                    o.put("value", (Object) Double.valueOf(last.getPriceAmountMicros() / 1e6));
                    o.put("currency", last.getPriceCurrencyCode());
                    o.put("period", last.getBillingPeriod());
                }
            }
        } else {
            o.put("kind", "pack");
            ProductDetails.OneTimePurchaseOfferDetails od = d.getOneTimePurchaseOfferDetails();
            if (od != null) {
                o.put("price", od.getFormattedPrice());
                o.put("value", (Object) Double.valueOf(od.getPriceAmountMicros() / 1e6));
                o.put("currency", od.getPriceCurrencyCode());
            }
        }
        return o;
    }

    private String kindOf(Purchase p) {
        for (String id : p.getProducts()) if (subIds.contains(id)) return "sub";
        return "pack";
    }

    private JSObject info(Purchase p, String kind) {
        known.put(p.getPurchaseToken(), p);
        JSObject o = new JSObject();
        List<String> prods = p.getProducts();
        o.put("tx", p.getPurchaseToken());
        o.put("id", prods.isEmpty() ? "" : prods.get(0));
        o.put("order", p.getOrderId() == null ? "" : p.getOrderId());
        o.put("kind", kind != null ? kind : kindOf(p));
        int st = p.getPurchaseState();
        o.put("state", st == Purchase.PurchaseState.PURCHASED ? "ok" : (st == Purchase.PurchaseState.PENDING ? "pending" : "unknown"));
        o.put("date", p.getPurchaseTime());
        o.put("acked", p.isAcknowledged());
        o.put("auto", p.isAutoRenewing());
        AccountIdentifiers a = p.getAccountIdentifiers();
        if (a != null && a.getObfuscatedAccountId() != null) o.put("account", a.getObfuscatedAccountId());
        o.put("store", "google");
        o.put("env", "Google");
        return o;
    }

    // Gekaufte (nicht nur angefangene) Käufe eines Typs
    private void owned(String type, Consumer<List<Purchase>> done) {
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build(), (res, list) -> {
            List<Purchase> out = new ArrayList<>();
            if (res.getResponseCode() == OK && list != null) {
                for (Purchase p : list) {
                    known.put(p.getPurchaseToken(), p);
                    if (BillingClient.ProductType.SUBS.equals(type)) subIds.addAll(p.getProducts());
                    if (p.getPurchaseState() == Purchase.PurchaseState.PURCHASED) out.add(p);
                }
            }
            done.accept(out);
        });
    }

    /** Preise aus Google Play (in der Währung des Spielers). ids = alle Produkte, subs = davon die Abos */
    @PluginMethod
    public void products(PluginCall call) {
        List<String> ids = strings(call.getArray("ids"));
        List<String> subs = strings(call.getArray("subs"));
        subIds.addAll(subs);
        List<String> packs = new ArrayList<>();
        for (String id : ids) if (!subs.contains(id)) packs.add(id);
        ready(call, () -> details(packs, BillingClient.ProductType.INAPP, a -> details(subs, BillingClient.ProductType.SUBS, b -> {
            JSArray out = new JSArray();
            for (ProductDetails d : a) out.put(productJson(d));
            for (ProductDetails d : b) out.put(productJson(d));
            JSObject r = new JSObject();
            r.put("products", out);
            call.resolve(r);
        })));
    }

    @PluginMethod
    public void buy(PluginCall call) {
        String id = call.getString("id");
        String acc = call.getString("account");
        if (id == null || id.isEmpty() || acc == null || acc.isEmpty()) { call.reject("Produkt oder Konto fehlt", "args"); return; }
        boolean sub = Boolean.TRUE.equals(call.getBoolean("sub", false)) || subIds.contains(id);
        if (sub) subIds.add(id);
        synchronized (this) {
            if (buyCall != null) { call.reject("Es läuft schon ein Kauf", "busy"); return; }
        }
        ready(call, () -> {
            ProductDetails d = cache.get(id);
            if (d != null) { launch(call, d, acc, sub); return; }
            details(Collections.singletonList(id), sub ? BillingClient.ProductType.SUBS : BillingClient.ProductType.INAPP, l -> {
                if (l.isEmpty()) call.reject("Produkt nicht gefunden", "noproduct");
                else launch(call, l.get(0), acc, sub);
            });
        });
    }

    private void launch(PluginCall call, ProductDetails d, String acc, boolean sub) {
        if (!sub) { start(call, d, acc, null); return; }
        // Wechsel Fleu-Pass ↔ Fleu-Pass Plus: das laufende Abo wird ersetzt (kein zweites Abo)
        owned(BillingClient.ProductType.SUBS, list -> {
            String old = null;
            for (Purchase p : list) if (!p.getProducts().contains(d.getProductId())) old = p.getPurchaseToken();
            start(call, d, acc, old);
        });
    }

    private void start(PluginCall call, ProductDetails d, String acc, String oldToken) {
        BillingFlowParams.ProductDetailsParams.Builder pb = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d);
        boolean sub = BillingClient.ProductType.SUBS.equals(d.getProductType());
        if (sub) {
            ProductDetails.SubscriptionOfferDetails o = baseOffer(d);
            if (o == null) { call.reject("Abo-Angebot nicht gefunden", "nooffer"); return; }
            pb.setOfferToken(o.getOfferToken());
        }
        BillingFlowParams.Builder fb = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(Collections.singletonList(pb.build()))
            .setObfuscatedAccountId(acc);
        if (sub && oldToken != null) {
            // teurer (Plus): sofort, Restzeit wird angerechnet · günstiger: sofort, Restguthaben verlängert die Laufzeit
            int mode = d.getProductId().endsWith("_plus")
                ? BillingFlowParams.SubscriptionUpdateParams.ReplacementMode.CHARGE_PRORATED_PRICE
                : BillingFlowParams.SubscriptionUpdateParams.ReplacementMode.WITH_TIME_PRORATION;
            fb.setSubscriptionUpdateParams(BillingFlowParams.SubscriptionUpdateParams.newBuilder()
                .setOldPurchaseToken(oldToken)
                .setSubscriptionReplacementMode(mode)
                .build());
        }
        Activity a = getActivity();
        if (a == null) { call.reject("App ist nicht im Vordergrund", "noactivity"); return; }
        BillingFlowParams params = fb.build();
        a.runOnUiThread(() -> {
            synchronized (this) {
                if (buyCall != null) { call.reject("Es läuft schon ein Kauf", "busy"); return; }
                buyCall = call;
                buyId = d.getProductId();
            }
            BillingResult r = client.launchBillingFlow(a, params);
            if (r.getResponseCode() != OK) {
                PluginCall c;
                synchronized (this) { c = buyCall; buyCall = null; buyId = null; }
                if (c != null) respond(c, r, null, d.getProductId());
            }
        });
    }

    private void respond(PluginCall c, BillingResult r, List<Purchase> list, String want) {
        int code = r.getResponseCode();
        if (code == OK) {
            Purchase hit = null;
            if (list != null) {
                for (Purchase p : list) if (p.getProducts().contains(want)) hit = p;
                if (hit == null && !list.isEmpty()) hit = list.get(0);
            }
            if (hit == null) { JSObject o = new JSObject(); o.put("status", "unknown"); c.resolve(o); return; }
            JSObject o = info(hit, subIds.contains(want) ? "sub" : null);
            o.put("status", hit.getPurchaseState() == Purchase.PurchaseState.PENDING ? "pending" : "ok");
            c.resolve(o);
        } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
            JSObject o = new JSObject(); o.put("status", "cancel"); c.resolve(o);
        } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            JSObject o = new JSObject(); o.put("status", "owned"); c.resolve(o);
        } else {
            String msg = r.getDebugMessage();
            c.reject(msg != null && !msg.isEmpty() ? msg : "Google Play meldet Fehler " + code, "billing" + code);
        }
    }

    @Override
    public void onPurchasesUpdated(BillingResult r, List<Purchase> list) {
        PluginCall c;
        String want;
        synchronized (this) { c = buyCall; want = buyId; buyCall = null; buyId = null; }
        if (c != null) { respond(c, r, list, want); return; }
        // Kauf ohne offenes Kauf-Fenster (z. B. ausstehende Zahlung jetzt bestätigt): ans Spiel melden
        if (r.getResponseCode() == OK && list != null) {
            for (Purchase p : list) if (p.getPurchaseState() == Purchase.PurchaseState.PURCHASED) notifyListeners("tx", info(p, null));
        }
    }

    /** Kauf abschließen, nachdem der Server ihn verbucht hat: Paket verbrauchen (wieder kaufbar) bzw. Abo bestätigen */
    @PluginMethod
    public void finish(PluginCall call) {
        String tx = call.getString("tx", "");
        if (tx == null || tx.isEmpty()) { call.reject("tx fehlt", "args"); return; }
        Purchase p = known.get(tx);
        String kind = call.getString("kind", p != null ? kindOf(p) : "pack");
        ready(call, () -> {
            if ("sub".equals(kind)) {
                if (p != null && p.isAcknowledged()) { JSObject o = new JSObject(); o.put("ok", true); call.resolve(o); return; }
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(tx).build(), r -> {
                    JSObject o = new JSObject(); o.put("ok", r.getResponseCode() == OK); call.resolve(o);
                });
            } else {
                client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(tx).build(), (r, t) -> {
                    known.remove(tx);
                    JSObject o = new JSObject(); o.put("ok", r.getResponseCode() == OK); call.resolve(o);
                });
            }
        });
    }

    // Pakete, die noch nicht verbraucht sind, und laufende Abos (der Server gleicht deren Stand ab)
    private void all(PluginCall call, String status) {
        ready(call, () -> owned(BillingClient.ProductType.INAPP, packs -> owned(BillingClient.ProductType.SUBS, subs -> {
            JSArray out = new JSArray();
            for (Purchase p : packs) out.put(info(p, "pack"));
            for (Purchase p : subs) out.put(info(p, "sub"));
            JSObject r = new JSObject();
            if (status != null) r.put("status", status);
            r.put("list", out);
            call.resolve(r);
        })));
    }

    @PluginMethod
    public void unfinished(PluginCall call) { all(call, null); }

    @PluginMethod
    public void restore(PluginCall call) { all(call, "ok"); }

    /** Laufende Abos dieses Google-Kontos */
    @PluginMethod
    public void entitlements(PluginCall call) {
        ready(call, () -> owned(BillingClient.ProductType.SUBS, subs -> {
            JSArray out = new JSArray();
            for (Purchase p : subs) out.put(info(p, "sub"));
            JSObject r = new JSObject();
            r.put("list", out);
            call.resolve(r);
        }));
    }

    /** Abo-Verwaltung in Google Play öffnen */
    @PluginMethod
    public void manage(PluginCall call) {
        String id = call.getString("id");
        String url = "https://play.google.com/store/account/subscriptions?package=" + getContext().getPackageName()
            + (id != null && !id.isEmpty() ? "&sku=" + Uri.encode(id) : "");
        Activity a = getActivity();
        try {
            Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
            if (a != null) a.startActivity(i);
            else { i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); getContext().startActivity(i); }
            call.resolve();
        } catch (Exception e) {
            call.reject("Google Play konnte nicht geöffnet werden", "manage");
        }
    }
}
