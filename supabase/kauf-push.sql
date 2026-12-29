-- Push an die Admin-Konten bei jedem Kauf (18.44, 29.12.2026)
-- Voraussetzung: kaeufe-v18.29.sql (iap_kaeufe), kaeufe-v18.30.sql (pg_net), admin-menue (admin_konten, _admin, _admin_pflicht).
-- Danach die Edge Function „kauf-push“ einspielen („Verify JWT“ AUS). Ändert keine vorhandene Tabelle oder Funktion, kann beliebig oft laufen.
--
-- Ablauf: Neue Zeile in iap_kaeufe → Auslöser ruft nach dem Buchen die Function mit der Kauf-Nummer → sie liest den Kauf selbst
-- aus der Datenbank und schickt die Meldung über Firebase Cloud Messaging an die Android-Handys der Admin-Konten.
-- Ein Fehler hier darf nie einen Kauf aufhalten: Der Auslöser fängt alles ab.
-- Testkäufe (Sandbox) melden sich nur, wenn ein Admin selbst gekauft hat.
-- Rückbau: drop trigger if exists kauf_push on public.iap_kaeufe; drop function if exists public._kauf_push(), public.push_einrichtung(),
--   public.push_anmelden(text, text), public.push_abmelden(text); drop table if exists public.push_geraete, public.push_gesendet, public.push_firebase;

-- Handys, auf denen gerade ein Admin-Konto angemeldet ist
create table if not exists public.push_geraete (
  token    text primary key check (char_length(token) between 20 and 4096),
  user_id  uuid not null references auth.users(id) on delete cascade,
  modell   text not null default '',
  zeit     timestamptz not null default now()
);
-- Jeder Kauf wird genau einmal gemeldet
create table if not exists public.push_gesendet (
  kauf   bigint primary key references public.iap_kaeufe(id) on delete cascade,
  zeit   timestamptz not null default now(),
  n      int not null default 0,       -- Handys erreicht
  fehler text
);
-- Kennungen der Android-App bei Firebase (Projekteinstellungen, Datei google-services.json). Eine Zeile, die App holt sie sich nur für Admins:
--   insert into push_firebase (projekt, app, schluessel, sender) values ('<project_id>', '<mobilesdk_app_id>', '<current_key>', '<project_number>');
create table if not exists public.push_firebase (
  id boolean primary key default true check (id),
  projekt text not null, app text not null, schluessel text not null, sender text not null
);
alter table public.push_geraete enable row level security;
alter table public.push_gesendet enable row level security;
alter table public.push_firebase enable row level security;
revoke all on public.push_geraete, public.push_gesendet, public.push_firebase from public, anon, authenticated;

-- Für die App: null = kein Admin (oder noch nicht eingerichtet), sonst die Kennungen
create or replace function public.push_einrichtung() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('projekt', f.projekt, 'app', f.app, 'schluessel', f.schluessel, 'sender', f.sender) from push_firebase f where _admin()
$$;
create or replace function public.push_anmelden(p_token text, p_modell text default '') returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  insert into push_geraete as g (token, user_id, modell) values (p_token, auth.uid(), left(coalesce(p_modell, ''), 60))
  on conflict (token) do update set user_id = excluded.user_id, modell = excluded.modell, zeit = now();
end $$;
-- Wer das Token kennt, sitzt am Handy: darf auch das nächste Konto auf demselben Handy
create or replace function public.push_abmelden(p_token text) returns void
language sql security definer set search_path = public as $$ delete from push_geraete where token = p_token $$;

create or replace function public._kauf_push() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.umgebung is distinct from 'Sandbox' or exists (select 1 from admin_konten a where a.user_id = new.user_id))
     and exists (select 1 from push_geraete) then
    perform net.http_post(
      url     := 'https://viumdieisapdmcgwribj.supabase.co/functions/v1/kauf-push',
      body    := jsonb_build_object('kauf', new.id),
      headers := '{"Content-Type":"application/json"}'::jsonb,
      timeout_milliseconds := 15000);
  end if;
  return null;
exception when others then
  raise warning 'kauf_push: %', sqlerrm;
  return null;
end $$;
drop trigger if exists kauf_push on public.iap_kaeufe;
create trigger kauf_push after insert on public.iap_kaeufe for each row execute function public._kauf_push();

revoke all on function public._kauf_push(), public.push_einrichtung(), public.push_anmelden(text, text), public.push_abmelden(text) from public, anon, authenticated;
grant execute on function public.push_einrichtung(), public.push_anmelden(text, text), public.push_abmelden(text) to authenticated;
notify pgrst, 'reload schema';
