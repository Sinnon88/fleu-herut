-- Push-Nachrichten (18.44, 29.12.2026): jeder Kauf mit Kassen-Sound an die Admin-Konten, Neuigkeiten an Spieler, die das eingeschaltet haben.
-- Voraussetzung: kaeufe-v18.29.sql (iap_kaeufe), kaeufe-v18.30.sql (pg_net, pg_cron), admin-menue (admin_konten, _admin, _admin_pflicht).
-- Danach die Edge Function „push“ einspielen („Verify JWT“ AUS). Ändert keine vorhandene Tabelle oder Funktion, kann beliebig oft laufen.
--
-- Kauf:       neue Zeile in iap_kaeufe → Auslöser ruft nach dem Buchen die Function mit der Kauf-Nummer. Ein Fehler hier darf nie einen Kauf aufhalten.
--             Testkäufe (Sandbox) melden sich nur, wenn ein Admin selbst gekauft hat.
-- Neuigkeit:  admin_push_senden (Admin-Menü) oder montags um 10 Uhr von selbst „Neue Woche, neue Strecke“ → Zeile in push_nachrichten → Function.
-- Die Function glaubt dem Aufruf nichts, sie liest alles selbst aus der Datenbank, und jede Meldung geht nur einmal raus.
-- Rückbau: select cron.unschedule('push-einzelmeisterschaft'); drop trigger if exists kauf_push on public.iap_kaeufe; drop function if exists public._kauf_push(), public._push_ruf(jsonb),
--   public._push_em(), public._push_heute(), public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text), public.admin_push(), public.admin_push_senden(text, text, boolean), public.admin_push_em(boolean);
--   drop table if exists public.push_geraete, public.push_gesendet, public.push_nachrichten, public.push_einstellung;

-- Handys, die Meldungen bekommen. news = hat Neuigkeiten eingeschaltet, zustimmung = seit wann (Nachweis der Einwilligung). kauf = nur Admin-Konten.
create table if not exists public.push_geraete (
  token      text primary key check (char_length(token) between 20 and 4096),
  user_id    uuid not null references auth.users(id) on delete cascade,
  art        text not null check (art in ('android', 'ios')),
  kauf       boolean not null default false,
  news       boolean not null default false,
  zustimmung timestamptz,
  modell     text not null default '',
  zeit       timestamptz not null default now()
);
create index if not exists push_geraete_user on public.push_geraete (user_id);
-- Jeder Kauf wird genau einmal gemeldet
create table if not exists public.push_gesendet (
  kauf   bigint primary key references public.iap_kaeufe(id) on delete cascade,
  zeit   timestamptz not null default now(),
  n      int not null default 0,       -- Handys erreicht
  fehler text
);
create table if not exists public.push_nachrichten (
  id       bigint generated always as identity primary key,
  art      text not null check (art in ('hand', 'em')),
  titel    text not null check (char_length(titel) between 1 and 50),
  text     text not null check (char_length(text) between 1 and 160),
  nur      uuid references auth.users(id) on delete cascade,        -- Test: nur an die Handys dieses Admins
  woche    text unique,                                             -- em: je Woche höchstens eine
  wer      uuid references auth.users(id) on delete set null,
  erstellt timestamptz not null default now(),
  begonnen timestamptz, fertig timestamptz,
  n int not null default 0, fehl int not null default 0, fehler text
);
-- Eine Zeile. projekt, app, schluessel, sender: Kennungen der Android-App bei Firebase (google-services.json: project_id, mobilesdk_app_id, current_key,
-- project_number). ios erst auf true, wenn die Secrets APNS_KEY und APNS_KEY_ID da sind. Solange beides fehlt, sieht im Spiel niemand etwas davon.
create table if not exists public.push_einstellung (
  id boolean primary key default true check (id),
  projekt text, app text, schluessel text, sender text,
  ios boolean not null default false,
  em_auto boolean not null default true
);
insert into public.push_einstellung (id) values (true) on conflict do nothing;
alter table public.push_geraete enable row level security;
alter table public.push_gesendet enable row level security;
alter table public.push_nachrichten enable row level security;
alter table public.push_einstellung enable row level security;
revoke all on public.push_geraete, public.push_gesendet, public.push_nachrichten, public.push_einstellung from public, anon, authenticated;

-- ---------- Spiel
create or replace function public.push_einrichtung() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('admin', _admin(), 'ios', e.ios,
    'android', case when e.app is not null then jsonb_build_object('projekt', e.projekt, 'app', e.app, 'schluessel', e.schluessel, 'sender', e.sender) end)
  from push_einstellung e where auth.uid() is not null
$$;
create or replace function public.push_anmelden(p_token text, p_art text, p_kauf boolean, p_news boolean, p_modell text default '') returns void
language plpgsql security definer set search_path = public as $$
declare v_kauf boolean := coalesce(p_kauf, false) and _admin();
begin
  if auth.uid() is null then raise exception 'nicht angemeldet' using errcode = '42501'; end if;
  if not (v_kauf or coalesce(p_news, false)) then delete from push_geraete where token = p_token; return; end if;
  insert into push_geraete as g (token, user_id, art, kauf, news, zustimmung, modell)
  values (p_token, auth.uid(), p_art, v_kauf, coalesce(p_news, false), case when p_news then now() end, left(coalesce(p_modell, ''), 60))
  on conflict (token) do update set user_id = excluded.user_id, art = excluded.art, kauf = excluded.kauf, news = excluded.news, modell = excluded.modell, zeit = now(),
    zustimmung = case when excluded.news then case when g.news and g.user_id = excluded.user_id then g.zustimmung else now() end end;
  delete from push_geraete where token in (select token from push_geraete where user_id = auth.uid() order by zeit desc offset 10);   -- höchstens 10 Handys je Konto
end $$;
-- Wer das Token kennt, sitzt am Handy: darf auch das nächste Konto auf demselben Handy
create or replace function public.push_abmelden(p_token text) returns void
language sql security definer set search_path = public as $$ delete from push_geraete where token = p_token $$;

-- ---------- Auslösen
create or replace function public._push_ruf(p_body jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform net.http_post(url := 'https://viumdieisapdmcgwribj.supabase.co/functions/v1/push', body := p_body,
    headers := '{"Content-Type":"application/json"}'::jsonb, timeout_milliseconds := 15000);
end $$;
create or replace function public._kauf_push() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.umgebung is distinct from 'Sandbox' or exists (select 1 from admin_konten a where a.user_id = new.user_id))
     and exists (select 1 from push_geraete where kauf) then
    perform _push_ruf(jsonb_build_object('kauf', new.id));
  end if;
  return null;
exception when others then
  raise warning 'kauf_push: %', sqlerrm;
  return null;
end $$;
drop trigger if exists kauf_push on public.iap_kaeufe;
create trigger kauf_push after insert on public.iap_kaeufe for each row execute function public._kauf_push();

-- Montags um 10 Uhr deutscher Zeit. pg_cron rechnet in UTC, darum zwei Läufe, von denen nur der passende etwas tut.
create or replace function public._push_heute() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from push_nachrichten where nur is null and (erstellt at time zone 'Europe/Berlin')::date = (now() at time zone 'Europe/Berlin')::date and not (fertig is not null and n = 0));
$$;
create or replace function public._push_em() returns void
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if extract(hour from now() at time zone 'Europe/Berlin') <> 10 or not (select em_auto from push_einstellung) or not exists (select 1 from push_geraete where news) or _push_heute() then return; end if;
  insert into push_nachrichten (art, titel, text, woche)
  values ('em', 'Neue Woche, neue Strecke!', 'Die Einzelmeisterschaft geht wieder los. Dein erster Versuch am Tag ist gratis.', _week())
  on conflict (woche) do nothing returning id into v_id;
  if v_id is not null then perform _push_ruf(jsonb_build_object('nachricht', v_id)); end if;
end $$;
select cron.schedule('push-einzelmeisterschaft', '0 8,9 * * 1', 'select public._push_em()');

-- ---------- Admin-Menü
create or replace function public.admin_push() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'bereit', (select jsonb_build_object('android', app is not null, 'ios', ios) from push_einstellung), 'em_auto', (select em_auto from push_einstellung),
    'spieler', (select count(distinct user_id) from push_geraete where news),
    'android', (select count(*) from push_geraete where news and art = 'android'), 'ios', (select count(*) from push_geraete where news and art = 'ios'),
    'meine', (select count(*) from push_geraete where user_id = auth.uid()),
    'liste', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select m.id, m.art, m.titel, m.text, m.nur is not null as test, m.erstellt as zeit, m.fertig is not null as fertig, m.n, m.fehl, m.fehler, p.name as von
      from push_nachrichten m left join profiles p on p.id = m.wer order by m.id desc limit 30) x));
end $$;
create or replace function public.admin_push_senden(p_titel text, p_text text, p_test boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_titel text := trim(coalesce(p_titel, '')); v_text text := trim(coalesce(p_text, '')); v_id bigint;
begin
  perform _admin_pflicht();
  if v_titel = '' or v_text = '' then raise exception 'Überschrift und Text dürfen nicht leer sein.'; end if;
  if char_length(v_titel) > 50 or char_length(v_text) > 160 then raise exception 'Zu lang: höchstens 50 Zeichen für die Überschrift, 160 für den Text.'; end if;
  perform pg_advisory_xact_lock(hashtext('admin_push_senden'));
  -- Niemand soll zugespammt werden: an alle höchstens eine Nachricht am Tag, der Montags-Hinweis zählt mit. Kam eine bei niemandem an, zählt sie nicht.
  if p_test is not true and _push_heute() then raise exception 'Heute ging schon eine Nachricht an alle raus. Mehr als eine am Tag gibt es nicht, damit es niemandem zu viel wird.'; end if;
  if p_test and not exists (select 1 from push_geraete where user_id = auth.uid()) then raise exception 'Auf deinem Handy sind noch keine Benachrichtigungen an. Schalte sie in der App unter „Mein Konto“ ein.'; end if;
  insert into push_nachrichten (art, titel, text, nur, wer) values ('hand', v_titel, v_text, case when p_test then auth.uid() end, auth.uid()) returning id into v_id;
  perform _push_ruf(jsonb_build_object('nachricht', v_id));
  return v_id;
end $$;
create or replace function public.admin_push_em(p_an boolean) returns void
language plpgsql security definer set search_path = public as $$ begin perform _admin_pflicht(); update push_einstellung set em_auto = coalesce(p_an, false); end $$;

revoke all on function public._push_ruf(jsonb), public._kauf_push(), public._push_em(), public._push_heute(), public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text),
  public.admin_push(), public.admin_push_senden(text, text, boolean), public.admin_push_em(boolean) from public, anon, authenticated;
grant execute on function public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text),
  public.admin_push(), public.admin_push_senden(text, text, boolean), public.admin_push_em(boolean) to authenticated;
notify pgrst, 'reload schema';
