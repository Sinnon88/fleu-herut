-- Höhenkarte (Gefälle auf der Straße, ab 18.44): im Admin-Menü ganz aus- und anschalten und je Spielart festlegen (30.12.2026)
-- Eine neue Tabelle und drei neue Funktionen, ändert nichts Vorhandenes. Kann beliebig oft laufen, nach admin-menue.
--   stand 'aus' = niemand, 'test' = nur die Admin-Konten, 'an' = alle. Am Anfang aus.
--   wo          = Spielarten: cpu, zwei, freunde, uebung, em (Einzelmeisterschaft), wettkampf
-- Rückbau: drop function if exists public.hoehenkarte(), public.admin_hoehenkarte(), public.admin_hoehenkarte_setzen(text, text[]); drop table if exists public.hoehenkarten;
begin;
create table if not exists public.hoehenkarten (
  id        boolean primary key default true check (id),
  stand     text not null default 'aus' check (stand in ('aus', 'test', 'an')),
  wo        text[] not null default '{cpu,zwei,freunde,uebung}' check (wo <@ array['cpu', 'zwei', 'freunde', 'uebung', 'em', 'wettkampf']),
  geaendert timestamptz
);
insert into public.hoehenkarten (id) values (true) on conflict do nothing;
alter table public.hoehenkarten enable row level security;
revoke all on public.hoehenkarten from public, anon, authenticated;

create or replace function public.hoehenkarte() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('an', stand = 'an' or (stand = 'test' and _admin()), 'wo', to_jsonb(wo))
    || case when stand = 'test' and _admin() then '{"test": true}'::jsonb else '{}'::jsonb end from hoehenkarten   -- test: gilt nur für dieses Konto, nicht für das Gerät
$$;

create or replace function public.admin_hoehenkarte() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select jsonb_build_object('stand', stand, 'wo', to_jsonb(wo), 'geaendert', geaendert) from hoehenkarten);
end $$;

create or replace function public.admin_hoehenkarte_setzen(p_stand text, p_wo text[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if coalesce(p_stand, '-') not in ('aus', 'test', 'an') then raise exception 'Unbekannte Einstellung.'; end if;
  if p_wo is null or array_position(p_wo, null) is not null or not p_wo <@ array['cpu', 'zwei', 'freunde', 'uebung', 'em', 'wettkampf'] then raise exception 'Unbekannte Spielart.'; end if;
  update hoehenkarten set stand = p_stand, wo = p_wo, geaendert = now() where id;
end $$;

revoke all on function public.hoehenkarte(), public.admin_hoehenkarte(), public.admin_hoehenkarte_setzen(text, text[]) from public, anon, authenticated;
grant execute on function public.hoehenkarte() to anon, authenticated;
grant execute on function public.admin_hoehenkarte(), public.admin_hoehenkarte_setzen(text, text[]) to authenticated;
commit;
notify pgrst, 'reload schema';
