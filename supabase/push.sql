-- Push-Nachrichten (18.44, 29.12.2026): jeder Kauf mit Kassen-Sound an die Admin-Konten, Neuigkeiten an Spieler, die das eingeschaltet haben.
-- Voraussetzung: kaeufe-v18.29.sql (iap_kaeufe), kaeufe-v18.30.sql (pg_net, pg_cron), admin-menue (admin_konten, _admin, _admin_pflicht).
-- Danach die Edge Function „push“ einspielen („Verify JWT“ AUS). Ändert keine vorhandene Tabelle oder Funktion, kann beliebig oft laufen.
--
-- Kauf:       neue Zeile in iap_kaeufe → Auslöser ruft nach dem Buchen die Function mit der Kauf-Nummer. Ein Fehler hier darf nie einen Kauf aufhalten.
--             Testkäufe (Sandbox) melden sich nur, wenn ein Admin selbst gekauft hat.
-- Neuigkeit:  admin_push_senden (Admin-Menü) oder montags um 18 Uhr von selbst „Neue Woche, neue Strecke“ → Zeile in push_nachrichten → Function.
-- Erinnerung: Wer drei Tage nicht gespielt hat, bekommt um 18 Uhr ein „Vermisst du uns?“, höchstens einmal in sieben Tagen und nach vier ohne Rückkehr keine mehr.
-- Überholt:   Wer in der Einzelmeisterschaft unter den ersten fünf stand und überholt wurde, erfährt das zwischen 9 und 21 Uhr, höchstens einmal am Tag und zweimal in der Woche.
-- Verein:     Verliert ein Verein im Vereins-Gewinnspiel Platz 1, erfahren es alle, die für ihn gemeldet sind und Neuigkeiten eingeschaltet haben (_push_verein). Dienstag bis Sonntag
--             zwischen 9 und 21 Uhr, je Verein höchstens einmal am Tag und dreimal in der Woche. Braucht gewinnspiel-server.sql und ist nach dem Einspielen AUS (verein_auto).
--             ERST die Function „push“ neu einspielen, dann einschalten: Die alte Fassung kennt „verein“ nicht und würde die Nachricht an alle schicken.
-- Niemand soll zugespammt werden: an alle höchstens eine Nachricht am Tag und zwei in sieben Tagen (_push_voll), nie nachts. Erinnerungen nur, wenn in den letzten drei Tagen (heute mitgezählt) nichts an alle ging.
-- Vorher einspielen: spielzeit.sql (daher weiß der Server, wer zuletzt wann gespielt hat).
-- Die Function glaubt dem Aufruf nichts, sie liest alles selbst aus der Datenbank, und jede Meldung geht nur einmal raus.
-- Rückbau: select cron.unschedule('push-abends'), cron.unschedule('push-ueberholt'), cron.unschedule('push-verein'); drop trigger if exists kauf_push on public.iap_kaeufe; drop function if exists public._kauf_push(), public._push_ruf(jsonb), public._push_abend(), public._push_platz(), public._push_verein(),
--   public._push_tag(timestamptz), public._push_voll(date), public._push_abwesend(), public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text), public.admin_push(),
--   public.admin_push_senden(text, text, boolean, date), public.admin_push_weg(bigint), public.admin_push_auto(text, boolean);
--   drop table if exists public.push_verein_an, public.push_verein, public.push_geraete, public.push_gesendet, public.push_erinnerung, public.push_platz, public.push_nachrichten, public.push_einstellung;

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
  art      text not null check (art in ('hand', 'em', 'zurueck', 'platz', 'verein', 'shop')),
  titel    text not null check (char_length(titel) between 1 and 50),
  text     text not null check (char_length(text) between 1 and 160),
  nur      uuid references auth.users(id) on delete cascade,        -- nur an die Handys dieses Kontos: Test eines Admins oder „überholt“
  woche    text unique,                                             -- em: je Woche höchstens eine
  wer      uuid references auth.users(id) on delete set null,
  erstellt timestamptz not null default now(),
  faellig  timestamptz not null default now(),                      -- geplant für später: 18 Uhr am gewählten Tag
  begonnen timestamptz, fertig timestamptz,
  n int not null default 0, fehl int not null default 0, fehler text
);
-- Wer zuletzt wann erinnert wurde. zahl = Erinnerungen, seit er zuletzt gespielt hat
create table if not exists public.push_erinnerung (
  user_id   uuid primary key references auth.users(id) on delete cascade,
  zeit      timestamptz not null,
  zahl      int not null default 1,
  nachricht bigint references public.push_nachrichten(id) on delete set null
);
-- Zuletzt bekannter Platz in der Einzelmeisterschaft. zahl = Meldungen „überholt“ in dieser Woche, gesendet = die letzte
create table if not exists public.push_platz (
  user_id  uuid primary key references auth.users(id) on delete cascade,
  woche    text not null,
  platz    int not null,
  zahl     int not null default 0,
  gesendet timestamptz
);
alter table public.push_nachrichten drop constraint if exists push_nachrichten_art_check;
alter table public.push_nachrichten add constraint push_nachrichten_art_check check (art in ('hand', 'em', 'zurueck', 'platz', 'verein', 'shop'));
-- Gewinnspiel: War der Verein zuletzt Erster? zahl = Meldungen in dieser Woche, gesendet = die letzte
create table if not exists public.push_verein (
  month text not null, verein int not null, erster boolean not null, zahl int not null default 0, gesendet timestamptz, primary key (month, verein)
);
-- An wen eine Vereins-Nachricht geht (wird nach 30 Tagen gelöscht)
create table if not exists public.push_verein_an (
  nachricht bigint not null references public.push_nachrichten(id) on delete cascade, user_id uuid not null references auth.users(id) on delete cascade,
  zeit timestamptz not null default now(), primary key (nachricht, user_id)
);
create index if not exists push_verein_an_user on public.push_verein_an (user_id, zeit);
-- Eine Zeile. projekt, app, schluessel, sender: Kennungen der Android-App bei Firebase (google-services.json: project_id, mobilesdk_app_id, current_key,
-- project_number). ios erst auf true, wenn die Secrets APNS_KEY und APNS_KEY_ID da sind. Solange beides fehlt, sieht im Spiel niemand etwas davon.
create table if not exists public.push_einstellung (
  id boolean primary key default true check (id),
  projekt text, app text, schluessel text, sender text,
  ios boolean not null default false,
  em_auto boolean not null default true,
  zurueck_auto boolean not null default true,
  platz_auto boolean not null default true
);
alter table public.push_einstellung add column if not exists verein_auto boolean not null default false;
insert into public.push_einstellung (id) values (true) on conflict do nothing;
alter table public.push_geraete enable row level security;
alter table public.push_gesendet enable row level security;
alter table public.push_nachrichten enable row level security;
alter table public.push_erinnerung enable row level security;
alter table public.push_platz enable row level security;
alter table public.push_einstellung enable row level security;
alter table public.push_verein enable row level security;
alter table public.push_verein_an enable row level security;
revoke all on public.push_verein, public.push_verein_an, public.push_geraete, public.push_gesendet, public.push_erinnerung, public.push_platz, public.push_nachrichten, public.push_einstellung from public, anon, authenticated;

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

create or replace function public._push_tag(t timestamptz) returns date language sql stable as $$ select (t at time zone 'Europe/Berlin')::date $$;
-- Darf an diesem Tag noch etwas an alle raus? Höchstens eine am Tag und zwei in sieben Tagen, Geplantes und der Montags-Hinweis zählen mit.
-- Kam eine bei niemandem an oder ging gar nicht los, zählt sie nicht.
create or replace function public._push_voll(p_tag date) returns boolean
language sql stable security definer set search_path = public as $$
  with m as (select _push_tag(faellig) as tag from push_nachrichten where nur is null and art not in ('zurueck', 'verein')
    and not (fertig is not null and n = 0) and not (begonnen is null and faellig < now() - interval '1 hour'))
  select exists (select 1 from m where tag = p_tag)
      or exists (select 1 from generate_series(p_tag - 6, p_tag, interval '1 day') a where (select count(*) from m where tag between a::date and a::date + 6) >= 2);
$$;
-- Wer Neuigkeiten will und seit drei Tagen weder die App geöffnet (push_geraete.zeit) noch irgendwo gespielt hat (konto_spielzeit)
create or replace function public._push_abwesend() returns table (user_id uuid, zahl int)
language sql stable security definer set search_path = public as $$
  select x.user_id, case when e.zeit > x.zuletzt then e.zahl else 0 end
  from (select g.user_id, greatest(max(g.zeit), (select max(z.zeit) from konto_spielzeit z where z.user_id = g.user_id)) as zuletzt from push_geraete g group by g.user_id having bool_or(g.news)) x
  join profiles p on p.id = x.user_id and not p.banned
  left join push_erinnerung e on e.user_id = x.user_id
  where x.zuletzt < now() - interval '3 days'
    and not exists (select 1 from push_platz q where q.user_id = x.user_id and q.gesendet > now() - interval '3 days')
    and not exists (select 1 from push_verein_an q where q.user_id = x.user_id and q.zeit > now() - interval '3 days')
    and (e.user_id is null or (_push_tag(e.zeit) <= _push_tag(now()) - 7 and (e.zeit <= x.zuletzt or e.zahl < 4)));
$$;
-- Jeden Abend um 18 Uhr deutscher Zeit: erst Geplantes, montags sonst die Einzelmeisterschaft, danach die Erinnerungen.
-- pg_cron rechnet in UTC, darum zwei Läufe, von denen nur der passende etwas tut.
create or replace function public._push_abend() returns void
language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_heute date := _push_tag(now()); e push_einstellung; i int;
  v_titel text[] := array['👋 Vermisst du uns?', '💪 Hast du Bock zu gewinnen?', '🌾 Moin, lange nicht gesehen!', '🎯 Eine Runde geht immer'];
  v_text text[] := array['Deine Kugel setzt schon Staub an. Das erste Spiel am Tag bringt dir 20 Kluntje extra.', 'Dein erster Versuch in der Einzelmeisterschaft ist heute gratis. Zeig den anderen, wie weit du wirfst.',
    'Auf der Straße ist noch Platz für deinen besten Wurf. Komm auf eine Runde vorbei.', 'Such dir einen Gegner im Wettkampf oder wirf in Ruhe gegen den Computer. Fleu herut!'];
begin
  if extract(hour from now() at time zone 'Europe/Berlin') <> 18 then return; end if;
  perform pg_advisory_xact_lock(hashtext('admin_push_senden'));
  select * into e from push_einstellung;
  for v_id in select m.id from push_nachrichten m where m.begonnen is null and m.erstellt < m.faellig and _push_tag(m.faellig) = v_heute and m.faellig <= now() loop
    perform _push_ruf(jsonb_build_object('nachricht', v_id));
  end loop;
  if extract(isodow from v_heute) = 1 and e.em_auto and exists (select 1 from push_geraete where news) and not _push_voll(v_heute) then
    insert into push_nachrichten (art, titel, text, woche, faellig)
    values ('em', '🏁 Neue Woche, neue Strecke!', 'Die Einzelmeisterschaft geht wieder los. Dein erster Versuch am Tag ist gratis.', _week(), now())
    on conflict (woche) do nothing returning id into v_id;
    if v_id is not null then perform _push_ruf(jsonb_build_object('nachricht', v_id)); end if;
  end if;
  if not e.zurueck_auto or exists (select 1 from push_nachrichten where nur is null and art not in ('zurueck', 'verein') and _push_tag(faellig) between v_heute - 2 and v_heute)
    or exists (select 1 from push_nachrichten where art = 'zurueck' and _push_tag(faellig) = v_heute) then return; end if;
  create temp table _push_w on commit drop as select * from _push_abwesend();
  for i in 1..4 loop
    continue when not exists (select 1 from _push_w where zahl = i - 1);
    insert into push_nachrichten (art, titel, text, faellig) values ('zurueck', v_titel[i], v_text[i], now()) returning id into v_id;
    insert into push_erinnerung as r (user_id, zeit, zahl, nachricht) select user_id, now(), i, v_id from _push_w where zahl = i - 1
      on conflict (user_id) do update set zeit = excluded.zeit, zahl = excluded.zahl, nachricht = excluded.nachricht;
    perform _push_ruf(jsonb_build_object('nachricht', v_id));
  end loop;
  drop table _push_w;
end $$;
select cron.schedule('push-abends', '0 16,17 * * *', 'select public._push_abend()');

-- Alle 15 Minuten: Wer von Platz 1 bis 5 abgerutscht ist, erfährt es. Die Plätze sind dieselben wie in der Bestenliste im Spiel (lb_em).
-- Ging heute schon etwas an alle oder an diesen Spieler raus, bleibt der alte Platz gemerkt und die Meldung kommt am nächsten Tag, falls sie dann noch stimmt.
create or replace function public._push_platz() returns void
language plpgsql security definer set search_path = public as $$
declare w text := _week(); x record; v_id bigint; v_heute date := _push_tag(now()); v_alle boolean;
begin
  if extract(hour from now() at time zone 'Europe/Berlin') not between 9 and 20 or not (select platz_auto from push_einstellung) then return; end if;
  v_alle := exists (select 1 from push_nachrichten where nur is null and art not in ('zurueck', 'verein') and begonnen is not null and _push_tag(faellig) = v_heute);
  for x in
    with rang as (select l.id, rank() over (order by l.t, l.m desc, l.d)::int as platz from lb_em l where l.month = w)
    select r.id, r.platz, s.platz as alt, coalesce(s.zahl, 0) as zahl, s.gesendet
    from rang r left join push_platz s on s.user_id = r.id and s.woche = w
    where exists (select 1 from push_geraete g where g.user_id = r.id and g.news)
  loop
    if x.alt between 1 and 5 and x.platz > x.alt and x.zahl < 2 then
      continue when v_alle or _push_tag(x.gesendet) = v_heute or exists (select 1 from push_verein_an a where a.user_id = x.id and _push_tag(a.zeit) = v_heute);
      insert into push_nachrichten (art, titel, text, nur, faellig) values ('platz',
        case when x.alt = 1 then '🏆 Platz 1 ist weg!' else '🏆 Du wurdest überholt!' end,
        'Du bist jetzt auf Platz ' || x.platz || ' der Einzelmeisterschaft. Hol dir Platz ' || x.alt || ' zurück!', x.id, now()) returning id into v_id;
      perform _push_ruf(jsonb_build_object('nachricht', v_id));
      update push_platz set platz = x.platz, zahl = zahl + 1, gesendet = now() where user_id = x.id;
    elsif x.alt is distinct from x.platz then
      insert into push_platz as p (user_id, woche, platz) values (x.id, w, x.platz)
        on conflict (user_id) do update set platz = excluded.platz, zahl = case when p.woche = excluded.woche then p.zahl else 0 end, woche = excluded.woche;
    end if;
  end loop;
end $$;
select cron.schedule('push-ueberholt', '*/15 * * * *', 'select public._push_platz()');

-- Alle 15 Minuten: Hat ein Verein im Vereins-Gewinnspiel Platz 1 verloren? Der Montag wird nur gemerkt, da wechselt die Spitze mit jedem neuen Spieler.
-- Wer heute schon etwas bekommen hat, wird ausgelassen. Ging heute schon etwas an alle oder an den Verein, wartet die Meldung bis zum nächsten Tag, falls sie dann noch stimmt.
create or replace function public._push_verein() returns void
language plpgsql security definer set search_path = public as $$
declare w text := _week(); x record; v_id bigint; v_heute date := _push_tag(now()); v_alle boolean; v_montag boolean := extract(isodow from _push_tag(now())) = 1; v_neu text; v_text text; v_ende text;
begin
  delete from push_verein_an where zeit < now() - interval '30 days';   -- immer, auch wenn ausgeschaltet oder gerade kein Gewinnspiel läuft
  if extract(hour from now() at time zone 'Europe/Berlin') not between 9 and 20 or not (select verein_auto from push_einstellung)
    or not exists (select 1 from gw_aktionen where month = w and an) then return; end if;
  v_alle := exists (select 1 from push_nachrichten where nur is null and art not in ('zurueck', 'verein') and _push_tag(faellig) = v_heute and (begonnen is not null or faellig > now()));
  select v.ort || case when v.name <> '' then ' „' || v.name || '“' else '' end into v_neu from _gw_rang(w) r join gw_vereine v on v.id = r.verein where r.platz = 1 order by r.verein limit 1;
  for x in select r.verein, r.platz, coalesce(s.erster, false) as erster, coalesce(s.zahl, 0) as zahl, s.gesendet
    from _gw_rang(w) r left join push_verein s on s.month = w and s.verein = r.verein where r.platz = 1 or s.erster order by r.verein
  loop
    if x.platz = 1 then
      insert into push_verein (month, verein, erster) values (w, x.verein, true) on conflict (month, verein) do update set erster = true;
      continue;
    end if;
    if not v_montag and x.zahl < 3 then
      continue when v_alle or _push_tag(x.gesendet) = v_heute;
      v_ende := ' ist im Vereins-Gewinnspiel vorbeigezogen. Ihr seid jetzt auf Platz ' || x.platz || '. Holt euch Platz 1 zurück!';
      v_text := v_neu || v_ende;
      if char_length(v_text) > 160 then v_text := 'Ein anderer Verein' || v_ende; end if;
      insert into push_nachrichten (art, titel, text, faellig) values ('verein', '🏆 Euer Verein wurde überholt!', v_text, now()) returning id into v_id;
      insert into push_verein_an (nachricht, user_id, zeit)
        select v_id, n.user_id, now() from gw_teilnahme n join profiles p on p.id = n.user_id and not p.banned
        where n.month = w and n.verein = x.verein and (n.raus is null or exists (select 1 from gw_team t where t.user_id = n.user_id))
          and exists (select 1 from push_geraete g where g.user_id = n.user_id and g.news)
          and not exists (select 1 from push_platz q where q.user_id = n.user_id and _push_tag(q.gesendet) = v_heute)
          and not exists (select 1 from push_erinnerung e where e.user_id = n.user_id and _push_tag(e.zeit) = v_heute);
      if found then
        perform _push_ruf(jsonb_build_object('nachricht', v_id));
        update push_verein set zahl = zahl + 1, gesendet = now() where month = w and verein = x.verein;
      else delete from push_nachrichten where id = v_id; end if;
    end if;
    update push_verein set erster = false where month = w and verein = x.verein;
  end loop;
end $$;
select cron.schedule('push-verein', '10,25,40,55 * * * *', 'select public._push_verein()');

-- ---------- Admin-Menü
create or replace function public.admin_push() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'bereit', (select jsonb_build_object('android', app is not null, 'ios', ios) from push_einstellung), 'em_auto', (select em_auto from push_einstellung), 'zurueck_auto', (select zurueck_auto from push_einstellung), 'platz_auto', (select platz_auto from push_einstellung), 'verein_auto', (select verein_auto from push_einstellung),
    'verein', (select count(*) from push_nachrichten where art = 'verein' and faellig > now() - interval '7 days'),
    'ueberholt', (select count(*) from push_nachrichten where art = 'platz' and faellig > now() - interval '7 days'),
    'erinnert', (select count(*) from push_erinnerung where zeit > now() - interval '7 days'),
    'tage', (select jsonb_agg(jsonb_build_object('tag', t::date, 'frei', not _push_voll(t::date) and (t::date + time '18:00') at time zone 'Europe/Berlin' > now()) order by t) from generate_series(_push_tag(now()), _push_tag(now()) + 7, interval '1 day') t),
    'sofort', extract(hour from now() at time zone 'Europe/Berlin') between 9 and 18 and not _push_voll(_push_tag(now())),
    'spieler', (select count(distinct user_id) from push_geraete where news),
    'android', (select count(*) from push_geraete where news and art = 'android'), 'ios', (select count(*) from push_geraete where news and art = 'ios'),
    'meine', (select count(*) from push_geraete where user_id = auth.uid()),
    'liste', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select m.id, m.art, m.titel, m.text, m.nur is not null as test, m.faellig as zeit, m.begonnen is null and m.faellig > now() as geplant, m.begonnen is null and m.faellig < now() - interval '1 hour' as verpasst, m.fertig is not null as fertig, m.n, m.fehl, m.fehler, p.name as von
      from push_nachrichten m left join profiles p on p.id = m.wer where m.art in ('hand', 'em') order by m.id desc limit 30) x));
end $$;
-- p_tag: leer = sofort (nur zwischen 9 und 19 Uhr), sonst an diesem Tag um 18 Uhr. Ein Test geht immer sofort und nur an die eigenen Handys.
create or replace function public.admin_push_senden(p_titel text, p_text text, p_test boolean, p_tag date default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_titel text := trim(coalesce(p_titel, '')); v_text text := trim(coalesce(p_text, '')); v_id bigint; v_test boolean := coalesce(p_test, false); v_wann timestamptz := now();
begin
  perform _admin_pflicht();
  if v_titel = '' or v_text = '' then raise exception 'Überschrift und Text dürfen nicht leer sein.'; end if;
  if char_length(v_titel) > 50 or char_length(v_text) > 160 then raise exception 'Zu lang: höchstens 50 Zeichen für die Überschrift, 160 für den Text.'; end if;
  perform pg_advisory_xact_lock(hashtext('admin_push_senden'));
  if v_test then
    if not exists (select 1 from push_geraete where user_id = auth.uid()) then raise exception 'Auf deinem Handy sind noch keine Benachrichtigungen an. Schalte sie in der App unter „Mein Konto“ ein.'; end if;
  else
    if p_tag is not null then
      v_wann := (p_tag + time '18:00') at time zone 'Europe/Berlin';
      if v_wann <= now() or p_tag > _push_tag(now()) + 7 then raise exception 'Wähl einen Abend in den nächsten sieben Tagen.'; end if;
    elsif extract(hour from now() at time zone 'Europe/Berlin') not between 9 and 18 then raise exception 'Sofort geht nur zwischen 9 und 19 Uhr, damit nachts kein Handy klingelt. Nimm 18 Uhr am nächsten Tag.'; end if;
    if _push_voll(_push_tag(v_wann)) then raise exception 'An dem Tag geht nichts mehr: Alle bekommen höchstens eine Nachricht am Tag und zwei in sieben Tagen.'; end if;
  end if;
  insert into push_nachrichten (art, titel, text, nur, wer, faellig) values ('hand', v_titel, v_text, case when v_test then auth.uid() end, auth.uid(), v_wann) returning id into v_id;
  if v_wann <= now() then perform _push_ruf(jsonb_build_object('nachricht', v_id)); end if;
  return v_id;
end $$;
-- Geplante Nachricht zurücknehmen, solange sie nicht raus ist
create or replace function public.admin_push_weg(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  delete from push_nachrichten where id = p_id and begonnen is null and faellig > now();
  if not found then raise exception 'Die Nachricht ist schon raus.'; end if;
end $$;
create or replace function public.admin_push_auto(p_was text, p_an boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  update push_einstellung set em_auto = case when p_was = 'em' then coalesce(p_an, false) else em_auto end, zurueck_auto = case when p_was = 'zurueck' then coalesce(p_an, false) else zurueck_auto end, platz_auto = case when p_was = 'platz' then coalesce(p_an, false) else platz_auto end, verein_auto = case when p_was = 'verein' then coalesce(p_an, false) else verein_auto end where id;   -- „where“ muss sein: Supabase lehnt Änderungen ohne Bedingung über die Schnittstelle ab
end $$;

revoke all on function public._push_ruf(jsonb), public._kauf_push(), public._push_abend(), public._push_platz(), public._push_verein(), public._push_tag(timestamptz), public._push_voll(date), public._push_abwesend(), public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text),
  public.admin_push(), public.admin_push_senden(text, text, boolean, date), public.admin_push_weg(bigint), public.admin_push_auto(text, boolean) from public, anon, authenticated;
grant execute on function public.push_einrichtung(), public.push_anmelden(text, text, boolean, boolean, text), public.push_abmelden(text),
  public.admin_push(), public.admin_push_senden(text, text, boolean, date), public.admin_push_weg(bigint), public.admin_push_auto(text, boolean) to authenticated;
notify pgrst, 'reload schema';
