-- Admin-Menü: Partien mit allen Würfen ansehen (30.12.2026)
-- Nur zwei Lese-Funktionen für Admin-Konten, keine Tabelle ändert sich. Kann beliebig oft laufen, nach admin-menue und dem Vereins-Gewinnspiel.
-- Rückbau: drop function if exists public.admin_partien(text, text, int), public.admin_partie(text, text);
begin;
-- p_art: wettkampf | freunde | em. p_suche: Teil eines Spielernamens. 30 je Seite, neueste zuerst.
create or replace function public.admin_partien(p_art text, p_suche text default '', p_seite int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_suche, ''))); v_ab int := greatest(coalesce(p_seite, 0), 0) * 30;
begin
  perform _admin_pflicht();
  if p_art = 'em' then
    return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select v.user_id::text || '|' || v.month || '|' || extract(epoch from v.los)::text as id, v.los as zeit, v.month as woche, p.name as heim, v.user_id as heim_konto, v.t as heim_wuerfe, v.m as meter, v.sek as dauer
        from gw_versuche v join profiles p on p.id = v.user_id
       where v.t is not null and v.wuerfe is not null and (q = '' or position(q in lower(p.name)) > 0)
       order by v.los desc, v.user_id limit 30 offset v_ab) x);
  end if;
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select o.spiel_id as id, o.erstellt as zeit, o.heim_name as heim, o.gast_name as gast, o.heim_konto, o.gast_konto, o.heim_wuerfe, o.gast_wuerfe, o.sieger, o.ergebnis, o.art, o.strecke, o.dauer_s as dauer
      from online_spiele o
     where o.modus = p_art and (q = '' or position(q in lower(coalesce(o.heim_name, ''))) > 0 or position(q in lower(coalesce(o.gast_name, ''))) > 0)
     order by o.erstellt desc, o.spiel_id limit 30 offset v_ab) x);
end $$;

-- Eine Partie mit ihrer Wurfliste. Haben beide Geräte berichtet, gilt die längere Liste.
create or replace function public.admin_partie(p_art text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if p_art = 'em' then
    return (select jsonb_build_object('strecke', coalesce(a.strecke, v.month), 'wuerfe', v.wuerfe)
      from gw_versuche v join gw_aktionen a on a.month = v.month
     where v.user_id::text = split_part(p_id, '|', 1) and v.month = split_part(p_id, '|', 2) and extract(epoch from v.los)::text = split_part(p_id, '|', 3));
  end if;
  return (select jsonb_build_object('wetter', o.wetter, 'wind', o.wind, 'klasse', o.klasse, 'liste',
      case when coalesce(jsonb_array_length(h.l), 0) >= coalesce(jsonb_array_length(g.l), 0) then h.l else g.l end)
    from online_spiele o
    cross join lateral (select case when jsonb_typeof(o.bericht_heim->'liste') = 'array' then o.bericht_heim->'liste' end as l) h
    cross join lateral (select case when jsonb_typeof(o.bericht_gast->'liste') = 'array' then o.bericht_gast->'liste' end as l) g
   where o.spiel_id = p_id);
end $$;
revoke all on function public.admin_partien(text, text, int), public.admin_partie(text, text) from public, anon, authenticated;
grant execute on function public.admin_partien(text, text, int), public.admin_partie(text, text) to authenticated;
commit;
notify pgrst, 'reload schema';
