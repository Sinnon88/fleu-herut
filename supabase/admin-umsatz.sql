-- Admin-Menü: geschätzter Umsatz aus den Käufen im Spiel (29.12.2026)
-- Zwei neue Tabellen (nur für den Server lesbar), eine neue Spalte in store_downloads und eine Lese-Funktion für Admin-Konten.
-- Ändert keine vorhandene Funktion und keinen Kauf. Kann beliebig oft laufen.
-- Reihenfolge: erst dieses Skript, dann die Edge Function „downloads“ neu einspielen (sie füllt die Tabellen).
-- Voraussetzung: kaeufe-v18.29.sql (iap_kaeufe) und admin-downloads.sql (store_downloads).
--
-- Woher ein Betrag kommt, in dieser Reihenfolge:
--   1. Google: Abrechnung der einzelnen Bestellung (store_betraege). Apple: Preis und Erlös je Stück aus dem Verkaufsbericht (store_preise).
--   2. sonst die Preisliste unten, Erlös vorsichtig gerechnet: ohne 19 % MwSt., minus 30 % Store-Anteil (Abos bei Google 15 %).
-- brutto = das hat der Spieler bezahlt, mit MwSt. · netto = das bleibt nach MwSt. und Store-Anteil.
-- Testkäufe (Sandbox) und erstattete Käufe zählen nicht mit.
-- Rückbau: drop function if exists public.admin_umsatz(int); drop table if exists public.store_betraege, public.store_preise;
--          (die Spalte store_downloads.kauf kann bleiben, die neue Edge Function braucht sie)
create table if not exists public.store_betraege (   -- je Bestellung, bisher nur Google
  store text not null check (store in ('apple', 'google')),
  txn text not null,                -- wie iap_kaeufe.txn
  brutto numeric(10,2) not null,
  netto numeric(10,2) not null,
  zeit timestamptz,                 -- Zeitpunkt der Bestellung (bei Verlängerungen genauer als iap_kaeufe.gekauft)
  stand timestamptz not null default now(),
  primary key (store, txn));
create table if not exists public.store_preise (     -- je Produkt, bisher nur Apple: letzter Stand aus dem Verkaufsbericht
  store text not null check (store in ('apple', 'google')),
  produkt text not null,
  brutto numeric(10,2) not null,
  netto numeric(10,2) not null,
  tag date not null,
  primary key (store, produkt));
alter table public.store_betraege enable row level security;
alter table public.store_preise enable row level security;
revoke all on public.store_betraege, public.store_preise from public, anon, authenticated;
alter table public.store_downloads add column if not exists kauf boolean not null default false;   -- Apple: Käufe dieses Tages schon gelesen

create or replace function public.admin_umsatz(p_tage int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tage int := least(greatest(coalesce(p_tage, 30), 7), 90); v_ab date := _today() - (v_tage - 1); v jsonb;
begin
  perform _admin_pflicht();
  with liste(produkt, preis) as (values ('kluntje_500', 0.99), ('kluntje_1200', 1.99), ('kluntje_3500', 4.99), ('kluntje_8000', 9.99), ('fleupass', 0.99), ('fleupass_plus', 1.99)),
  alle as (
    select k.store, k.produkt, k.widerrufen is null as gilt, (b.txn is not null or p.produkt is not null) as echt,
           (coalesce(b.zeit, case when k.store = 'google' and k.kl = 0 then k.erstellt end, k.gekauft, k.erstellt) at time zone 'Europe/Berlin')::date as tag,
           coalesce(b.brutto, p.brutto, l.preis, 0) as brutto,
           coalesce(b.netto, p.netto, round(l.preis / 1.19 * case when k.store = 'google' and k.kl = 0 then 0.85 else 0.70 end, 2), 0) as netto
      from iap_kaeufe k
      left join store_betraege b on b.store = k.store and b.txn = k.txn
      left join store_preise p on p.store = k.store and p.produkt = k.produkt
      left join liste l on l.produkt = k.produkt
     where k.umgebung is distinct from 'Sandbox'),
  g as (select * from alle where gilt)
  select jsonb_build_object(
    'gesamt', (select jsonb_build_object('n', count(*), 'echt', count(*) filter (where echt), 'brutto', coalesce(sum(brutto), 0), 'netto', coalesce(sum(netto), 0)) from g),
    'monat', (select jsonb_build_object('brutto', coalesce(sum(brutto), 0), 'netto', coalesce(sum(netto), 0)) from g where tag >= date_trunc('month', _today())::date),
    'heute', (select jsonb_build_object('brutto', coalesce(sum(brutto), 0), 'netto', coalesce(sum(netto), 0)) from g where tag = _today()),
    'produkte', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select produkt, store, count(*) as n, count(*) filter (where not gilt) as erstattet,
        coalesce(sum(brutto) filter (where gilt), 0) as brutto, coalesce(sum(netto) filter (where gilt), 0) as netto from alle where tag >= v_ab group by produkt, store order by produkt, store) x),
    'tage', (select jsonb_agg(jsonb_build_object('tag', t.d, 'brutto', coalesce(s.b, 0), 'netto', coalesce(s.n, 0)) order by t.d)
      from (select v_ab + i as d from generate_series(0, v_tage - 1) i) t
      left join (select tag, sum(brutto) b, sum(netto) n from g group by tag) s on s.tag = t.d)) into v;
  return v;
end $$;
revoke all on function public.admin_umsatz(int) from public, anon;
grant execute on function public.admin_umsatz(int) to authenticated;
notify pgrst, 'reload schema';
