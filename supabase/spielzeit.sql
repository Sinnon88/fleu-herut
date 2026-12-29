-- Spielzeit und eigene Zahlen im Konto (ab 18.44, 29.12.2026)
-- Nur eine neue Tabelle und eine neue Funktion, ändert nichts Vorhandenes. Kann beliebig oft laufen.
-- Je Konto und Gerät eine Zeile mit dem ganzen Stand dieses Geräts. Das Spiel meldet immer den Gesamtstand, darum zählt nichts doppelt.
-- Zurück kommt die Summe der anderen Geräte, das eigene Gerät kennt seinen Stand selbst.
-- Die Zahlen kommen vom Gerät und sind nur für den Spieler selbst: nie für Kluntje, Preise oder Bestenlisten benutzen.
-- Rückbau: drop function if exists public.spielzeit_melden(text, int, int, int, int, int, real); drop table if exists public.konto_spielzeit;
create table if not exists public.konto_spielzeit (
  user_id  uuid not null references public.profiles(id) on delete cascade,
  geraet   text not null,
  sek      int not null default 0,
  spiele   int not null default 0,
  siege    int not null default 0,
  wuerfe   int not null default 0,
  meter    int not null default 0,
  weit     real not null default 0,
  seit     timestamptz not null default now(),
  zeit     timestamptz not null default now(),
  primary key (user_id, geraet)
);
alter table public.konto_spielzeit enable row level security;   -- keine Richtlinien: nur über die Funktion
revoke all on public.konto_spielzeit from public, anon, authenticated;

create or replace function public.spielzeit_melden(p_geraet text, p_sek int, p_spiele int, p_siege int, p_wuerfe int, p_meter int, p_weit real) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid();
begin
  if u is null or p_geraet is null or p_geraet !~ '^[0-9a-f]{24}$' or not exists (select 1 from profiles where id = u) then return null; end if;
  if exists (select 1 from konto_spielzeit where user_id = u and geraet = p_geraet) or (select count(*) from konto_spielzeit where user_id = u) < 30 then
    insert into konto_spielzeit as k (user_id, geraet, sek, spiele, siege, wuerfe, meter, weit)
    values (u, p_geraet, least(greatest(coalesce(p_sek, 0), 0), 100000000), least(greatest(coalesce(p_spiele, 0), 0), 1000000), least(greatest(coalesce(p_siege, 0), 0), 1000000),
            least(greatest(coalesce(p_wuerfe, 0), 0), 10000000), least(greatest(coalesce(p_meter, 0), 0), 1000000000), case when p_weit between 0 and 1000 then p_weit else 0 end)
    on conflict (user_id, geraet) do update set sek = greatest(k.sek, excluded.sek), spiele = greatest(k.spiele, excluded.spiele), siege = greatest(k.siege, excluded.siege),
      wuerfe = greatest(k.wuerfe, excluded.wuerfe), meter = greatest(k.meter, excluded.meter), weit = greatest(k.weit, excluded.weit), zeit = now();
  end if;
  return (select jsonb_build_object('sek', coalesce(sum(sek) filter (where geraet <> p_geraet), 0), 'spiele', coalesce(sum(spiele) filter (where geraet <> p_geraet), 0), 'siege', coalesce(sum(siege) filter (where geraet <> p_geraet), 0),
    'wuerfe', coalesce(sum(wuerfe) filter (where geraet <> p_geraet), 0), 'meter', coalesce(sum(meter) filter (where geraet <> p_geraet), 0), 'weit', coalesce(max(weit) filter (where geraet <> p_geraet), 0), 'seit', min(seit))
    from konto_spielzeit where user_id = u);
end $$;
revoke all on function public.spielzeit_melden(text, int, int, int, int, int, real) from public, anon;
grant execute on function public.spielzeit_melden(text, int, int, int, int, int, real) to authenticated;
notify pgrst, 'reload schema';
