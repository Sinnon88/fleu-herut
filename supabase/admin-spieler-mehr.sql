-- Admin-Menü: mehr über einen Spieler (27.12.2026)
-- Nur Lese-Funktionen für Admin-Konten, keine Tabelle ändert sich. Kann beliebig oft laufen, nach admin-menue und admin-online.
-- 1. admin_spieler und admin_online: Der Vereinsname steht im Feld „n“ (nicht „name“), darum blieb die Spalte Verein bisher leer.
-- 2. admin_spieler_mehr: Verein, Werfer, Ausrüstung, gekaufte Sachen, Spiele und Ergebnisse eines Kontos.
-- 3. admin_logos: Vereinslogos für die Liste, das Menü holt jedes nur einmal.
-- Rückbau: admin_spieler und admin_online aus den alten Skripten neu anlegen, admin_spieler_mehr und admin_logos löschen.
create or replace function public.admin_spieler(p_suche text default '', p_seite int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_suche, '')));
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select p.id, p.name, left(coalesce(p.club->>'n', ''), 40) as verein, left(coalesce(p.werfer->>'name', ''), 40) as werfer, p.kl, p.banned, p.created_at as seit,
           greatest(p.updated_at, (select max(l.at) from kl_log l where l.user_id = p.id)) as zuletzt,
           (select f.stufe from fleu_pass f where f.user_id = p.id and f.bis > now()) as pass
      from profiles p
     where q = '' or position(q in lower(p.name)) > 0 or position(q in lower(coalesce(p.club->>'n', ''))) > 0 or p.id::text = q
        or p.id in (select u.id from auth.users u where lower(u.email) = q)
     order by 8 desc nulls last, p.id limit 50 offset greatest(coalesce(p_seite, 0), 0) * 50) x);
end $$;

create or replace function public.admin_online() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_ab timestamptz := now() - interval '15 minutes';
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'online', (select count(*) from presence where at > now() - interval '45 seconds'),
    'spieler', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      with a as (
        select l.user_id as id, l.at as t from kl_log l where l.at > v_ab
        union all select p.id, p.updated_at from profiles p where p.updated_at > v_ab
        union all select o.heim_konto, o.geaendert from online_spiele o where o.geaendert > v_ab and o.heim_konto is not null
        union all select o.gast_konto, o.geaendert from online_spiele o where o.geaendert > v_ab and o.gast_konto is not null
        union all select e.user_id, e.los from em_results e where e.los > v_ab),
      z as (select a.id, max(a.t) as t from a where not exists (select 1 from admin_log g where g.ziel = a.id and g.zeit = a.t) group by a.id)
      select p.id, p.name, left(coalesce(p.club->>'n', ''), 40) as verein, left(coalesce(p.werfer->>'name', ''), 40) as werfer, p.kl, p.banned, p.created_at as seit,
             z.t as zuletzt, floor(extract(epoch from now() - z.t) / 60)::int as minuten,
             (select f.stufe from fleu_pass f where f.user_id = p.id and f.bis > now()) as pass
        from z join profiles p on p.id = z.id order by z.t desc, p.id limit 200) x));
end $$;

create or replace function public.admin_spieler_mehr(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select jsonb_build_object(
    'verein', p.club, 'werfer', p.werfer, 'eq', p.eq, 'inv', to_jsonb(p.inv), 'ausgeblendet', p.lb_off,
    -- Spiele gegen den Computer und zu zweit kennt der Server nur, wenn es Kluntje dafür gab
    'spiele', (select jsonb_build_object('cpu', count(*) filter (where why ~ '^(Sieg|Spiel) gegen'), 'cpu_sieg', count(*) filter (where why ~ '^Sieg gegen'), 'zwei', count(*) filter (where why ~ '^Spiel zu zweit')) from kl_log where user_id = p.id),
    'online', (select jsonb_build_object('n', count(*), 'sieg', count(*) filter (where o.sieger = o.seite), 'nieder', count(*) filter (where o.sieger in ('heim', 'gast') and o.sieger <> o.seite), 'weit', max(o.weit)) from (
      select g.sieger, s.seite, (select max(case when jsonb_typeof(w->'m') = 'number' then (w->>'m')::numeric end) from jsonb_array_elements(case when jsonb_typeof(b.x->'liste') = 'array' then b.x->'liste' else '[]' end) w
                                  where w->>'t' = case s.seite when 'heim' then '0' else '1' end) as weit
        from online_spiele g cross join lateral (select case when g.heim_konto = p.id then 'heim' else 'gast' end as seite) s cross join lateral (select coalesce(g.bericht_heim, g.bericht_gast) as x) b
       where p.id in (g.heim_konto, g.gast_konto)) o),
    'partien', (select coalesce(jsonb_agg(to_jsonb(y)), '[]') from (
      select g.erstellt as zeit, g.modus, g.klasse, g.strecke, g.ergebnis, g.art, case when g.heim_konto = p.id then g.gast_name else g.heim_name end as gegner, case when g.heim_konto = p.id then g.gast_konto else g.heim_konto end as gegner_konto,
             case when g.sieger = 'keiner' then 'remis' when g.sieger in ('heim', 'gast') then case when g.sieger = case when g.heim_konto = p.id then 'heim' else 'gast' end then 'sieg' else 'nieder' end end as ausgang
        from online_spiele g where p.id in (g.heim_konto, g.gast_konto) order by g.erstellt desc limit 15) y),
    'em', (select coalesce(jsonb_agg(to_jsonb(y)), '[]') from (select month, tries, t, m, place, prize from em_results where user_id = p.id order by month desc limit 8) y))
  from profiles p where p.id = p_id);
end $$;

create or replace function public.admin_logos(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_object_agg(id, club - 'n'), '{}') from (select id, club from profiles where id = any(p_ids[1:250]) and jsonb_typeof(club) = 'object') x);
end $$;

revoke all on function public.admin_spieler_mehr(uuid), public.admin_logos(uuid[]) from public, anon;
grant execute on function public.admin_spieler_mehr(uuid), public.admin_logos(uuid[]) to authenticated;
notify pgrst, 'reload schema';
