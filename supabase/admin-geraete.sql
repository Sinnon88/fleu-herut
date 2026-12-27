-- Admin-Menü: Mit welchem Handy und welcher Version spielt ein Konto? (27.12.2026)
-- Ändert keine vorhandene Tabelle oder Funktion. Kann beliebig oft laufen, nach admin-menue.
-- 1. konto_geraet und geraet_melden: Ab der nächsten App-Version meldet das Spiel beim Start mit Konto Version, System und Handymodell.
--    Je Konto und Art (Android-App, iPhone-App, Browser) gibt es genau eine Zeile, sie wird überschrieben. Weg mit dem Konto.
-- 2. admin_geraete: liest das und, was der Server auch ohne neue App weiß: den Gerätetyp der Anmeldungen (auth.sessions)
--    und die Version aus Spielberichten der Online-Spiele und aus dem Feedback.
-- Vorsicht bei Anmeldungen: iPhones nennen in der App seit iOS 26 immer 18.6 oder 18.7, viele Androids nur „Android 10; K“.
-- Wer sich mit Google anmeldet, erscheint zuerst als Browser, auch in der App. Erst nach der ersten Erneuerung stimmt es (app = null: unklar).
-- Rückbau: drop function if exists public.admin_geraete(uuid[]), public.geraet_melden(text, text, text, text); drop table if exists public.konto_geraet;
create table if not exists public.konto_geraet (
  user_id  uuid not null references auth.users(id) on delete cascade,
  art      text not null check (art in ('android', 'ios', 'browser')),
  version  text not null default '',
  os       text not null default '',
  modell   text not null default '',
  zeit     timestamptz not null default now(),
  primary key (user_id, art)
);
alter table public.konto_geraet enable row level security;
revoke all on public.konto_geraet from public, anon, authenticated;

create or replace function public.geraet_melden(p_art text, p_version text, p_os text default '', p_modell text default '') returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_art is null or p_art not in ('android', 'ios', 'browser') then return; end if;
  insert into konto_geraet as k (user_id, art, version, os, modell) values (auth.uid(), p_art, left(coalesce(p_version, ''), 20), left(coalesce(p_os, ''), 40), left(coalesce(p_modell, ''), 60))
  on conflict (user_id, art) do update set version = excluded.version, os = excluded.os, modell = excluded.modell, zeit = now()
   where (k.version, k.os, k.modell) is distinct from (excluded.version, excluded.os, excluded.modell) or k.zeit < now() - interval '1 hour';
end $$;

create or replace function public.admin_geraete(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v uuid[] := p_ids[1:250];
begin
  perform _admin_pflicht();
  return (select coalesce(jsonb_object_agg(i.id, jsonb_build_object(
    'gemeldet', (select coalesce(jsonb_agg(jsonb_build_object('art', k.art, 'version', k.version, 'os', k.os, 'modell', k.modell, 'zeit', k.zeit) order by k.zeit desc), '[]') from konto_geraet k where k.user_id = i.id),
    'anmeldung', (select coalesce(jsonb_agg(to_jsonb(y) order by y.zeit desc), '[]') from (
      select x.system, x.app, x.os, x.modell, max(x.zeit) as zeit from (
        select s.system, coalesce(s.modell, '') as modell, s.zeit,
               case when s.wv then true when s.frisch then false end as app,
               coalesce(case when s.system = 'android' then case when s.ua !~ 'Android 10; K\)' and s.ua !~ 'Android 10; K; wv' then substring(s.ua from 'Android ([0-9.]+)') end
                    when s.system in ('iphone', 'ipad') then coalesce(substring(s.ua from 'Version/([0-9.]+)'), replace(substring(s.ua from ' OS ([0-9_]+)'), '_', '.')) end, '') as os
          from (select a.user_agent as ua, a.refreshed_at is not null as frisch, greatest(a.created_at, a.refreshed_at at time zone 'utc') as zeit,
                       case when a.user_agent ~ 'Android' then 'android' when a.user_agent ~ 'iPhone' then 'iphone' when a.user_agent ~ 'iPad' or (a.user_agent ~ 'Macintosh' and a.user_agent !~ '(Safari|Firefox|Chrome)/') then 'ipad'
                            when a.user_agent ~ 'Macintosh' then 'mac' when a.user_agent ~ 'Windows' then 'windows' when a.user_agent ~ 'Linux' then 'linux' else '' end as system,
                       a.user_agent ~ '; wv\)' or (a.user_agent ~ '(iPhone|iPad|Macintosh)' and a.user_agent !~ '(Safari|Firefox|Chrome)/') as wv,
                       nullif(nullif(left(trim(substring(a.user_agent from 'Android [0-9.]+; ([^);]*?)(?: Build/[^);]*)?[);]')), 60), 'K'), 'Mobile') as modell
                  from auth.sessions a where a.user_id = i.id and a.user_agent is not null) s) x
       group by 1, 2, 3, 4 order by 5 desc limit 8) y),
    'version', (select to_jsonb(z) from (
      select left(b.x->>'version', 20) as version, b.x->>'geraet' = 'App' as app, o.erstellt as zeit from online_spiele o cross join lateral (select case when o.heim_konto = i.id then o.bericht_heim else o.bericht_gast end as x) b
       where i.id in (o.heim_konto, o.gast_konto) and b.x->>'version' ~ '^v[0-9.]+$'
      union all select split_part(f.app, ' ', 1), f.app like '% App', f.created_at from feedback f where f.user_id = i.id and f.app ~ '^v[0-9.]+ '
      order by 3 desc limit 1) z))), '{}')
    from (select distinct p.id from profiles p where p.id = any(v)) i);
end $$;

revoke all on function public.geraet_melden(text, text, text, text), public.admin_geraete(uuid[]) from public, anon;
grant execute on function public.geraet_melden(text, text, text, text), public.admin_geraete(uuid[]) to authenticated;
notify pgrst, 'reload schema';
