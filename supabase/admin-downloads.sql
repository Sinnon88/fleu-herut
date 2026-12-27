-- Admin-Menü: Downloads aus App Store und Google Play (27.12.2026)
-- Zwei neue Tabellen (nur für den Server lesbar) und eine Lese-Funktion für Admin-Konten. Ändert nichts Vorhandenes. Kann beliebig oft laufen.
-- Gefüllt werden die Tabellen von der Edge Function „downloads“ (supabase/functions/downloads/index.ts), sobald ein Admin das Menü öffnet.
-- Danach einmal die Kennungen eintragen (Händlernummer von Apple, Berichte-Speicher von Google), sie stehen nicht im öffentlichen Repo:
--   update public.store_abruf set kennung = '…' where store = 'apple';   -- App Store Connect, Verkäufe und Trends, Berichte: Nummer hinter dem Firmennamen
--   update public.store_abruf set kennung = '…' where store = 'google';  -- pubsite_prod_…
-- Rückbau: drop function if exists public.admin_downloads(); drop table if exists public.store_downloads, public.store_abruf;
create table if not exists public.store_downloads (
  store text not null check (store in ('apple', 'google')),
  tag date not null,
  neu int not null default 0,       -- erste Downloads
  erneut int not null default 0,    -- noch einmal geladen (nur Apple)
  updates int not null default 0,
  stand timestamptz not null default now(),
  primary key (store, tag));
create table if not exists public.store_abruf (
  store text primary key check (store in ('apple', 'google')),
  kennung text,                     -- Apple: Händlernummer, Google: Name des Berichte-Speichers
  versuch timestamptz,              -- letzter Versuch
  zuletzt timestamptz,              -- letzter Abruf ohne Fehler
  fehler text);                     -- schluessel | freigabe | sonst Text
alter table public.store_downloads enable row level security;
alter table public.store_abruf enable row level security;
revoke all on public.store_downloads, public.store_abruf from public, anon, authenticated;
insert into public.store_abruf (store) values ('apple'), ('google') on conflict (store) do nothing;

create or replace function public.admin_downloads() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'stores', (select jsonb_object_agg(a.store, jsonb_build_object(
        'neu', d.neu, 'erneut', d.erneut, 'bis', d.bis, 'zuletzt', a.zuletzt, 'versuch', a.versuch, 'fehler', left(a.fehler, 200)))
      from store_abruf a
      left join lateral (select sum(s.neu)::int as neu, sum(s.erneut)::int as erneut, max(s.tag) as bis from store_downloads s where s.store = a.store) d on true),
    'tage', (select coalesce(jsonb_agg(jsonb_build_object('tag', x.tag, 'apple', x.apple, 'google', x.google) order by x.tag), '[]') from (
      select s.tag, max(s.neu) filter (where s.store = 'apple') as apple, max(s.neu) filter (where s.store = 'google') as google
        from store_downloads s group by s.tag order by s.tag desc limit 400) x));
end $$;
revoke all on function public.admin_downloads() from public, anon;
grant execute on function public.admin_downloads() to authenticated;
notify pgrst, 'reload schema';
