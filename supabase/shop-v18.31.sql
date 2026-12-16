-- Fleu herut! v18.31 – neue Shop-Sachen, Rotation auf dem Server, Tagesrabatt und Knaller des Tages
-- Einmal im Supabase SQL Editor ausführen (darf mehrfach laufen). Braucht _me(), _book() und _today() aus setup.sql.
--   • 105 neue Sachen: 20 Kugeln, 20 Wurfspuren, 25 Jubel, 30 Titel, 10 Flaggen
--   • Vorgestellt: 2 legendäre + 1 epische Sache je Woche (Normalpreis)
--   • Knaller des Tages: 1 epische oder legendäre Sache, 40 % billiger
--   • Tagesangebote: 5 Sachen (gewöhnlich bis episch), 20 % billiger
--   Rabatte ändern: unten in _shop_rot() die Zahlen 0.6 und 0.8.

insert into shop_items (id, kind, rar, price, buyable) values
  ('beachball', 'skin', 'gew', 250, true),
  ('tennis', 'skin', 'gew', 250, true),
  ('fussball', 'skin', 'gew', 250, true),
  ('melone', 'skin', 'gew', 250, true),
  ('smiley', 'skin', 'gew', 250, true),
  ('billard', 'skin', 'gew', 250, true),
  ('erde', 'skin', 'sel', 600, true),
  ('donut', 'skin', 'sel', 600, true),
  ('zebra', 'skin', 'sel', 600, true),
  ('leopard', 'skin', 'sel', 600, true),
  ('tarn', 'skin', 'sel', 600, true),
  ('kuerbis', 'skin', 'sel', 600, true),
  ('disco', 'skin', 'epi', 1200, true),
  ('lava', 'skin', 'epi', 1200, true),
  ('galaxie', 'skin', 'epi', 1200, true),
  ('mond', 'skin', 'epi', 1200, true),
  ('auge', 'skin', 'epi', 1200, true),
  ('prisma', 'skin', 'leg', 2000, true),
  ('neon', 'skin', 'leg', 2000, true),
  ('krone', 'skin', 'leg', 2000, true),
  ('rauch', 'trail', 'gew', 250, true),
  ('sand', 'trail', 'gew', 250, true),
  ('laub', 'trail', 'gew', 250, true),
  ('tropfen', 'trail', 'gew', 250, true),
  ('kreide', 'trail', 'gew', 250, true),
  ('pixel', 'trail', 'gew', 250, true),
  ('herzspur', 'trail', 'sel', 600, true),
  ('noten', 'trail', 'sel', 600, true),
  ('zickblitz', 'trail', 'sel', 600, true),
  ('kruemel', 'trail', 'sel', 600, true),
  ('schnipsel', 'trail', 'sel', 600, true),
  ('federn', 'trail', 'sel', 600, true),
  ('komet', 'trail', 'epi', 1200, true),
  ('neonband', 'trail', 'epi', 1200, true),
  ('gischt', 'trail', 'epi', 1200, true),
  ('glut', 'trail', 'epi', 1200, true),
  ('eis', 'trail', 'epi', 1200, true),
  ('phoenix', 'trail', 'leg', 2000, true),
  ('galaxis', 'trail', 'leg', 2000, true),
  ('gewitter', 'trail', 'leg', 2000, true),
  ('j_ballons', 'jubel', 'gew', 250, true),
  ('j_blasen', 'jubel', 'gew', 250, true),
  ('j_sterne', 'jubel', 'gew', 250, true),
  ('j_klee', 'jubel', 'gew', 250, true),
  ('j_moewen', 'jubel', 'gew', 250, true),
  ('j_tee', 'jubel', 'gew', 250, true),
  ('j_flocken', 'jubel', 'gew', 250, true),
  ('j_blumen', 'jubel', 'gew', 250, true),
  ('j_herzen', 'jubel', 'sel', 600, true),
  ('j_muenzen', 'jubel', 'sel', 600, true),
  ('j_laola', 'jubel', 'sel', 600, true),
  ('j_raketen', 'jubel', 'sel', 600, true),
  ('j_pokal', 'jubel', 'sel', 600, true),
  ('j_fische', 'jubel', 'sel', 600, true),
  ('j_blitz', 'jubel', 'sel', 600, true),
  ('j_fontaene', 'jubel', 'sel', 600, true),
  ('j_feuerwerk', 'jubel', 'epi', 1200, true),
  ('j_nordlicht', 'jubel', 'epi', 1200, true),
  ('j_kutter', 'jubel', 'epi', 1200, true),
  ('j_wal', 'jubel', 'epi', 1200, true),
  ('j_kronen', 'jubel', 'epi', 1200, true),
  ('j_supernova', 'jubel', 'epi', 1200, true),
  ('j_goldrausch', 'jubel', 'leg', 2000, true),
  ('j_regenbogen', 'jubel', 'leg', 2000, true),
  ('j_leuchtfeuer', 'jubel', 'leg', 2000, true),
  ('t_klauer', 'titel', 'gew', 250, true),
  ('t_teebeutel', 'titel', 'gew', 250, true),
  ('t_nerz', 'titel', 'gew', 250, true),
  ('t_schiet', 'titel', 'gew', 250, true),
  ('t_stiefel', 'titel', 'gew', 250, true),
  ('t_matjes', 'titel', 'gew', 250, true),
  ('t_snacker', 'titel', 'gew', 250, true),
  ('t_kloen', 'titel', 'gew', 250, true),
  ('t_pott', 'titel', 'gew', 250, true),
  ('t_krabbe', 'titel', 'gew', 250, true),
  ('t_watt', 'titel', 'sel', 600, true),
  ('t_siel', 'titel', 'sel', 600, true),
  ('t_navi', 'titel', 'sel', 600, true),
  ('t_fluester', 'titel', 'sel', 600, true),
  ('t_kugel', 'titel', 'sel', 600, true),
  ('t_ebbe', 'titel', 'sel', 600, true),
  ('t_kloot', 'titel', 'sel', 600, true),
  ('t_strandkorb', 'titel', 'sel', 600, true),
  ('t_gruenkohl', 'titel', 'sel', 600, true),
  ('t_moor', 'titel', 'sel', 600, true),
  ('t_waerter', 'titel', 'epi', 1200, true),
  ('t_million', 'titel', 'epi', 1200, true),
  ('t_orkan', 'titel', 'epi', 1200, true),
  ('t_bezwinger', 'titel', 'epi', 1200, true),
  ('t_kampf', 'titel', 'epi', 1200, true),
  ('t_navigator', 'titel', 'epi', 1200, true),
  ('t_gross', 'titel', 'leg', 2000, true),
  ('t_stolz', 'titel', 'leg', 2000, true),
  ('t_unbez', 'titel', 'leg', 2000, true),
  ('t_herrscher', 'titel', 'leg', 2000, true),
  ('f_diagonal', 'flag', 'gew', 250, true),
  ('f_dreieck', 'flag', 'gew', 250, true),
  ('f_kreis', 'flag', 'gew', 250, true),
  ('f_trikolore', 'flag', 'gew', 250, true),
  ('f_schach', 'flag', 'sel', 600, true),
  ('f_anker', 'flag', 'sel', 600, true),
  ('f_moewe', 'flag', 'sel', 600, true),
  ('f_leuchtturm', 'flag', 'epi', 1200, true),
  ('f_krone', 'flag', 'epi', 1200, true),
  ('f_flammen', 'flag', 'leg', 2000, true)
on conflict (id) do update set kind = excluded.kind, rar = excluded.rar, price = excluded.price, buyable = excluded.buyable;

-- Auswahl für einen Tag (gleich für alle; Woche und Tag nach deutscher Zeit)
create or replace function public._shop_rot(d date default _today())
returns table(id text, slot text, preis int, basis int)
language sql stable security definer set search_path = public as $$
  with b as (select s.id, s.rar, s.price from shop_items s where s.buyable and s.rar <> 'pass' and s.price > 0),
  f as (
    (select b.id from b where b.rar = 'leg' order by md5(b.id || ':fl:' || to_char(d, 'IYYY-IW')) limit 2)
    union all
    (select b.id from b where b.rar = 'epi' order by md5(b.id || ':fe:' || to_char(d, 'IYYY-IW')) limit 1)
  ),
  k as (select b.id from b where b.rar in ('epi', 'leg') and b.id not in (select f.id from f) order by md5(b.id || ':k:' || d::text) limit 1),
  t as (select b.id from b where b.rar <> 'leg' and b.id not in (select f.id from f) and b.id not in (select k.id from k) order by md5(b.id || ':t:' || d::text) limit 5)
  select b.id, 'feat'::text, b.price, b.price from b where b.id in (select f.id from f)
  union all
  select b.id, 'deal'::text, (round(b.price * 0.6 / 10) * 10)::int, b.price from b where b.id in (select k.id from k)
  union all
  select b.id, 'daily'::text, (round(b.price * 0.8 / 10) * 10)::int, b.price from b where b.id in (select t.id from t);
$$;
revoke all on function public._shop_rot(date) from public, anon, authenticated;

-- Für das Spiel: die heutigen Angebote (auch ohne Anmeldung lesbar)
create or replace function public.shop_heute()
returns jsonb language sql stable security definer set search_path = public as $$
  with r as (select * from _shop_rot())
  select jsonb_build_object(
    'tag', _today(),
    'feat', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'preis', r.preis, 'basis', r.basis) order by r.basis desc, md5(r.id || to_char(_today(), 'IYYY-IW'))) from r where r.slot = 'feat'), '[]'::jsonb),
    'deal', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'preis', r.preis, 'basis', r.basis)) from r where r.slot = 'deal'), '[]'::jsonb),
    'daily', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'preis', r.preis, 'basis', r.basis) order by md5(r.id || _today()::text)) from r where r.slot = 'daily'), '[]'::jsonb));
$$;
revoke all on function public.shop_heute() from public;
grant execute on function public.shop_heute() to anon, authenticated;

-- Kaufen mit Preis-Prüfung: das Spiel schickt den Preis mit, den es anzeigt.
-- Hat sich das Angebot inzwischen geändert (z. B. um Mitternacht), wird nichts abgebucht.
create or replace function public.shop_kaufen(p_item text, p_preis int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); it shop_items; pr int; v int;
begin
  select * into it from shop_items where shop_items.id = p_item;
  if it.id is null or not it.buyable then raise exception 'nicht kaufbar'; end if;
  if p_item = any(p.inv) then return jsonb_build_object('kl', p.kl, 'inv', p.inv); end if;
  select r.preis into pr from _shop_rot() r where r.id = p_item;
  pr := least(coalesce(pr, it.price), it.price);
  if p_preis is distinct from pr then raise exception 'Preis geändert'; end if;
  v := _book(p.id, -pr, 'Shop: ' || p_item || case when pr < it.price then ' (Angebot)' else '' end);
  update profiles set inv = array_append(inv, p_item), eq = jsonb_set(eq, array[it.kind], to_jsonb(p_item)) where profiles.id = p.id returning inv into p.inv;
  return jsonb_build_object('kl', v, 'inv', p.inv, 'preis', pr);
end $$;
revoke all on function public.shop_kaufen(text, int) from public, anon;
grant execute on function public.shop_kaufen(text, int) to authenticated;

-- Alte App-Versionen kaufen weiter über shop_buy – sie bekommen den Angebotspreis automatisch.
create or replace function public.shop_buy(p_item text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p profiles := _me(); it shop_items; pr int; v int;
begin
  select * into it from shop_items where shop_items.id = p_item;
  if it.id is null or not it.buyable then raise exception 'nicht kaufbar'; end if;
  if p_item = any(p.inv) then return jsonb_build_object('kl', p.kl, 'inv', p.inv); end if;
  select r.preis into pr from _shop_rot() r where r.id = p_item;
  pr := least(coalesce(pr, it.price), it.price);
  v := _book(p.id, -pr, 'Shop: ' || p_item || case when pr < it.price then ' (Angebot)' else '' end);
  update profiles set inv = array_append(inv, p_item), eq = jsonb_set(eq, array[it.kind], to_jsonb(p_item)) where profiles.id = p.id returning inv into p.inv;
  return jsonb_build_object('kl', v, 'inv', p.inv);
end $$;
