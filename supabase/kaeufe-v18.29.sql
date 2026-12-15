-- Fleu herut! · Zusatz v18.29: Käufe – Kluntje-Pakete und Fleu-Pass (App Store, später Google Play)
-- Einmal im Supabase SQL Editor ausführen (darf mehrfach laufen). Braucht _me() und _book() aus setup.sql.
--
-- So läuft ein Kauf:
--   1. Die App kauft bei Apple (bzw. Google) und schickt nur die Transaktions-Nummer an die Edge Function „iap“.
--   2. „iap“ fragt Apple direkt nach dem Kauf (App Store Server API) und ruft dann die Funktionen hier auf.
--   3. Erst wenn der Server den Kauf verbucht hat, schließt die App ihn bei Apple ab.
-- Jeder Kauf wird genau einmal gutgeschrieben (eindeutige Transaktions-Nummer). Spieler können die Tabellen
-- weder lesen noch ändern; ihren eigenen Pass sehen sie über my_pass(), den Pass-Tagesbonus holen sie mit
-- claim_pass_bonus(). Erstattungen meldet Apple an „iap“, dann werden die Kluntje wieder abgezogen.

-- Produkte (gleiche Kennungen bei Apple und Google)
create or replace function public._iap_menge(p_produkt text) returns int
language sql immutable as $$
  select case p_produkt when 'kluntje_500' then 500 when 'kluntje_1200' then 1200
                        when 'kluntje_3500' then 3500 when 'kluntje_8000' then 8000 end
$$;
create or replace function public._iap_stufe(p_produkt text) returns int
language sql immutable as $$
  select case p_produkt when 'fleupass' then 1 when 'fleupass_plus' then 2 end
$$;

-- Alle Käufe (Kluntje-Pakete und jede Abo-Zahlung, die geprüft wurde)
create table if not exists public.iap_kaeufe (
  id          bigserial primary key,
  store       text not null check (store in ('apple', 'google')),
  txn         text not null,                    -- Apple: transactionId · Google: orderId
  orig        text,                             -- Apple: originalTransactionId · Google: purchaseToken
  user_id     uuid references auth.users(id) on delete set null,   -- Konto gelöscht → Kauf bleibt ohne Personenbezug
  produkt     text not null,
  kl          int  not null default 0,          -- gutgeschriebene Kluntje (0 bei Abo-Zahlungen)
  umgebung    text,                             -- Production | Sandbox (Sandbox = TestFlight und Apple-Prüfung)
  gekauft     timestamptz,
  erstellt    timestamptz not null default now(),
  widerrufen  timestamptz,                      -- von Apple/Google erstattet
  ab          int not null default 0,           -- bei Erstattung wieder abgezogene Kluntje
  unique (store, txn)
);
create index if not exists iap_kaeufe_user on public.iap_kaeufe (user_id);
alter table public.iap_kaeufe enable row level security;   -- keine Richtlinien: nur über die Funktionen
revoke all on public.iap_kaeufe from anon, authenticated;

-- Fleu-Pass je Konto (ein Abo pro Konto; das Abo selbst verwaltet Apple bzw. Google)
create table if not exists public.fleu_pass (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  store       text not null check (store in ('apple', 'google')),
  orig        text not null,                    -- Apple: originalTransactionId · Google: purchaseToken
  produkt     text not null,
  stufe       int  not null check (stufe in (1, 2)),   -- 1 = Fleu-Pass · 2 = Fleu-Pass Plus
  bis         timestamptz not null,             -- bezahlt bis (inkl. Kulanzzeit bei Zahlungsproblemen)
  verlaengert boolean not null default true,    -- verlängert sich automatisch (false = gekündigt, läuft aus)
  umgebung    text,
  bonus_tag   date,                             -- letzter Tag, an dem der Pass-Tagesbonus abgeholt wurde
  seit        timestamptz not null default now(),
  geaendert   timestamptz not null default now(),
  unique (store, orig)
);
alter table public.fleu_pass enable row level security;
revoke all on public.fleu_pass from anon, authenticated;

create or replace function public._pass_info(p_uid uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when f.user_id is null then null else jsonb_build_object(
           'stufe', f.stufe, 'produkt', f.produkt, 'bis', f.bis, 'aktiv', f.bis > now(),
           'verlaengert', f.verlaengert, 'store', f.store,
           'bonus', f.bis > now() and (f.bonus_tag is null or f.bonus_tag < (now() at time zone 'Europe/Berlin')::date)) end
  from (select 1) x left join fleu_pass f on f.user_id = p_uid
$$;

-- Kluntje-Paket gutschreiben (nur „iap“). Zweiter Aufruf mit derselben Transaktion bucht nichts mehr.
create or replace function public._iap_kluntje(p_uid uuid, p_store text, p_txn text, p_orig text, p_produkt text,
                                               p_env text, p_zeit timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_n int := _iap_menge(p_produkt); v_id bigint; v_kl int;
begin
  if v_n is null then raise exception 'unbekanntes Produkt: %', p_produkt; end if;
  if coalesce(p_txn, '') = '' then raise exception 'Transaktion fehlt'; end if;
  if not exists (select 1 from profiles where id = p_uid) then raise exception 'kein Profil für %', p_uid; end if;
  insert into iap_kaeufe (store, txn, orig, user_id, produkt, kl, umgebung, gekauft)
  values (p_store, p_txn, p_orig, p_uid, p_produkt, v_n, p_env, p_zeit)
  on conflict (store, txn) do nothing
  returning id into v_id;
  if v_id is null then
    select kl into v_kl from profiles where id = p_uid;
    return jsonb_build_object('neu', false, 'n', 0, 'kl', v_kl);
  end if;
  return jsonb_build_object('neu', true, 'n', v_n,
    'kl', _book(p_uid, v_n, 'Kauf: ' || replace(to_char(v_n, 'FM999,999'), ',', '.') || ' Kluntje'));
end $$;

-- Erstattung (Apple/Google meldet sie): Kauf markieren, gutgeschriebene Kluntje wieder abziehen
-- (höchstens so viele, wie das Konto noch hat – ins Minus geht niemand).
create or replace function public._iap_widerruf(p_store text, p_txn text, p_zeit timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r iap_kaeufe; v_kl int; v_ab int := 0;
begin
  update iap_kaeufe set widerrufen = coalesce(p_zeit, now())
   where store = p_store and txn = p_txn and widerrufen is null
  returning * into r;
  if r.id is null then return jsonb_build_object('neu', false); end if;
  if r.user_id is not null and r.kl > 0 then
    select kl into v_kl from profiles where id = r.user_id for update;
    v_ab := least(r.kl, greatest(coalesce(v_kl, 0), 0));
    if v_ab > 0 then
      perform _book(r.user_id, -v_ab, 'Kauf erstattet: ' || replace(to_char(r.kl, 'FM999,999'), ',', '.') || ' Kluntje');
      update iap_kaeufe set ab = v_ab where id = r.id;
    end if;
  end if;
  return jsonb_build_object('neu', true, 'ab', v_ab);
end $$;

-- Fleu-Pass setzen/aktualisieren (nur „iap“, nach Prüfung bei Apple bzw. Google)
create or replace function public._iap_pass(p_uid uuid, p_store text, p_orig text, p_txn text, p_produkt text,
                                            p_bis timestamptz, p_auto boolean, p_env text, p_zeit timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_stufe int := _iap_stufe(p_produkt); v_other uuid;
begin
  if v_stufe is null then raise exception 'unbekanntes Abo: %', p_produkt; end if;
  if not exists (select 1 from profiles where id = p_uid) then return jsonb_build_object('fehler', 'kein_konto'); end if;
  -- ein Abo gehört genau einem Konto (wer mit einem anderen Spiel-Konto „wiederherstellt“, bekommt es nicht doppelt)
  select user_id into v_other from fleu_pass where store = p_store and orig = p_orig;
  if v_other is not null and v_other <> p_uid then return jsonb_build_object('fehler', 'anderes_konto'); end if;
  -- jede bezahlte Abo-Periode einmal festhalten (für Übersicht und Erstattungen)
  if coalesce(p_txn, '') <> '' then
    insert into iap_kaeufe (store, txn, orig, user_id, produkt, kl, umgebung, gekauft)
    values (p_store, p_txn, p_orig, p_uid, p_produkt, 0, p_env, p_zeit)
    on conflict (store, txn) do nothing;
  end if;
  insert into fleu_pass as f (user_id, store, orig, produkt, stufe, bis, verlaengert, umgebung)
  values (p_uid, p_store, p_orig, p_produkt, v_stufe, p_bis, coalesce(p_auto, true), p_env)
  on conflict (user_id) do update
     set store = excluded.store, orig = excluded.orig, produkt = excluded.produkt, stufe = excluded.stufe,
         bis = excluded.bis, verlaengert = excluded.verlaengert, umgebung = excluded.umgebung, geaendert = now(),
         seit = case when f.orig = excluded.orig then f.seit else now() end
   -- gleiches Abo: immer übernehmen (auch Kündigung/Erstattung) · anderes Abo: nur wenn das alte abgelaufen ist
   -- oder das neue länger läuft
   where f.orig = excluded.orig or f.bis <= now() or excluded.bis > f.bis;
  return jsonb_build_object('pass', _pass_info(p_uid));
end $$;

-- Für die App: eigener Pass (null = keiner)
create or replace function public.my_pass() returns jsonb
language sql stable security definer set search_path = public as $$
  select _pass_info(auth.uid())
$$;

-- Pass-Tagesbonus: zusätzlich zum normalen Tagesbonus (10) → Fleu-Pass +20 (= 30), Plus +50 (= 60).
-- Einmal pro Tag (deutsche Zeit), nur solange der Pass läuft.
create or replace function public.claim_pass_bonus() returns jsonb
language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); f fleu_pass; v_tag date := (now() at time zone 'Europe/Berlin')::date; v_n int;
begin
  update fleu_pass set bonus_tag = v_tag
   where user_id = p.id and bis > now() and (bonus_tag is null or bonus_tag < v_tag)
  returning * into f;
  if f.user_id is null then return jsonb_build_object('n', 0, 'kl', p.kl); end if;
  v_n := case f.stufe when 2 then 50 else 20 end;
  return jsonb_build_object('n', v_n, 'stufe', f.stufe,
    'kl', _book(p.id, v_n, case f.stufe when 2 then 'Fleu-Pass Plus: Tagesbonus' else 'Fleu-Pass: Tagesbonus' end));
end $$;

revoke all on function public._iap_menge(text), public._iap_stufe(text), public._pass_info(uuid),
  public._iap_kluntje(uuid, text, text, text, text, text, timestamptz), public._iap_widerruf(text, text, timestamptz),
  public._iap_pass(uuid, text, text, text, text, timestamptz, boolean, text, timestamptz) from public, anon, authenticated;
revoke all on function public.my_pass(), public.claim_pass_bonus() from public, anon;
grant execute on function public.my_pass(), public.claim_pass_bonus() to authenticated;

-- Übersicht zum Nachschauen/Exportieren (nur im Table Editor, nicht über die App)
create or replace view public.kaeufe_uebersicht with (security_invoker = on) as
select to_char(k.erstellt at time zone 'Europe/Berlin', 'DD.MM.YYYY HH24:MI') as datum,
       k.store, k.produkt, k.kl as kluntje, k.umgebung,
       coalesce(p.name, '(Konto gelöscht)') as spieler,
       case when k.widerrufen is not null then 'erstattet' || case when k.ab > 0 then ' (−' || k.ab || ' Kluntje)' else '' end else '' end as erstattung,
       k.txn, k.orig
from public.iap_kaeufe k left join public.profiles p on p.id = k.user_id
order by k.erstellt desc;
revoke all on public.kaeufe_uebersicht from anon, authenticated;

create or replace view public.fleu_pass_uebersicht with (security_invoker = on) as
select coalesce(p.name, '?') as spieler, case f.stufe when 2 then 'Fleu-Pass Plus' else 'Fleu-Pass' end as pass,
       to_char(f.bis at time zone 'Europe/Berlin', 'DD.MM.YYYY HH24:MI') as bis,
       case when f.bis <= now() then 'abgelaufen' when f.verlaengert then 'läuft' else 'gekündigt, läuft aus' end as status,
       f.store, f.umgebung, to_char(f.seit at time zone 'Europe/Berlin', 'DD.MM.YYYY') as seit
from public.fleu_pass f left join public.profiles p on p.id = f.user_id
order by f.bis desc;
revoke all on public.fleu_pass_uebersicht from anon, authenticated;
