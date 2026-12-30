-- Admin-Menü: eine Nachricht an alle Spieler auf einmal (30.12.2026)
-- Nach admin-nachrichten, admin-geraete und app-version. Kann beliebig oft laufen. Achtung: Wer admin-nachrichten.sql noch einmal
-- einspielt, muss dieses Skript danach auch wieder einspielen, weil es vier Funktionen von dort ersetzt.
-- Jeder angeschriebene Spieler bekommt eine eigene Zeile in nachrichten (rundruf = Kennung). So zeigen es alle Apps ab 18.42 ohne Update.
-- Eine Nachricht an alle läuft nach „bis“ ab und kommt dann bei niemandem mehr neu. Mit „unter“ geht sie nur an Konten, deren App
-- zuletzt eine ältere Version gemeldet hat, und verschwindet, sobald sie aktualisiert ist.
-- p_karte: Wer noch keine App ab 18.40 benutzt hat, kann Nachrichten nicht sehen. 18.37 und 18.38 zeigen aber Geschenke mit Grund
-- als Karte im Hauptmenü. Auf Wunsch bekommen diese Konten darum 1 Kluntje mit dem Hinweis als Grund.
-- In den Unterhaltungen im Admin-Menü taucht ein Spieler erst auf, wenn er antwortet.
-- Rückbau: delete from nachrichten where rundruf is not null; admin-nachrichten.sql einspielen; Funktionen admin_rundruf*, _rundruf_gilt,
--          _app_unter und _version_n löschen; alter table nachrichten drop column rundruf; drop table rundrufe.
begin;
drop function if exists public.admin_rundruf_senden(text, int, text);
create table if not exists public.rundrufe (
  id bigint generated always as identity primary key,
  text text not null check (char_length(text) between 1 and 500),
  wer uuid references auth.users(id) on delete set null,
  zeit timestamptz not null default now(),
  bis timestamptz not null,
  unter text not null default '',                                -- nur Apps unter dieser Version, leer = alle
  anzahl int not null default 0,
  karten int not null default 0,                                 -- so viele haben zusätzlich die Geschenk-Karte bekommen
  gestoppt timestamptz
);
alter table public.rundrufe enable row level security;
revoke all on public.rundrufe from public, anon, authenticated;
alter table public.nachrichten add column if not exists rundruf bigint references public.rundrufe(id) on delete cascade;
create index if not exists nachrichten_rundruf on public.nachrichten (rundruf) where rundruf is not null;

-- '18.42' oder 'v18.42' als Zahl zum Vergleichen, sonst null
create or replace function public._version_n(p text) returns int language sql immutable set search_path = public as $$
  select case when trim(p) ~ '^v?\d{1,3}\.\d{1,3}$' then split_part(ltrim(trim(p), 'v'), '.', 1)::int * 1000 + split_part(trim(p), '.', 2)::int end
$$;
-- Ist die zuletzt benutzte App des Kontos älter? Je Konto gibt es eine Zeile für Android und eine fürs iPhone, es zählt die neuere Meldung.
create or replace function public._app_unter(p_spieler uuid, p_unter int) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select _version_n(k.version) from konto_geraet k where k.user_id = p_spieler and k.art <> 'browser' order by k.zeit desc limit 1) < p_unter, false)
$$;
create or replace function public._rundruf_gilt(p_id bigint, p_spieler uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from rundrufe r where r.id = p_id and r.bis > now() and (r.unter = '' or _app_unter(p_spieler, _version_n(r.unter))))
$$;

-- ---------- Spiel: wie bisher, nur ohne abgelaufene Nachrichten an alle ----------
create or replace function public.post_neu() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'text', text, 'zeit', zeit) order by id), '[]')
    from nachrichten where spieler = auth.uid() and gelesen is null and vom_team
     and case when rundruf is null then true else _rundruf_gilt(rundruf, spieler) end
$$;
create or replace function public.post_verlauf() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'team', vom_team, 'text', text, 'zeit', zeit) order by id), '[]')
    from (select * from nachrichten where spieler = auth.uid() and case when rundruf is null or gelesen is not null then true else _rundruf_gilt(rundruf, spieler) end
           order by id desc limit 50) x
$$;
create or replace function public.post_gelesen(p_bis bigint) returns void
language sql security definer set search_path = public as $$
  update nachrichten set gelesen = now() where spieler = auth.uid() and vom_team and gelesen is null and id <= p_bis
     and case when rundruf is null then true else _rundruf_gilt(rundruf, spieler) end
$$;

-- ---------- Admin-Menü ----------
-- Unterhaltungen: ohne Spieler, die nur eine Nachricht an alle bekommen und nichts geantwortet haben
create or replace function public.admin_post() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.neu > 0 desc, x.id desc), '[]') from (
    select l.spieler, p.name, left(coalesce(p.club->>'n', ''), 40) as verein, p.banned, l.id, l.vom_team as team, l.text, l.zeit, l.gelesen,
           (select count(*) from nachrichten n where n.spieler = l.spieler and not n.vom_team and n.gelesen is null) as neu
      from (select distinct on (spieler) * from nachrichten where rundruf is null order by spieler, id desc) l join profiles p on p.id = l.spieler
     order by l.id desc limit 200) x);
end $$;

-- Wen erreicht eine Nachricht an alle? sofort: hat schon eine App oder den Browser ab 18.40 benutzt, sieht sie also beim nächsten Öffnen.
-- alt_aktiv: in den letzten sieben Tagen da gewesen, aber nur mit einer älteren App. ziel: so viele bekämen sie mit p_unter.
create or replace function public.admin_rundruf_zahl(p_unter text default '') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v int := _version_n(p_unter);
begin
  perform _admin_pflicht();
  return (with t as (select p.id, exists (select 1 from konto_geraet k where k.user_id = p.id) as neu,
                            _app_unter(p.id, v) as unter,
                            exists (select 1 from auth.sessions s where s.user_id = p.id and greatest(s.created_at, s.refreshed_at at time zone 'utc') > now() - interval '7 days') as da
                       from profiles p where not p.banned)
    select jsonb_build_object('alle', count(*), 'sofort', count(*) filter (where neu), 'alt', count(*) filter (where not neu), 'alt_aktiv', count(*) filter (where not neu and da),
                              'ziel', count(*) filter (where v is null or unter)) from t);
end $$;

create or replace function public.admin_rundruf_senden(p_text text, p_tage int default 7, p_unter text default '', p_karte text default '') returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := _post_text(p_text); u text := ltrim(trim(coalesce(p_unter, '')), 'v'); k text := regexp_replace(_post_text(p_karte), '\s+', ' ', 'g'); v_id bigint; n int; m int := 0; x record;
begin
  perform _admin_pflicht();
  if v = '' then raise exception 'Schreib erst eine Nachricht.'; end if;
  if char_length(v) > 500 then raise exception 'Bitte höchstens 500 Zeichen.'; end if;
  if p_tage is null or p_tage not between 1 and 30 then raise exception 'Bitte 1 bis 30 Tage.'; end if;
  if u <> '' and _version_n(u) is null then raise exception 'Schreib die Version so: 18.43'; end if;
  if char_length(k) > 80 then raise exception 'Der Hinweis auf der Geschenk-Karte darf höchstens 80 Zeichen haben.'; end if;
  perform pg_advisory_xact_lock(hashtext('rundruf'));             -- zwei Klicks oder zwei Admins zugleich
  if exists (select 1 from rundrufe r where r.text = v and r.unter = u and r.gestoppt is null and r.zeit > now() - interval '1 hour') then
    raise exception 'Genau diese Nachricht ging gerade schon raus.'; end if;
  delete from nachrichten where zeit < now() - interval '12 months';   -- so steht es in der Datenschutzerklärung
  delete from rundrufe where zeit < now() - interval '12 months';
  insert into rundrufe(text, wer, bis, unter) values (v, auth.uid(), now() + make_interval(days => p_tage), u) returning id into v_id;
  insert into nachrichten(spieler, vom_team, wer, text, rundruf)
    select p.id, true, auth.uid(), v, v_id from profiles p where not p.banned and (u = '' or _app_unter(p.id, _version_n(u)));
  get diagnostics n = row_count;
  if k <> '' then
    for x in select p.id from profiles p where not p.banned and not exists (select 1 from konto_geraet g where g.user_id = p.id) order by p.id loop
      perform _book(x.id, 1, 'Geschenk: ' || k);
      insert into admin_log(wer, ziel, was) values (auth.uid(), x.id, '+1 Kluntje · Hinweis an alle mit alter App');   -- gleicher Zeitpunkt: zählt nicht als „zuletzt aktiv“
      m := m + 1;
    end loop;
  end if;
  if n = 0 and m = 0 then raise exception 'Kein Spieler passt zu dieser Auswahl.'; end if;
  update rundrufe set anzahl = n, karten = m where id = v_id;
  return jsonb_build_object('id', v_id, 'n', n, 'karten', m);
end $$;

create or replace function public.admin_rundrufe() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]') from (
    select r.id, r.text, r.zeit, r.bis, r.unter, r.anzahl, r.karten, r.gestoppt, r.bis > now() as laeuft, w.name as von,
           (select count(*) from nachrichten n where n.rundruf = r.id and n.gelesen is not null) as gelesen
      from rundrufe r left join profiles w on w.id = r.wer order by r.id desc limit 20) x);
end $$;

-- Zurückholen: Wer sie noch nicht gelesen hat, bekommt sie nicht mehr
create or replace function public.admin_rundruf_stopp(p_id bigint) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform _admin_pflicht();
  update rundrufe set bis = least(bis, now()), gestoppt = now() where id = p_id and gestoppt is null;
  if not found then raise exception 'Diese Nachricht ist schon zurückgeholt.'; end if;
  delete from nachrichten where rundruf = p_id and gelesen is null; get diagnostics n = row_count;
  return n;
end $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure as f, p.proname as n from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('_version_n', '_app_unter', '_rundruf_gilt', 'post_neu', 'post_verlauf', 'post_gelesen', 'admin_post', 'admin_rundruf_zahl', 'admin_rundruf_senden', 'admin_rundrufe', 'admin_rundruf_stopp') loop
    execute format('revoke all on function %s from public, anon, authenticated', r.f);
    if left(r.n, 1) <> '_' then execute format('grant execute on function %s to authenticated', r.f); end if;
  end loop;
end $$;
commit;
notify pgrst, 'reload schema';
-- Kontrolle: 4 Funktionen, Tabelle für Spieler gesperrt
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'admin\_rundruf%') as funktionen,
       has_table_privilege('authenticated', 'public.rundrufe', 'select') as tabelle_offen;
