-- Welche Fassung läuft im Browser? (28.12.2026) Umschalten im Admin-Menü, Seite „App-Version“.
-- Eine neue Tabelle und drei neue Funktionen, ändert nichts Vorhandenes. Kann beliebig oft laufen, nach admin-menue. Die Apps sind nicht betroffen.
--   '' = immer die neueste Fassung (index.html), sonst eine Nummer aus versionen/, z. B. 18.38.
-- Rückbau: drop function if exists public.web_fassung(), public.admin_web(), public.admin_web_setzen(text); drop table if exists public.web_fassungen;
begin;
create table if not exists public.web_fassungen (
  id        boolean primary key default true check (id),
  live      text not null default '' check (live ~ '^(\d{1,3}\.\d{1,3})?$'),
  geaendert timestamptz
);
insert into public.web_fassungen (id) values (true) on conflict do nothing;
alter table public.web_fassungen enable row level security;
revoke all on public.web_fassungen from public, anon, authenticated;

create or replace function public.web_fassung() returns text
language sql stable security definer set search_path = public as $$ select live from web_fassungen $$;

create or replace function public.admin_web() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select jsonb_build_object('live', live, 'geaendert', geaendert) from web_fassungen);
end $$;

create or replace function public.admin_web_setzen(p_live text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  if coalesce(p_live, '-') !~ '^(\d{1,3}\.\d{1,3})?$' then raise exception 'Unbekannte Fassung.'; end if;
  update web_fassungen set live = p_live, geaendert = now() where id;
end $$;

revoke all on function public.web_fassung(), public.admin_web(), public.admin_web_setzen(text) from public, anon, authenticated;
grant execute on function public.web_fassung() to anon, authenticated;
grant execute on function public.admin_web(), public.admin_web_setzen(text) to authenticated;
commit;
notify pgrst, 'reload schema';
