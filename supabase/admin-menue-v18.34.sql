-- Fleu herut! · Admin-Menü, Server-Teil 1 (23.12.2026)
-- Komplett in den Supabase SQL Editor einfügen und einmal „Run“. Darf mehrfach laufen.
-- Läuft mit allen App-Versionen ab 18.26. Solange im Admin-Menü nichts geschaltet ist, bleibt im Spiel alles, wie es ist.
-- Wer Admin ist, steht bewusst nicht hier: siehe „Admin-Konto“ weiter unten.
--
-- So hängt es zusammen:
--   admin_konten      wer ins Admin-Menü darf (nur hier im SQL Editor änderbar)
--   admin_entwuerfe   vorbereitete Änderungen, noch ohne Wirkung
--   admin_plan        geschaltete Änderungen mit Beginn und Ende. Es gilt immer die zuletzt begonnene, die noch läuft.
--                     Endet sie oder wird sie zurückgenommen, gilt von selbst wieder die davor bzw. der Standard.
--                     stufe 'test' = nur für Admin-Konten, 'live' = für alle.
--   admin_log         was an Spieler-Konten gemacht wurde
begin;

-- Sicherung: Weicht eine Funktion vom bekannten Stand ab, bricht das Skript ab und ändert nichts.
do $$ declare v text; begin
  select string_agg(k.f, ', ') into v from (values
      ('claim_daily', 'a4665014450d448f3c9ef7ac6cf1ff1e', '8627cad3d29256055f599a77a637e295'),
      ('earn_game', 'f5ec0ba9c39fedfd2b5ad0e7d6b0cc78', 'ba66b7aa300843f28840481070c170a1'),
      ('_shop_rot', 'bc2bf9abad849fb53da28082546d25e5', '342dff3d48c65205d123b0a47604ad8c')
    ) k(f, alt, neu)
   where (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = k.f) <> 1
      or not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = k.f
                       and md5(regexp_replace(p.prosrc, '\s', '', 'g')) in (k.alt, k.neu));
  if v is not null then raise exception 'Nichts geändert. Diese Funktionen sehen auf dem Server anders aus als erwartet: %. Bitte diese Meldung an Claude schicken.', v; end if;
end $$;

-- ---------- Tabellen (für Spieler unsichtbar, nur über die Funktionen unten) ----------
create table if not exists public.admin_konten (user_id uuid primary key references auth.users(id) on delete cascade, seit timestamptz not null default now());
create table if not exists public.admin_entwuerfe (
  id bigint generated always as identity primary key,
  bereich text not null, titel text not null check (char_length(titel) between 1 and 80), text text not null default '' check (char_length(text) <= 600),
  inhalt jsonb not null, erstellt timestamptz not null default now(), geaendert timestamptz not null default now()
);
create table if not exists public.admin_plan (
  id bigint generated always as identity primary key,
  bereich text not null, stufe text not null check (stufe in ('live', 'test')), titel text not null, inhalt jsonb not null,
  von timestamptz not null default now(), bis timestamptz, aktiv boolean not null default true, beendet timestamptz,
  erstellt timestamptz not null default now(), wer uuid references auth.users(id) on delete set null,
  check (bis is null or bis > von)
);
create index if not exists admin_plan_gilt on public.admin_plan (bereich, stufe) where aktiv;
create table if not exists public.admin_log (
  id bigint generated always as identity primary key, zeit timestamptz not null default now(),
  wer uuid references auth.users(id) on delete set null, ziel uuid references auth.users(id) on delete cascade, was text not null
);
alter table public.admin_konten enable row level security;
alter table public.admin_entwuerfe enable row level security;
alter table public.admin_plan enable row level security;
alter table public.admin_log enable row level security;
revoke all on public.admin_konten, public.admin_entwuerfe, public.admin_plan, public.admin_log from public, anon, authenticated;

create or replace function public._admin() returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from admin_konten where user_id = auth.uid()) $$;
create or replace function public._admin_pflicht() returns void
language plpgsql stable security definer set search_path = public as $$ begin if not _admin() then raise exception 'kein Zugriff' using errcode = '42501'; end if; end $$;

create or replace function public.admin_ist() returns boolean
language sql stable security definer set search_path = public as $$ select _admin() $$;

-- Was gilt gerade in einem Bereich? (null = Standard)
create or replace function public._gilt(p_bereich text) returns jsonb
language sql stable security definer set search_path = public as $$
  select inhalt from admin_plan
   where aktiv and bereich = p_bereich and von <= now() and (bis is null or bis > now())
     and (stufe = 'live' or (stufe = 'test' and _admin()))
   order by (stufe = 'test') desc, von desc, id desc limit 1
$$;

-- ---------- Sponsoren: Zeilen mit Beginn und Ende ----------
-- Bestehende Zeilen gelten weiter. Gibt es zu einem Namen mehrere, sehen die Spieler nur die zuletzt begonnene.
alter table public.sponsors add column if not exists haupt jsonb;
alter table public.sponsors add column if not exists von timestamptz;
alter table public.sponsors add column if not exists bis timestamptz;
alter table public.sponsors add column if not exists weg boolean not null default false;   -- über das Admin-Menü ausgeschaltet (verdeckt auch ältere Zeilen)
alter table public.sponsors add column if not exists plan_id bigint unique references public.admin_plan(id) on delete cascade;
create or replace function public._sponsor_gilt(p_name text) returns bigint
language sql stable security definer set search_path = public as $$
  select id from sponsors
   where active and lower(trim(name)) = lower(trim(p_name)) and (von is null or von <= now()) and (bis is null or bis > now())
   order by von desc nulls last, id desc limit 1
$$;
drop policy if exists sp_read on public.sponsors;
create policy sp_read on public.sponsors for select using (active and not weg and id = _sponsor_gilt(name));

-- ---------- Shop: eigene Auswahl und Rabatte ----------
-- c = { feat: [ids], deal: id, daily: [ids], rabatt_feat, rabatt_deal, rabatt_daily (Prozent) }. Was fehlt, wählt der Server wie bisher.
create or replace function public._shop_rot_mit(d date, c jsonb)
returns table(id text, slot text, preis int, basis int)
language sql stable security definer set search_path = public as $$
  with b as (select s.id, s.rar, s.price from shop_items s where s.buyable and s.rar <> 'pass' and s.price > 0),
  wf as (select b.id from b where c->'feat' ? b.id),
  wk as (select b.id from b where b.id = c->>'deal' and b.id not in (select wf.id from wf)),
  wt as (select b.id from b where c->'daily' ? b.id and b.id not in (select wf.id from wf) and b.id not in (select wk.id from wk)),
  frei as (select * from b where b.id not in (select wf.id from wf) and b.id not in (select wk.id from wk) and b.id not in (select wt.id from wt)),
  f as (
    select wf.id from wf
    union all
    (select b.id from frei b where not exists (select 1 from wf) and b.rar = 'leg' order by md5(b.id || ':fl:' || to_char(d, 'IYYY-IW')) limit 2)
    union all
    (select b.id from frei b where not exists (select 1 from wf) and b.rar = 'epi' order by md5(b.id || ':fe:' || to_char(d, 'IYYY-IW')) limit 1)
  ),
  k as (
    select wk.id from wk
    union all
    (select b.id from frei b where not exists (select 1 from wk) and b.rar in ('epi', 'leg') and b.id not in (select f.id from f) order by md5(b.id || ':k:' || d::text) limit 1)
  ),
  t as (
    select wt.id from wt
    union all
    (select b.id from frei b where not exists (select 1 from wt) and b.rar <> 'leg' and b.id not in (select f.id from f) and b.id not in (select k.id from k) order by md5(b.id || ':t:' || d::text) limit 5)
  ),
  r as (select 1 - coalesce((c->>'rabatt_feat')::numeric, 0) / 100 as f, 1 - coalesce((c->>'rabatt_deal')::numeric, 40) / 100 as k, 1 - coalesce((c->>'rabatt_daily')::numeric, 20) / 100 as t)
  select b.id, 'feat'::text, (round(b.price * r.f / 10) * 10)::int, b.price from b, r where b.id in (select f.id from f)
  union all
  select b.id, 'deal'::text, (round(b.price * r.k / 10) * 10)::int, b.price from b, r where b.id in (select k.id from k)
  union all
  select b.id, 'daily'::text, (round(b.price * r.t / 10) * 10)::int, b.price from b, r where b.id in (select t.id from t);
$$;
create or replace function public._shop_rot(d date default _today())
returns table(id text, slot text, preis int, basis int)
language sql stable security definer set search_path = public as $$
  select x.id, x.slot, x.preis, x.basis from _shop_rot_mit(d, _gilt('shop')) x
$$;

-- ---------- Kluntje-Aktion: { faktor: 1 bis 3, tagesbonus: 10 bis 100 } ----------
create or replace function public.claim_daily() returns int
language plpgsql security definer set search_path = public as $$
declare p profiles := _me();
begin
  update profiles set bonus_day = _today() where id = p.id and bonus_day is distinct from _today();
  if not found then select kl into p.kl from profiles where id = p.id; return p.kl; end if;
  return _book(p.id, least(greatest(coalesce((_gilt('kluntje')->>'tagesbonus')::int, 10), 10), 100), 'Tagesbonus');
end $$;

create or replace function public.earn_game(p_mode text, p_won boolean, p_leg int, p_diff int default 0) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); n int := 0; f numeric; why text; v_earned int; v_fak numeric := least(greatest(coalesce((_gilt('kluntje')->>'faktor')::numeric, 1), 1), 3);
begin
  select * into p from profiles where id = p.id for update;   -- Konto kurz sperren: Aufrufe laufen nacheinander
  if p.last_earn is not null and clock_timestamp() - p.last_earn < interval '60 seconds' then return jsonb_build_object('n', 0, 'kl', p.kl); end if;
  f := case when p_leg <= 500 then 0.6 when p_leg >= 2800 then 1.5 else 1 end;
  if p_mode = 'cpu' then n := 5 + case when p_won then 5 + case when p_diff = 2 then 5 else 0 end else 0 end; why := case when p_won then 'Sieg gegen den Computer' else 'Spiel gegen den Computer' end;
  elsif p_mode = 'two' then n := 3; why := 'Spiel zu zweit';
  elsif p_mode = 'online' then n := 8 + case when p_won then 7 else 0 end; why := case when p_won then 'Online-Sieg' else 'Online-Spiel' end;
  else return jsonb_build_object('n', 0, 'kl', p.kl); end if;
  n := round(round(n * f) * v_fak);
  if v_fak > 1 then why := why || ' (Aktion ×' || replace(trim_scale(v_fak)::text, '.', ',') || ')'; end if;
  v_earned := case when p.earn_day = _today() then p.earned else 0 end;
  n := least(n, greatest((150 * v_fak)::int - v_earned, 0));
  update profiles set earn_day = _today(), earned = v_earned + n, last_earn = clock_timestamp() where id = p.id;
  if n <= 0 then return jsonb_build_object('n', 0, 'kl', p.kl); end if;
  return jsonb_build_object('n', n, 'kl', _book(p.id, n, why), 'why', why);
end $$;

-- ---------- Prüfen, was in einem Entwurf stehen darf ----------
create or replace function public._admin_pruefen(p_bereich text, p_inhalt jsonb) returns void
language plpgsql stable security definer set search_path = public as $$
declare v text; k text;
begin
  if jsonb_typeof(p_inhalt) is distinct from 'object' then raise exception 'Der Entwurf ist leer.'; end if;
  if octet_length(p_inhalt::text) > 900000 then raise exception 'Der Entwurf ist zu groß (höchstens 900 KB).'; end if;
  if p_bereich = 'shop' then
    foreach k in array array['feat', 'daily'] loop
      if p_inhalt ? k and jsonb_typeof(p_inhalt->k) <> 'array' then raise exception 'Shop: „%“ muss eine Liste sein.', k; end if;
    end loop;
    if jsonb_array_length(coalesce(p_inhalt->'feat', '[]')) > 6 then raise exception 'Shop: höchstens 6 vorgestellte Sachen.'; end if;
    if jsonb_array_length(coalesce(p_inhalt->'daily', '[]')) > 12 then raise exception 'Shop: höchstens 12 Tagesangebote.'; end if;
    select string_agg(x, ', ') into v from (select jsonb_array_elements_text(coalesce(p_inhalt->'feat', '[]') || coalesce(p_inhalt->'daily', '[]')) x union select p_inhalt->>'deal') q
     where x is not null and not exists (select 1 from shop_items s where s.id = q.x and s.buyable and s.rar <> 'pass' and s.price > 0);
    if v is not null then raise exception 'Shop: Diese Sachen gibt es nicht zu kaufen: %', v; end if;
    foreach k in array array['rabatt_feat', 'rabatt_deal', 'rabatt_daily'] loop
      if p_inhalt ? k and (coalesce(p_inhalt->>k, '') !~ '^\d{1,2}$' or (p_inhalt->>k)::int > 90) then raise exception 'Shop: Rabatte müssen zwischen 0 und 90 Prozent liegen.'; end if;
    end loop;
  elsif p_bereich = 'kluntje' then
    if p_inhalt ? 'faktor' and coalesce(p_inhalt->>'faktor', '') !~ '^(1|1\.5|2|2\.5|3)$' then raise exception 'Kluntje: Der Faktor muss zwischen 1 und 3 liegen.'; end if;
    if p_inhalt ? 'tagesbonus' and (coalesce(p_inhalt->>'tagesbonus', '') !~ '^\d{1,3}$' or (p_inhalt->>'tagesbonus')::int not between 10 and 100) then raise exception 'Kluntje: Der Tagesbonus muss zwischen 10 und 100 liegen.'; end if;
  elsif p_bereich ~ '^sponsor:.{1,40}$' then
    if char_length(coalesce(p_inhalt->>'line', '')) > 60 then raise exception 'Sponsor: Der Zusatztext darf höchstens 60 Zeichen haben.'; end if;
    foreach k in array array['c1', 'c2'] loop
      if coalesce(p_inhalt->>k, '#ffffff') !~ '^#[0-9a-fA-F]{6}$' then raise exception 'Sponsor: Farbe „%“ ist ungültig.', p_inhalt->>k; end if;
    end loop;
    if p_inhalt ? 'haupt' and jsonb_typeof(p_inhalt->'haupt') not in ('object', 'null') then raise exception 'Sponsor: „haupt“ ist ungültig.'; end if;
    if coalesce(p_inhalt->'haupt'->>'bis', '2026-01-01') !~ '^\d{4}-\d\d-\d\d$' then raise exception 'Sponsor: Das Laufzeit-Ende ist ungültig.'; end if;
  else raise exception 'Unbekannter Bereich: %', p_bereich; end if;
end $$;

-- ---------- Funktionen für die Admin-Seite ----------
create or replace function public.admin_start() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'jetzt', now(), 'ich', (select name from profiles where id = auth.uid()),
    'entwuerfe', (select coalesce(jsonb_agg(to_jsonb(e) order by e.id desc), '[]') from admin_entwuerfe e),
    'plan', (select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc), '[]') from (select id, bereich, stufe, titel, inhalt, von, bis, aktiv, beendet, erstellt from admin_plan
               where aktiv and (bis is null or bis > now()) or id > coalesce((select max(id) from admin_plan), 0) - 60) q),
    'sponsoren', (select coalesce(jsonb_agg(to_jsonb(s) - 'created_at' order by s.prio desc, s.id), '[]') from sponsors s where s.plan_id is null),
    'shop', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'rar', i.rar, 'price', i.price) order by i.kind, i.price, i.id), '[]') from shop_items i where i.buyable and i.rar <> 'pass' and i.price > 0),
    'offen', (select count(*) from feedback where not done) + (select count(*) from reports where not done),
    'online', (select count(*) from presence where at > now() - interval '45 seconds'));
end $$;

create or replace function public.admin_entwurf(p_id bigint, p_bereich text, p_titel text, p_text text, p_inhalt jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  perform _admin_pflicht(); perform _admin_pruefen(p_bereich, p_inhalt);
  if char_length(trim(coalesce(p_titel, ''))) = 0 then raise exception 'Der Entwurf braucht einen Namen.'; end if;
  if p_id is null then
    insert into admin_entwuerfe(bereich, titel, text, inhalt) values (p_bereich, left(trim(p_titel), 80), left(coalesce(p_text, ''), 600), p_inhalt) returning id into v;
  else
    update admin_entwuerfe set bereich = p_bereich, titel = left(trim(p_titel), 80), text = left(coalesce(p_text, ''), 600), inhalt = p_inhalt, geaendert = now() where id = p_id returning id into v;
    if v is null then raise exception 'Diesen Entwurf gibt es nicht mehr.'; end if;
  end if;
  return v;
end $$;

create or replace function public.admin_entwurf_weg(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$ begin perform _admin_pflicht(); delete from admin_entwuerfe where id = p_id; end $$;

-- Sponsoren-Zeile zu einem Plan-Eintrag schreiben (nur stufe 'live')
create or replace function public._admin_sponsor(p_plan bigint) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_plan; c jsonb; v_fl text[];
begin
  select * into a from admin_plan where id = p_plan;
  if a.bereich !~ '^sponsor:' or a.stufe <> 'live' then return; end if;
  if not a.aktiv then update sponsors set active = false where plan_id = a.id; return; end if;
  c := a.inhalt;
  select array_agg(x) into v_fl from jsonb_array_elements_text(case when jsonb_typeof(c->'flaechen') = 'array' then c->'flaechen' else '[]' end) x;
  -- Ausgeschalteter Hauptsponsor: Apps vor 18.32 kennen „aus“ nicht und würden die Zeile überall zeigen, deshalb nur die kleinste Fläche
  if c->'haupt'->>'aus' = 'true' then v_fl := array['ballen']; end if;
  insert into sponsors(name, line, c1, c2, logo, flaechen, haupt, prio, weg, von, bis, plan_id)
  values (substr(a.bereich, 9), nullif(c->>'line', ''), coalesce(c->>'c1', '#ffffff'), coalesce(c->>'c2', '#141414'), nullif(c->>'logo', ''), v_fl,
          case when jsonb_typeof(c->'haupt') = 'object' then c->'haupt' end, coalesce((c->>'prio')::int, 1), coalesce(c->>'weg', '') = 'true', a.von, a.bis, a.id)
  on conflict (plan_id) do update set active = true, von = excluded.von, bis = excluded.bis;
end $$;

-- Entwurf schalten: p_stufe 'live' (alle) oder 'test' (nur Admin-Konto); ohne p_von sofort, ohne p_bis unbefristet
create or replace function public.admin_schalten(p_entwurf bigint, p_stufe text, p_von timestamptz default null, p_bis timestamptz default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare e admin_entwuerfe; v bigint;
begin
  perform _admin_pflicht();
  select * into e from admin_entwuerfe where id = p_entwurf;
  if e.id is null then raise exception 'Diesen Entwurf gibt es nicht mehr.'; end if;
  perform _admin_pruefen(e.bereich, e.inhalt);
  if p_bis is not null and p_bis <= greatest(coalesce(p_von, now()), now()) then raise exception 'Das Ende muss nach dem Beginn und in der Zukunft liegen.'; end if;
  if p_stufe = 'test' then
    if e.bereich ~ '^sponsor:' then raise exception 'Sponsoren kannst du vorab nur in der Vorschau ansehen.'; end if;
    update admin_plan set aktiv = false, beendet = now() where bereich = e.bereich and stufe = 'test' and aktiv;
  end if;
  insert into admin_plan(bereich, stufe, titel, inhalt, von, bis, wer) values (e.bereich, p_stufe, e.titel, e.inhalt, coalesce(p_von, now()), p_bis, auth.uid()) returning id into v;
  perform _admin_sponsor(v);
  return v;
end $$;

-- Zurücknehmen (false) bzw. wieder einschalten (true)
create or replace function public.admin_plan_setzen(p_id bigint, p_aktiv boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_aktiv then
    -- wieder einschalten: gilt ab jetzt als die neueste Änderung
    update admin_plan set aktiv = true, beendet = null, von = greatest(von, now()) where id = p_id and (bis is null or bis > greatest(von, now()));
    if not found then raise exception 'Diese Änderung ist schon abgelaufen. Schalte den Entwurf neu.'; end if;
  else update admin_plan set aktiv = false, beendet = now() where id = p_id; end if;
  perform _admin_sponsor(p_id);
end $$;

create or replace function public.admin_shop_vorschau(p_inhalt jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht(); perform _admin_pruefen('shop', coalesce(p_inhalt, '{}'));
  return (with r as (select * from _shop_rot_mit(_today(), p_inhalt)),
    j as (select r.slot, jsonb_agg(jsonb_build_object('id', r.id, 'preis', r.preis, 'basis', r.basis) order by r.basis desc, r.id) a from r group by r.slot)
    select jsonb_build_object('tag', _today(), 'feat', '[]'::jsonb, 'deal', '[]'::jsonb, 'daily', '[]'::jsonb) || coalesce(jsonb_object_agg(j.slot, j.a), '{}') from j);
end $$;

-- ---------- Spieler ----------
create or replace function public.admin_spieler(p_suche text default '', p_seite int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_suche, '')));
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select p.id, p.name, left(coalesce(p.club->>'name', ''), 40) as verein, left(coalesce(p.werfer->>'name', ''), 40) as werfer, p.kl, p.banned, p.created_at as seit,
           greatest(p.updated_at, (select max(l.at) from kl_log l where l.user_id = p.id)) as zuletzt,
           (select f.stufe from fleu_pass f where f.user_id = p.id and f.bis > now()) as pass
      from profiles p
     where q = '' or position(q in lower(p.name)) > 0 or position(q in lower(coalesce(p.club->>'name', ''))) > 0 or p.id::text = q
        or p.id in (select u.id from auth.users u where lower(u.email) = q)
     order by 8 desc nulls last, p.id limit 50 offset greatest(coalesce(p_seite, 0), 0) * 50) x);
end $$;

create or replace function public.admin_spieler_info(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'buchungen', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select n, why, at from kl_log where user_id = p_id order by id desc limit 40) x),
    'wettkampf', (select rk from profiles where id = p_id),
    'em', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select month, tries, t, m, place from em_results where user_id = p_id order by month desc limit 6) x),
    'sachen', (select cardinality(inv) from profiles where id = p_id),
    'meldungen', (select count(*) from reports where target = p_id),
    'admin', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select zeit, was from admin_log where ziel = p_id order by id desc limit 20) x));
end $$;

create or replace function public.admin_schenken(p_id uuid, p_n int, p_grund text) returns int
language plpgsql security definer set search_path = public as $$
declare v int;
begin
  perform _admin_pflicht();
  if p_n is null or p_n = 0 or abs(p_n) > 10000 then raise exception 'Bitte eine Zahl zwischen 1 und 10.000 eingeben.'; end if;
  if not exists (select 1 from profiles where id = p_id) then raise exception 'Diesen Spieler gibt es nicht mehr.'; end if;
  if p_n < 0 and (select kl from profiles where id = p_id) + p_n < 0 then raise exception 'So viele Kluntje hat der Spieler nicht mehr.'; end if;
  v := _book(p_id, p_n, coalesce(nullif(trim(p_grund), ''), case when p_n > 0 then 'Geschenk von Bosselstuuv' else 'Korrektur von Bosselstuuv' end));
  insert into admin_log(wer, ziel, was) values (auth.uid(), p_id, case when p_n > 0 then '+' else '' end || p_n || ' Kluntje' || coalesce(' · ' || nullif(trim(p_grund), ''), ''));
  return v;
end $$;

create or replace function public.admin_umbenennen(p_id uuid, p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare v_alt text; v_neu text := trim(regexp_replace(coalesce(p_name, ''), '[<>[:cntrl:]]', '', 'g'));
begin
  perform _admin_pflicht();
  if char_length(v_neu) not between 1 and 20 then raise exception 'Der Name muss 1 bis 20 Zeichen haben.'; end if;
  select name into v_alt from profiles where id = p_id for update;
  if v_alt is null then raise exception 'Diesen Spieler gibt es nicht mehr.'; end if;
  update profiles set name = v_neu where id = p_id;
  insert into admin_log(wer, ziel, was) values (auth.uid(), p_id, 'Umbenannt: ' || v_alt || ' → ' || v_neu);
end $$;

create or replace function public.admin_sperren(p_id uuid, p_an boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if exists (select 1 from admin_konten where user_id = p_id) and p_an then raise exception 'Ein Admin-Konto lässt sich nicht sperren.'; end if;
  update profiles set banned = p_an where id = p_id;
  if not found then raise exception 'Diesen Spieler gibt es nicht mehr.'; end if;
  insert into admin_log(wer, ziel, was) values (auth.uid(), p_id, case when p_an then 'Gesperrt' else 'Entsperrt' end);
end $$;

-- ---------- Meldungen ----------
create or replace function public.admin_meldungen(p_alle boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'feedback', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select f.id, f.created_at as zeit, f.kind, f.text, f.email, f.app, f.device, f.mode, f.done, f.note, f.user_id, p.name from feedback f left join profiles p on p.id = f.user_id
                    where p_alle or not f.done order by f.created_at desc limit 200) x),
    'spieler', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select r.id, r.created_at as zeit, r.reason, r.note, r.place, r.done, r.target, coalesce(t.name, r.target_name) as name, t.banned, u.name as von
                    from reports r left join profiles t on t.id = r.target left join profiles u on u.id = r.reporter where p_alle or not r.done order by r.created_at desc limit 200) x),
    'verdacht', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select wo, spieler, hinweis, gesperrt, konto from schummel_verdacht limit 100) x));
end $$;

create or replace function public.admin_erledigt(p_art text, p_id bigint, p_done boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_art = 'feedback' then update feedback set done = p_done, note = coalesce(p_note, note) where id = p_id;
  elsif p_art = 'spieler' then update reports set done = p_done where id = p_id;
  else raise exception 'Unbekannte Art'; end if;
end $$;

-- ---------- Zahlen ----------
create or replace function public.admin_zahlen(p_tage int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tage int := least(greatest(coalesce(p_tage, 30), 7), 90); v_ab date := _today() - (v_tage - 1); z text := 'Europe/Berlin';
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'online', (select jsonb_build_object('n', count(*), 'spiel', count(*) filter (where wo = 'spiel'), 'app', count(*) filter (where app)) from presence where at > now() - interval '45 seconds'),
    'konten', (select count(*) from profiles), 'gesperrt', (select count(*) from profiles where banned),
    'pass', (select jsonb_build_object('pass', count(*) filter (where stufe = 1), 'plus', count(*) filter (where stufe = 2)) from fleu_pass where bis > now() and umgebung is distinct from 'Sandbox'),
    'kaeufe', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select produkt, store, count(*) as n, count(*) filter (where widerrufen is not null) as erstattet from iap_kaeufe
                 where umgebung is distinct from 'Sandbox' and coalesce(gekauft, erstellt) >= v_ab::timestamp at time zone z group by produkt, store order by produkt, store) x),
    'kluntje', (select jsonb_build_object('verdient', coalesce(sum(n) filter (where n > 0), 0), 'ausgegeben', coalesce(-sum(n) filter (where n < 0), 0)) from kl_log where at >= v_ab::timestamp at time zone z),
    'beliebt', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select split_part(substr(why, 7), ' (', 1) as id, count(*) as n from kl_log where why like 'Shop: %' and at >= v_ab::timestamp at time zone z group by 1 order by 2 desc, 1 limit 8) x),
    'tage', (select jsonb_agg(jsonb_build_object('tag', t.d,
        'besuche', coalesce(b.n, 0), 'app', coalesce(b.a, 0), 'neu', coalesce(k.n, 0), 'online', coalesce(o.n, 0), 'spiele', coalesce(s.n, 0), 'spieler', coalesce(s.w, 0)) order by t.d)
      from (select v_ab + i as d from generate_series(0, v_tage - 1) i) t
      left join (select day d, count(*) n, count(*) filter (where app) a from presence_day where day >= v_ab group by 1) b on b.d = t.d
      left join (select (created_at at time zone z)::date d, count(*) n from profiles where created_at >= v_ab::timestamp at time zone z group by 1) k on k.d = t.d
      left join (select (erstellt at time zone z)::date d, count(*) n from online_spiele where erstellt >= v_ab::timestamp at time zone z group by 1) o on o.d = t.d
      left join (select (at at time zone z)::date d, count(*) n, count(distinct user_id) w from kl_log
                  where at >= v_ab::timestamp at time zone z and why ~ '^(Sieg gegen|Spiel gegen|Spiel zu zweit|Online-)' group by 1) s on s.d = t.d));
end $$;

-- ---------- Rechte: Hilfsfunktionen für niemanden, Admin-Funktionen nur angemeldet (und innen geprüft) ----------
do $$ declare r record; begin
  for r in select p.oid::regprocedure as f, p.proname as n from pg_proc p where p.pronamespace = 'public'::regnamespace
             and (p.proname like 'admin\_%' or p.proname in ('_admin', '_admin_pflicht', '_admin_pruefen', '_admin_sponsor', '_gilt', '_sponsor_gilt', '_shop_rot', '_shop_rot_mit', 'claim_daily', 'earn_game')) loop
    execute format('revoke all on function %s from public, anon, authenticated', r.f);
    if r.n like 'admin\_%' or r.n in ('claim_daily', 'earn_game') then execute format('grant execute on function %s to authenticated', r.f); end if;
    if r.n = '_sponsor_gilt' then execute format('grant execute on function %s to anon, authenticated', r.f); end if;   -- braucht die Leseregel der Sponsoren
  end loop;
end $$;

-- ---------- Admin-Konto ----------
-- Einmal von Hand im SQL Editor (nur ein bestätigtes Konto, das ein Spieler-Profil hat):
--   insert into public.admin_konten(user_id) select id from auth.users where lower(email) = '…' and email_confirmed_at is not null;

-- ---------- Erste Entwürfe (nur, solange noch keine da sind) ----------
insert into public.admin_entwuerfe(bereich, titel, text, inhalt)
select * from (values
  ('shop', 'Nordsee-Shop', 'Möwen, Kutter und Leuchtturm. Passt immer.', '{"feat":["j_leuchtfeuer","leuchtturm","j_kutter"],"deal":"j_wal","daily":["welle","anker","gischt","t_kutter","f_moewe"],"rabatt_feat":0,"rabatt_deal":40,"rabatt_daily":20}'::jsonb),
  ('shop', 'Winter-Shop', 'Schnee, Eis und Nordlicht für Weihnachten und Januar.', '{"feat":["nordlicht","j_nordlicht","eis"],"deal":"kluntje","daily":["schnee","j_flocken","j_tee","t_gruenkohl","t_teetied"],"rabatt_feat":0,"rabatt_deal":40,"rabatt_daily":20}'),
  ('shop', 'Silvester-Shop', 'Feuerwerk, Raketen und Gold. Am besten vom 30.12. bis 1.1. einplanen.', '{"feat":["j_goldrausch","neon","j_supernova"],"deal":"feuerwerk","daily":["j_raketen","j_fontaene","funken","disco","konfetti"],"rabatt_feat":0,"rabatt_deal":50,"rabatt_daily":25}'),
  ('shop', 'Alles zum halben Preis', 'Der Server wählt wie immer selbst aus, aber Knaller und Tagesangebote kosten nur die Hälfte.', '{"rabatt_deal":50,"rabatt_daily":50}'),
  ('kluntje', 'Doppelte Kluntje', 'Doppelte Kluntje fürs Spielen. Gut für ein Wochenende.', '{"faktor":2,"tagesbonus":10}'),
  ('kluntje', 'Neujahrsgeschenk', 'Der Tagesbonus ist einmal 50 statt 10. Für einen Tag einplanen.', '{"faktor":1,"tagesbonus":50}')
) v(b, t, x, i) where not exists (select 1 from public.admin_entwuerfe) and not exists (select 1 from public.admin_plan);

commit;

-- ---------- Bilder für Sponsoren hochladen: nur Admin-Konten, nur der Ordner „sponsoren“ ----------
do $$ begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    execute 'drop policy if exists admin_sponsoren_neu on storage.objects';
    execute 'create policy admin_sponsoren_neu on storage.objects for insert to authenticated with check (bucket_id = ''sponsoren'' and (select public.admin_ist()))';
  end if;
exception when insufficient_privilege then raise notice 'Bilder-Regel bitte unter Storage → Policies anlegen';
end $$;

-- ---------- Kontrolle: Funktionen 3 von 3 ----------
select (select count(*) from public.admin_konten) as admin_konten,
       (select string_agg(p.name, ', ') from public.admin_konten a join public.profiles p on p.id = a.user_id) as wer,
       (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and md5(regexp_replace(p.prosrc, '\s', '', 'g')) in ('8627cad3d29256055f599a77a637e295', 'ba66b7aa300843f28840481070c170a1', '342dff3d48c65205d123b0a47604ad8c')) || ' von 3' as funktionen,
       to_regclass('storage.objects') is not null and exists (select 1 from pg_policies where policyname = 'admin_sponsoren_neu') as bilder_regel;
