-- Admin-Menü: Wer war gerade im Spiel aktiv? (27.12.2026)
-- Nur eine neue Lese-Funktion für Admin-Konten. Ändert keine Tabelle und keine vorhandene Funktion. Kann beliebig oft laufen.
-- Quelle sind nur Zeitpunkte, die das Konto ohnehin hat: Kluntje-Buchungen, Spielberichte der Online-Spiele, Start eines Versuchs in der Einzelmeisterschaft, letzte Änderung am Konto.
-- Was ein Admin selbst gemacht hat (schenken, umbenennen, sperren, Preis freigeben), zählt nicht als Aktivität des Spielers:
-- Es steht mit genau demselben Zeitpunkt in admin_log, weil beides in einem Aufruf passiert.
-- Rückbau: drop function if exists public.admin_online();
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
      select p.id, p.name, left(coalesce(p.club->>'name', ''), 40) as verein, left(coalesce(p.werfer->>'name', ''), 40) as werfer, p.kl, p.banned, p.created_at as seit,
             z.t as zuletzt, floor(extract(epoch from now() - z.t) / 60)::int as minuten,
             (select f.stufe from fleu_pass f where f.user_id = p.id and f.bis > now()) as pass
        from z join profiles p on p.id = z.id order by z.t desc, p.id limit 200) x));
end $$;
revoke all on function public.admin_online() from public, anon;
grant execute on function public.admin_online() to authenticated;
notify pgrst, 'reload schema';
