-- Shop: festes Sortiment und Merkliste (für 18.44, erst einspielen, wenn 18.44 in beiden Stores ist)
-- ERST die Function „push“ neu einspielen: Die alte Fassung schickt die Shop-Meldung auch an Handys, auf denen nur Kauf-Meldungen eingeschaltet sind (Admins).
-- Voraussetzung: shop-v18.31.sql, admin-menue (admin_plan, _shop_rot_mit), push.sql. Kann beliebig oft laufen und bricht ab, wenn am Server ein anderer Stand liegt.
--
-- Regel:     Gewöhnliches ist immer zum normalen Preis zu haben. Seltenes, Episches und Legendäres nur, solange es dran ist (Diese Woche, Knaller, Nur heute).
-- Auswahl:   Tagesangebote sind vier seltene und ein epischer Artikel statt fünf bunt gemischter. Was im Admin-Menü eingestellt ist, geht weiter vor.
-- Merkliste: „Sag mir Bescheid“. Mittags um 12 Uhr deutscher Zeit eine Meldung je Spieler, wenn etwas Gemerktes neu dran ist, höchstens eine am Tag.
-- Einspielen erst, wenn das Update in beiden Stores ist: In älteren Fassungen gibt es keine Seite „Alle Artikel“, dort wären gewöhnliche Sachen sonst nirgends zu kaufen.
-- Rückbau:   _shop_rot_mit (admin-menue), shop_kaufen und shop_buy (shop-v18.31.sql) wieder einspielen und den Zeitplan push-shop abschalten. Die Merkliste kann liegen bleiben.
do $$ declare v text; begin
  select string_agg(x.f, ', ') into v from (values ('_shop_rot_mit', '73566f7965c17820e2e3e424219dae50', 'f1fc8d11cd591708e7a6d098272deda5'), ('shop_kaufen', '7e8815b59d0884d4a80a6d8e9134bd8a', 'd76855a5dd3c5a8f550e521d257a6d0e'), ('shop_buy', '53bc7e24111111ef5761ad21b267c729', '9d7bbed9ee124064645730bcb462b14c')) x(f, alt, neu)
    where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f and md5(regexp_replace(p.prosrc, '\s', '', 'g')) in (x.alt, x.neu));
  if v is not null then raise exception 'Abgebrochen, anderer Stand am Server: %', v; end if;
end $$;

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
    (select b.id from frei b where not exists (select 1 from wt) and b.rar = 'sel' and b.id not in (select f.id from f) and b.id not in (select k.id from k) order by md5(b.id || ':t:' || d::text) limit 4)
    union all
    (select b.id from frei b where not exists (select 1 from wt) and b.rar = 'epi' and b.id not in (select f.id from f) and b.id not in (select k.id from k) order by md5(b.id || ':t:' || d::text) limit 1)
  ),
  r as (select 1 - coalesce((c->>'rabatt_feat')::numeric, 0) / 100 as f, 1 - coalesce((c->>'rabatt_deal')::numeric, 40) / 100 as k, 1 - coalesce((c->>'rabatt_daily')::numeric, 20) / 100 as t)
  select b.id, 'feat'::text, (round(b.price * r.f / 10) * 10)::int, b.price from b, r where b.id in (select f.id from f)
  union all
  select b.id, 'deal'::text, (round(b.price * r.k / 10) * 10)::int, b.price from b, r where b.id in (select k.id from k)
  union all
  select b.id, 'daily'::text, (round(b.price * r.t / 10) * 10)::int, b.price from b, r where b.id in (select t.id from t);
$$;

create or replace function public.shop_kaufen(p_item text, p_preis int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); it shop_items; pr int; v int;
begin
  select * into it from shop_items where shop_items.id = p_item;
  if it.id is null or not it.buyable then raise exception 'nicht kaufbar'; end if;
  if p_item = any(p.inv) then return jsonb_build_object('kl', p.kl, 'inv', p.inv); end if;
  select r.preis into pr from _shop_rot() r where r.id = p_item;
  if pr is null and it.rar <> 'gew' then raise exception 'Gerade nicht im Angebot'; end if;   -- Gewöhnliches ist immer da, der Rest nur, wenn er dran ist
  pr := least(coalesce(pr, it.price), it.price);
  if p_preis is distinct from pr then raise exception 'Preis geändert'; end if;
  v := _book(p.id, -pr, 'Shop: ' || p_item || case when pr < it.price then ' (Angebot)' else '' end);
  update profiles set inv = array_append(inv, p_item), eq = jsonb_set(eq, array[it.kind], to_jsonb(p_item)) where profiles.id = p.id returning inv into p.inv;
  return jsonb_build_object('kl', v, 'inv', p.inv, 'preis', pr);
end $$;
-- shop_buy: Fassungen vor 18.31
create or replace function public.shop_buy(p_item text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); it shop_items; pr int; v int;
begin
  select * into it from shop_items where shop_items.id = p_item;
  if it.id is null or not it.buyable then raise exception 'nicht kaufbar'; end if;
  if p_item = any(p.inv) then return jsonb_build_object('kl', p.kl, 'inv', p.inv); end if;
  select r.preis into pr from _shop_rot() r where r.id = p_item;
  if pr is null and it.rar <> 'gew' then raise exception 'Gerade nicht im Angebot'; end if;   -- Gewöhnliches ist immer da, der Rest nur, wenn er dran ist
  pr := least(coalesce(pr, it.price), it.price);
  v := _book(p.id, -pr, 'Shop: ' || p_item || case when pr < it.price then ' (Angebot)' else '' end);
  update profiles set inv = array_append(inv, p_item), eq = jsonb_set(eq, array[it.kind], to_jsonb(p_item)) where profiles.id = p.id returning inv into p.inv;
  return jsonb_build_object('kl', v, 'inv', p.inv);
end $$;

-- ---------- Merkliste
create table if not exists public.shop_merk (
  user_id  uuid not null references auth.users(id) on delete cascade,
  item     text not null references public.shop_items(id) on delete cascade,
  zeit     timestamptz not null default now(),
  gemeldet date,                                  -- wann zuletzt Bescheid gesagt wurde
  primary key (user_id, item)
);
alter table public.shop_merk enable row level security;
revoke all on public.shop_merk from public, anon, authenticated;
create or replace function public.shop_gemerkt() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(m.item order by m.zeit), '{}') from shop_merk m join profiles p on p.id = m.user_id where m.user_id = auth.uid() and m.item <> all(p.inv)
$$;
create or replace function public.shop_merken(p_item text, p_an boolean) returns text[]
language plpgsql security definer set search_path = public as $$
declare p profiles := _me();
begin
  if not coalesce(p_an, false) then delete from shop_merk where user_id = p.id and item = p_item; return shop_gemerkt(); end if;
  if not exists (select 1 from shop_items s where s.id = p_item and s.buyable and s.rar in ('sel', 'epi', 'leg')) then raise exception 'nicht kaufbar'; end if;
  perform pg_advisory_xact_lock(hashtext('shop_merk' || p.id::text));
  if cardinality(shop_gemerkt()) >= 20 and not p_item = any(shop_gemerkt()) then raise exception 'Du kannst dir höchstens 20 Sachen merken.'; end if;
  insert into shop_merk (user_id, item) values (p.id, p_item) on conflict do nothing;
  return shop_gemerkt();
end $$;

-- ---------- Bescheid sagen
alter table public.push_nachrichten drop constraint if exists push_nachrichten_art_check;
alter table public.push_nachrichten add constraint push_nachrichten_art_check check (art in ('hand', 'em', 'zurueck', 'platz', 'verein', 'shop'));
-- pg_cron rechnet in UTC, darum zwei Läufe, von denen nur der passende etwas tut. Was die ganze Woche dran ist, wird nur einmal gemeldet.
create or replace function public._push_shop() returns void
language plpgsql security definer set search_path = public as $$
declare x record; v_id bigint; v_heute date := _today();
begin
  if extract(hour from now() at time zone 'Europe/Berlin') <> 12 then return; end if;
  for x in
    select m.user_id, array_agg(m.item) as items, count(*)::int as zahl
    from shop_merk m join _shop_rot() r on r.id = m.item join profiles p on p.id = m.user_id
    where not p.banned and m.item <> all(p.inv) and (m.gemeldet is null or m.gemeldet < date_trunc('week', v_heute)::date or (r.slot <> 'feat' and m.gemeldet < v_heute))
      and not exists (select 1 from shop_merk h where h.user_id = m.user_id and h.gemeldet = v_heute)
      and exists (select 1 from push_geraete g where g.user_id = m.user_id and g.news)
    group by m.user_id
  loop
    insert into push_nachrichten (art, titel, text, nur, faellig) values ('shop', '🛍️ Jetzt im Shop!',
      case when x.zahl = 1 then 'Etwas, das du dir gemerkt hast, ist gerade zu haben. Schau schnell rein!' else x.zahl || ' Sachen, die du dir gemerkt hast, sind gerade zu haben. Schau schnell rein!' end, x.user_id, now()) returning id into v_id;
    update shop_merk set gemeldet = v_heute where user_id = x.user_id and item = any(x.items);
    perform _push_ruf(jsonb_build_object('nachricht', v_id));
  end loop;
end $$;
select cron.schedule('push-shop', '0 10,11 * * *', 'select public._push_shop()');

revoke all on function public._shop_rot_mit(date, jsonb), public._push_shop(), public.shop_merken(text, boolean), public.shop_gemerkt(), public.shop_kaufen(text, int), public.shop_buy(text) from public, anon, authenticated;
grant execute on function public.shop_merken(text, boolean), public.shop_gemerkt(), public.shop_kaufen(text, int), public.shop_buy(text) to authenticated;
notify pgrst, 'reload schema';
