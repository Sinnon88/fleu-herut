-- Admin-Menü: Partien mit allen Würfen ansehen (30.12.2026)
-- Nur drei Lese-Funktionen für Admin-Konten, keine Tabelle ändert sich. Kann beliebig oft laufen, nach admin-menue, dem Vereins-Gewinnspiel und konto-sachen.
-- Rückbau: drop function if exists public.admin_partien(text, text, int), public.admin_partie(text, text), public.admin_werfer_vergleich(int, text[]);
begin;
-- p_art: wettkampf | freunde | em (normale Einzelmeisterschaft, bestes Ergebnis je Spieler und Woche) | gw (Versuche für das Vereins-Gewinnspiel). p_suche: Teil eines Spielernamens. 30 je Seite, neueste zuerst.
create or replace function public.admin_partien(p_art text, p_suche text default '', p_seite int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_suche, ''))); v_ab int := greatest(coalesce(p_seite, 0), 0) * 30;
begin
  perform _admin_pflicht();
  if p_art = 'em' then
    return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select e.user_id::text || '|' || e.month as id, e.d as tag, e.month as woche, p.name as heim, e.user_id as heim_konto, e.t as heim_wuerfe, e.m as meter, e.sek as dauer, e.used as versuche
        from em_results e join profiles p on p.id = e.user_id
       where e.t is not null and not exists (select 1 from gw_aktionen a where a.month = e.month and a.an) and (q = '' or position(q in lower(p.name)) > 0)
       order by e.d desc nulls last, e.month desc, e.t, e.m desc, e.user_id limit 30 offset v_ab) x);
  end if;
  if p_art = 'gw' then
    return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select v.user_id::text || '|' || v.month || '|' || extract(epoch from v.los)::text as id, v.los as zeit, v.month as woche, p.name as heim, v.user_id as heim_konto, v.t as heim_wuerfe, v.m as meter, v.sek as dauer
        from gw_versuche v join profiles p on p.id = v.user_id
       where v.t is not null and (q = '' or position(q in lower(p.name)) > 0)
       order by v.los desc, v.user_id limit 30 offset v_ab) x);
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select o.spiel_id as id, o.erstellt as zeit, o.heim_name as heim, o.gast_name as gast, o.heim_konto, o.gast_konto, o.heim_wuerfe, o.gast_wuerfe, o.sieger, o.ergebnis, o.art, o.strecke, o.dauer_s as dauer
      from online_spiele o
     where o.modus = p_art and (q = '' or position(q in lower(coalesce(o.heim_name, ''))) > 0 or position(q in lower(coalesce(o.gast_name, ''))) > 0)
     order by o.erstellt desc, o.spiel_id limit 30 offset v_ab) x);
end $$;

-- Eine Partie mit ihrer Wurfliste. Haben beide Geräte berichtet, gilt die längere Liste.
-- eigene: selbst gebaute Werfer mit den Werten von heute. kader und bw (wer hat auf den Bahnweiser gehört) schicken erst neuere Apps, jedes Gerät nur für die eigene Seite.
create or replace function public.admin_partie(p_art text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_art = 'em' then   -- Wurfliste erst ab Version 18.44, und nur wenn sie zum besten Ergebnis gehört
    return (select jsonb_build_object('strecke', e.month, 'wuerfe', case when jsonb_typeof(e.wuerfe->'l') = 'array' and jsonb_array_length(e.wuerfe->'l') = e.t and abs(e.m - (e.wuerfe->>'m')::numeric) < 0.06 then e.wuerfe end) from em_results e where e.user_id::text = split_part(p_id, '|', 1) and e.month = split_part(p_id, '|', 2));
  end if;
  if p_art = 'gw' then
    return (select jsonb_build_object('strecke', coalesce(a.strecke, v.month), 'wuerfe', v.wuerfe)
      from gw_versuche v join gw_aktionen a on a.month = v.month
     where v.user_id::text = split_part(p_id, '|', 1) and v.month = split_part(p_id, '|', 2) and extract(epoch from v.los)::text = split_part(p_id, '|', 3));
  end if;
  return (select jsonb_build_object('wetter', o.wetter, 'wind', o.wind, 'klasse', o.klasse, 'liste',
      case when coalesce(jsonb_array_length(h.l), 0) >= coalesce(jsonb_array_length(g.l), 0) then h.l else g.l end,
      'kader', case when o.bericht_heim ? 'kader' or o.bericht_gast ? 'kader' then jsonb_build_array(coalesce(o.bericht_heim->'kader'->0, o.bericht_gast->'kader'->0), coalesce(o.bericht_gast->'kader'->1, o.bericht_heim->'kader'->1)) end,
      'bw', (select jsonb_object_agg(e->>'n', left(e->>'bw', 10)) from (
          select e from jsonb_array_elements(coalesce(h.l, '[]')) e where e->>'t' = '0' union all select e from jsonb_array_elements(coalesce(g.l, '[]')) e where e->>'t' = '1') y where e->>'n' is not null and coalesce(e->>'bw', '') <> ''),
      'eigene', (select coalesce(jsonb_agg(jsonb_build_object('seite', k.seite, 'name', x.w->>'name', 'st', x.w->'st', 'look', x.w->'look', 'photo', x.w->>'photo')), '[]')
          from (values (0, o.heim_konto), (1, o.gast_konto)) k(seite, konto)
          cross join lateral (select p.werfer as w from profiles p where p.id = k.konto union all select s.d from konto_sachen s where s.user_id = k.konto and s.art = 'w' and s.d is not null) x
         where exists (select 1 from jsonb_array_elements(coalesce(h.l, g.l, '[]')) e where e->>'t' = k.seite::text and e->>'w' = x.w->>'name')))
    from online_spiele o
    cross join lateral (select case when jsonb_typeof(o.bericht_heim->'liste') = 'array' then o.bericht_heim->'liste' end as l) h
    cross join lateral (select case when jsonb_typeof(o.bericht_gast->'liste') = 'array' then o.bericht_gast->'liste' end as l) g
   where o.spiel_id = p_id);
end $$;
-- Alle Würfe der Online-Partien je Werfer. p_namen: feste Werfer des Spiels, alle anderen zählen zusammen (name leer).
-- rel: Weite geteilt durch den Schnitt der Partie, aufsummiert. So stören Wetter und Strecke den Vergleich nicht.
create or replace function public.admin_werfer_vergleich(p_tage int, p_namen text[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (with p as (
      select o.spiel_id, case when jsonb_typeof(o.bericht_heim->'liste') = 'array' then o.bericht_heim->'liste' when jsonb_typeof(o.bericht_gast->'liste') = 'array' then o.bericht_gast->'liste' end as l
        from online_spiele o where o.erstellt > now() - least(greatest(coalesce(p_tage, 30), 1), 365) * interval '1 day'
        order by o.erstellt desc limit 500),   -- höchstens die neuesten 500 Partien, damit der Server wenig zu tun hat
    w as (select p.spiel_id, e->>'w' as name, (e->>'m')::numeric as m, e->>'wo' as wo, coalesce(e->>'ev', '') as ev from p cross join lateral jsonb_array_elements(p.l) e
           where p.l is not null and jsonb_typeof(e->'m') = 'number' and coalesce(e->>'wo', '') not in ('verfallen', 'unmoeglich')),
    v as (select w.*, avg(m) over (partition by spiel_id) as schnitt from w)
    select jsonb_build_object('partien', (select count(distinct spiel_id) from w), 'werfer', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select case when name = any(p_namen) then name end as name, count(*) as n, sum(m) as summe, round(sum(m / schnitt), 3) as rel, max(m) as weit, count(*) filter (where ev like '%Patzer%') as patzer, count(*) filter (where wo = 'strasse') as strasse
        from v where schnitt > 0 group by 1) x)));
end $$;
revoke all on function public.admin_partien(text, text, int), public.admin_partie(text, text), public.admin_werfer_vergleich(int, text[]) from public, anon, authenticated;
grant execute on function public.admin_partien(text, text, int), public.admin_partie(text, text), public.admin_werfer_vergleich(int, text[]) to authenticated;
commit;
notify pgrst, 'reload schema';
