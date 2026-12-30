-- Admin-Menü: Spielzeit der Spieler nach Bereich (30.12.2026)
-- Nur zwei neue Lese-Funktionen, keine Tabelle und keine vorhandene Funktion ändert sich. Kann beliebig oft laufen, nach spielzeit.sql und dem Admin-Menü.
-- admin_spielzeit(Konto): alle Zahlen eines Kontos über seine Geräte zusammen. admin_spielzeit() ohne Konto: alle Spieler zusammen und die 20 mit der meisten Zeit, ohne Admin-Konten.
-- Die Zahlen kommen vom Gerät. Damit ein einzelner Quatsch-Wert nicht alles verzerrt, zählt je Gerät höchstens die Zeit, die zwischen erster und letzter Meldung vergangen ist, plus ein Tag.
-- Rückbau: drop function if exists public.admin_spielzeit(uuid), public._admin_spielzeit_tab(uuid);
create or replace function public._admin_spielzeit_tab(p_id uuid)
returns table (konto uuid, k text, n numeric)
language sql stable security definer set search_path = public as $$
  select t.user_id, e.key, case when e.key like 'b%' then max(x.n) else sum(x.n) end
    from konto_spielzeit t cross join lateral jsonb_each(t.werte) e
    cross join lateral (select case when e.key = 's' or e.key like 't\_%' then least((e.value #>> '{}')::numeric, floor(extract(epoch from t.zeit - t.seit)) + 86400) else (e.value #>> '{}')::numeric end as n) x
   where p_id is null or t.user_id = p_id group by t.user_id, e.key
$$;

create or replace function public.admin_spielzeit(p_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_id is not null then
    return (select jsonb_build_object('seit', min(t.seit), 'zuletzt', max(t.zeit), 'werte', (select coalesce(jsonb_object_agg(w.k, w.n), '{}') from _admin_spielzeit_tab(p_id) w)) from konto_spielzeit t where t.user_id = p_id);
  end if;
  return (with w as materialized (select * from _admin_spielzeit_tab(null) x where (x.k = 's' or x.k like 't\_%' or x.k like 'g\_%') and not exists (select 1 from admin_konten a where a.user_id = x.konto)),
    -- Zeit im Spiel ist s, alles andere sind die Bereiche der Menüs
    je as (select w.konto, coalesce(sum(w.n) filter (where w.k = 's'), 0) as spiel, coalesce(sum(w.n) filter (where w.k in ('t_menu', 't_suche', 't_team', 't_shop', 't_rest')), 0) as menu from w group by w.konto)
    select jsonb_build_object('konten', (select count(*) from je where je.spiel + je.menu > 0),
      'werte', (select coalesce(jsonb_object_agg(y.k, y.n), '{}') from (select w.k, sum(w.n) as n from w group by w.k) y),
      'top', (select coalesce(jsonb_agg(to_jsonb(y)), '[]') from (select p.id, p.name, je.spiel, je.menu from je join profiles p on p.id = je.konto where je.spiel + je.menu > 0 order by je.spiel desc, je.menu desc, p.id limit 20) y)));
end $$;
revoke all on function public._admin_spielzeit_tab(uuid) from public, anon, authenticated;
revoke all on function public.admin_spielzeit(uuid) from public, anon;
grant execute on function public.admin_spielzeit(uuid) to authenticated;
notify pgrst, 'reload schema';
