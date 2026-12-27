-- Admin-Menü: Nachrichten an Spieler, Spieler können antworten (27.12.2026)
-- Eine neue Tabelle und neue Funktionen, ändert nichts Vorhandenes. Kann beliebig oft laufen, nach admin-menue.
-- Schreiben kann nur das Team zuerst. Ein Spieler kann antworten, solange es eine Nachricht vom Team an ihn gibt.
-- Spieler untereinander können sich hierüber nicht schreiben. Wird ein Konto gelöscht, gehen seine Nachrichten mit.
-- Rückbau: drop table public.nachrichten; dazu die Funktionen post_* und admin_post* löschen.
begin;
create table if not exists public.nachrichten (
  id bigint generated always as identity primary key,
  spieler uuid not null references public.profiles(id) on delete cascade,
  vom_team boolean not null,
  wer uuid references auth.users(id) on delete set null,        -- welches Admin-Konto geschrieben hat (sieht nur das Admin-Menü)
  text text not null check (char_length(text) between 1 and 500),
  zeit timestamptz not null default now(),
  gelesen timestamptz                                            -- von der Gegenseite gelesen
);
create index if not exists nachrichten_spieler on public.nachrichten (spieler, id);
create index if not exists nachrichten_offen on public.nachrichten (spieler) where gelesen is null;
alter table public.nachrichten enable row level security;
revoke all on public.nachrichten from public, anon, authenticated;

create or replace function public._post_text(p text) returns text language sql immutable set search_path = public as $$
  select trim(regexp_replace(regexp_replace(regexp_replace(coalesce(p, ''), E'\r', '', 'g'), E'[\\x01-\\x09\\x0b-\\x1f\\x7f]', ' ', 'g'), E'\n{3,}', E'\n\n', 'g'), E' \n')
$$;

-- ---------- Spiel ----------
-- Ungelesene Nachrichten vom Team (fragt die App alle 20 Sekunden, darum so klein wie möglich)
create or replace function public.post_neu() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'text', text, 'zeit', zeit) order by id), '[]')
    from nachrichten where spieler = auth.uid() and gelesen is null and vom_team
$$;
-- Die letzten 50 Nachrichten der eigenen Unterhaltung, älteste zuerst
create or replace function public.post_verlauf() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'team', vom_team, 'text', text, 'zeit', zeit) order by id), '[]')
    from (select * from nachrichten where spieler = auth.uid() order by id desc limit 50) x
$$;
create or replace function public.post_gelesen(p_bis bigint) returns void
language sql security definer set search_path = public as $$
  update nachrichten set gelesen = now() where spieler = auth.uid() and vom_team and gelesen is null and id <= p_bis
$$;
create or replace function public.post_antwort(p_text text) returns bigint
language plpgsql security definer set search_path = public as $$
declare v text := _post_text(p_text); v_id bigint;
begin
  if v = '' then raise exception 'Schreib erst etwas.'; end if;
  if char_length(v) > 500 then raise exception 'Bitte höchstens 500 Zeichen.'; end if;
  perform 1 from profiles where id = auth.uid() for no key update;   -- nacheinander, damit die Bremse auch bei schnellen Klicks zählt
  if not exists (select 1 from nachrichten where spieler = auth.uid() and vom_team) then raise exception 'Diese Unterhaltung ist beendet.'; end if;
  if (select count(*) from nachrichten where spieler = auth.uid() and not vom_team and zeit > now() - interval '1 hour') >= 20 then
    raise exception 'Das waren viele Nachrichten. Bitte schreib später weiter.'; end if;
  insert into nachrichten(spieler, vom_team, wer, text) values (auth.uid(), false, auth.uid(), v) returning id into v_id;
  return v_id;
end $$;

-- ---------- Admin-Menü ----------
create or replace function public.admin_post_offen() returns int
language plpgsql stable security definer set search_path = public as $$
begin perform _admin_pflicht(); return (select count(*) from nachrichten where not vom_team and gelesen is null); end $$;

create or replace function public.admin_post() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.neu > 0 desc, x.id desc), '[]') from (
    select l.spieler, p.name, left(coalesce(p.club->>'n', ''), 40) as verein, p.banned, l.id, l.vom_team as team, l.text, l.zeit, l.gelesen,
           (select count(*) from nachrichten n where n.spieler = l.spieler and not n.vom_team and n.gelesen is null) as neu
      from (select distinct on (spieler) * from nachrichten order by spieler, id desc) l join profiles p on p.id = l.spieler
     order by l.id desc limit 200) x);
end $$;

-- Unterhaltung mit einem Spieler. p_gelesen: Antworten gelten danach als gelesen.
create or replace function public.admin_post_verlauf(p_id uuid, p_gelesen boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_gelesen then update nachrichten set gelesen = now() where spieler = p_id and not vom_team and gelesen is null; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from (
    select n.id, n.vom_team as team, n.text, n.zeit, n.gelesen, case when n.vom_team then w.name end as von
      from nachrichten n left join profiles w on w.id = n.wer where n.spieler = p_id order by n.id desc limit 200) x);
end $$;

create or replace function public.admin_post_senden(p_id uuid, p_text text) returns bigint
language plpgsql security definer set search_path = public as $$
declare v text := _post_text(p_text); v_id bigint;
begin
  perform _admin_pflicht();
  if v = '' then raise exception 'Schreib erst eine Nachricht.'; end if;
  if char_length(v) > 500 then raise exception 'Bitte höchstens 500 Zeichen.'; end if;
  if not exists (select 1 from profiles where id = p_id) then raise exception 'Diesen Spieler gibt es nicht mehr.'; end if;
  delete from nachrichten where zeit < now() - interval '12 months';   -- so steht es in der Datenschutzerklärung
  insert into nachrichten(spieler, vom_team, wer, text) values (p_id, true, auth.uid(), v) returning id into v_id;
  return v_id;
end $$;

-- Unterhaltung löschen: Der Spieler sieht sie nicht mehr und kann auch nicht mehr antworten
create or replace function public.admin_post_weg(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin perform _admin_pflicht(); delete from nachrichten where spieler = p_id; end $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure as f, p.proname as n from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('_post_text', 'post_neu', 'post_verlauf', 'post_gelesen', 'post_antwort', 'admin_post_offen', 'admin_post', 'admin_post_verlauf', 'admin_post_senden', 'admin_post_weg') loop
    execute format('revoke all on function %s from public, anon, authenticated', r.f);
    if r.n <> '_post_text' then execute format('grant execute on function %s to authenticated', r.f); end if;
  end loop;
end $$;
commit;
notify pgrst, 'reload schema';
-- Kontrolle: 10 Funktionen, Tabelle für Spieler gesperrt
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'post\_%' or p.proname like 'admin\_post%' or p.proname = '_post_text')) as funktionen,
       has_table_privilege('authenticated', 'public.nachrichten', 'select') as tabelle_offen;
