-- Neue Shop-Artikel für das Update nach 18.44: Kugeln, Wurfspuren, Schööt-Jubel und zwei neue Arten, Schööt-Musik (klang) und Namensschild (schild).
-- Einspielen erst, wenn das Update in beiden Stores ist, zusammen mit shop-sortiment.sql: Ältere Fassungen kennen die Artikel nicht und zeigen dann Lücken in den Angeboten.
-- Kann beliebig oft laufen. Ändert equip und die Ansichten lb_rk und lb_em nur an der einen Stelle und bricht ab, wenn die Stelle am Server anders aussieht.
-- Rückbau: update shop_items set buyable = false where id in (...). Gekauftes behält so jeder.
begin;
alter table public.shop_items drop constraint if exists shop_items_kind_check;
alter table public.shop_items add constraint shop_items_kind_check check (kind in ('skin', 'trail', 'jubel', 'titel', 'flag', 'klang', 'schild'));
insert into public.shop_items (id, kind, rar, price, buyable) values
  ('k_reifen', 'skin', 'sel', 600, true),
  ('k_tee', 'skin', 'epi', 1200, true),
  ('k_plasma', 'skin', 'leg', 2000, true),
  ('tr_wolle', 'trail', 'gew', 250, true),
  ('tr_trecker', 'trail', 'gew', 250, true),
  ('tr_ostfr', 'trail', 'epi', 1200, true),
  ('tr_bahn', 'trail', 'epi', 1200, true),
  ('j_regen', 'jubel', 'gew', 250, true),
  ('j_schafe', 'jubel', 'sel', 600, true),
  ('j_trecker', 'jubel', 'epi', 1200, true),
  ('j_licht', 'jubel', 'epi', 1200, true),
  ('j_flut', 'jubel', 'leg', 2000, true),
  ('j_drachenboot', 'jubel', 'leg', 2000, true),
  ('m_techno', 'klang', 'epi', 1200, true),
  ('m_hardstyle', 'klang', 'leg', 2000, true),
  ('m_shanty', 'klang', 'epi', 1200, true),
  ('m_shantystyle', 'klang', 'leg', 2000, true),
  ('m_handsup', 'klang', 'sel', 600, true),
  ('m_freude', 'klang', 'leg', 2000, true),
  ('m_bergkoenig', 'klang', 'leg', 2000, true),
  ('m_cancan', 'klang', 'epi', 1200, true),
  ('m_festzelt', 'klang', 'sel', 600, true),
  ('m_schunkel', 'klang', 'sel', 600, true),
  ('m_dnb', 'klang', 'epi', 1200, true),
  ('m_shantytechno', 'klang', 'epi', 1200, true),
  ('s_klinker', 'schild', 'gew', 250, true),
  ('s_fliesen', 'schild', 'sel', 600, true),
  ('s_watt', 'schild', 'epi', 1200, true),
  ('s_nordlicht', 'schild', 'epi', 1200, true),
  ('s_gold', 'schild', 'leg', 2000, true),
  ('s_leuchtfeuer', 'schild', 'epi', 1200, true),
  ('s_windpark', 'schild', 'sel', 600, true),
  ('s_gewitter', 'schild', 'leg', 2000, true),
  ('s_nordsee', 'schild', 'sel', 600, true),
  ('s_winter', 'schild', 'epi', 1200, true),
  ('s_sternschnuppe', 'schild', 'epi', 1200, true),
  ('s_osterfeuer', 'schild', 'leg', 2000, true),
  ('s_neon', 'schild', 'epi', 1200, true)
on conflict (id) do update set kind = excluded.kind, rar = excluded.rar, price = excluded.price, buyable = excluded.buyable;

do $$ declare f text; n text; s text; o text; begin
  -- Ausrüsten: die beiden neuen Arten erlauben
  select pg_get_functiondef('public.equip(text, text)'::regprocedure) into f;
  if f !~ '''schild''' then
    n := regexp_replace(f, '''titel''\s*,\s*''flag''\s*\)', '''titel'', ''flag'', ''klang'', ''schild'')');
    if n = f then raise exception 'Abgebrochen: equip sieht am Server anders aus'; end if;
    execute n;
  end if;
  -- Bestenlisten: Namensschild als neue Spalte sn am Ende
  foreach s in array array['lb_rk', 'lb_em'] loop
    if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = s and column_name = 'sn') then
      f := pg_get_viewdef(('public.' || s)::regclass);
      n := regexp_replace(f, 'AS gd\s+FROM', 'AS gd, (p.eq ->> ''schild''::text) AS sn FROM');
      if n = f then raise exception 'Abgebrochen: % sieht am Server anders aus', s; end if;
      select array_to_string(reloptions, ', ') into o from pg_class where oid = ('public.' || s)::regclass;
      execute format('create or replace view public.%I %s as %s', s, case when o is null then '' else 'with (' || o || ')' end, n);
    end if;
  end loop;
end $$;
commit;
notify pgrst, 'reload schema';
