-- Update-Hinweis und Pflicht-Update für die Apps ab 18.40 (27.12.2026)
-- Eine neue Tabelle und drei neue Funktionen, ändert nichts Vorhandenes. Kann beliebig oft laufen, nach admin-menue und admin-geraete.
-- Die App fragt app_version(art) ab, auch ohne Anmeldung, und schickt dabei nur „android“ oder „ios“. Den Rest entscheidet sie selbst:
--   neu     = neueste Version im Store. Ist die eigene älter, kommt ein Hinweis zum Wegklicken.
--   pflicht = Mindestversion. Ist die eigene älter, geht es erst nach dem Update weiter. Leer = keine Pflicht.
-- Google und Apple geben zu verschiedenen Zeiten frei, darum je Store eine Zeile. Am Anfang ist beides leer, dann passiert nichts.
-- Rückbau: drop function if exists public.app_version(text), public.admin_versionen(), public.admin_version_setzen(text, text, text, text); drop table if exists public.app_versionen;
begin;
create table if not exists public.app_versionen (
  art       text primary key check (art in ('android', 'ios')),
  neu       text not null default '' check (neu ~ '^(\d{1,3}\.\d{1,3})?$'),
  pflicht   text not null default '' check (pflicht ~ '^(\d{1,3}\.\d{1,3})?$'),
  text      text not null default '' check (char_length(text) <= 200),
  geaendert timestamptz
);
insert into public.app_versionen (art) values ('android'), ('ios') on conflict do nothing;
alter table public.app_versionen enable row level security;
revoke all on public.app_versionen from public, anon, authenticated;

create or replace function public.app_version(p_art text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('neu', neu, 'pflicht', pflicht, 'text', text) from app_versionen where art = p_art
$$;

-- Stand je Store, dazu wie viele Konten zuletzt mit welcher Version gemeldet waren (melden sich erst ab 18.40)
create or replace function public.admin_versionen() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return (select jsonb_object_agg(a.art, to_jsonb(a) - 'art' || jsonb_build_object('konten',
    (select coalesce(jsonb_object_agg(k.version, k.n), '{}') from (select version, count(*) as n from konto_geraet where art = a.art and version <> '' group by version) k))) from app_versionen a);
end $$;

create or replace function public.admin_version_setzen(p_art text, p_neu text, p_pflicht text, p_text text) returns void
language plpgsql security definer set search_path = public as $$
declare v_neu text := regexp_replace(trim(coalesce(p_neu, '')), '^v', '', 'i'); v_min text := regexp_replace(trim(coalesce(p_pflicht, '')), '^v', '', 'i');
begin
  perform _admin_pflicht();
  if v_neu !~ '^(\d{1,3}\.\d{1,3})?$' or v_min !~ '^(\d{1,3}\.\d{1,3})?$' then raise exception 'Schreib die Version so: 18.41'; end if;
  if v_min <> '' and v_neu = '' then raise exception 'Trag zuerst ein, welche Version im Store ist.'; end if;
  if v_min <> '' and string_to_array(v_min, '.')::int[] > string_to_array(v_neu, '.')::int[] then
    raise exception 'Die Mindestversion darf nicht neuer sein als die Version im Store. Sonst kommt niemand mehr ins Spiel.';
  end if;
  update app_versionen set neu = v_neu, pflicht = v_min, text = left(trim(coalesce(p_text, '')), 200), geaendert = now() where art = p_art;
  if not found then raise exception 'Unbekannter Store.'; end if;
end $$;

revoke all on function public.app_version(text), public.admin_versionen(), public.admin_version_setzen(text, text, text, text) from public, anon, authenticated;
grant execute on function public.app_version(text) to anon, authenticated;
grant execute on function public.admin_versionen(), public.admin_version_setzen(text, text, text, text) to authenticated;
commit;
notify pgrst, 'reload schema';
