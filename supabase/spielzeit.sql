-- Spielzeit und eigene Zahlen im Konto (ab 18.44, 29.12.2026)
-- Nur eine neue Tabelle und eine neue Funktion, ändert nichts Vorhandenes. Kann beliebig oft laufen.
-- Je Konto und Gerät eine Zeile mit dem ganzen Stand dieses Geräts. Das Spiel meldet immer den Gesamtstand, darum zählt nichts doppelt.
-- werte: s = Sekunden, n = Würfe, m = Meter, g_… / w_… = Spiele und Siege je Spielart. Beginnt der Name mit b, ist es eine Bestweite (größte zählt), sonst wird summiert.
-- Zurück kommt der Stand der anderen Geräte zusammen, das eigene Gerät kennt seinen Stand selbst.
-- Die Zahlen kommen vom Gerät und sind nur für den Spieler selbst: nie für Kluntje, Preise oder Bestenlisten benutzen.
-- Rückbau: drop function if exists public.spielzeit_melden(text, jsonb); drop table if exists public.konto_spielzeit;
create table if not exists public.konto_spielzeit (
  user_id  uuid not null references public.profiles(id) on delete cascade,
  geraet   text not null,
  werte    jsonb not null default '{}',
  seit     timestamptz not null default now(),
  zeit     timestamptz not null default now(),
  primary key (user_id, geraet)
);
alter table public.konto_spielzeit enable row level security;   -- keine Richtlinien: nur über die Funktion
revoke all on public.konto_spielzeit from public, anon, authenticated;

create or replace function public.spielzeit_melden(p_geraet text, p_werte jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v jsonb;
begin
  if u is null or p_geraet is null or p_geraet !~ '^[0-9a-f]{24}$' or not exists (select 1 from profiles where id = u) then return null; end if;
  if jsonb_typeof(p_werte) is distinct from 'object' or length(p_werte::text) > 4000 then return null; end if;
  -- nur bekannte Form, höchstens 60 Zahlen, Bestweiten bis 1000 m. Kleiner als gespeichert wird nichts
  select coalesce(jsonb_object_agg(x.k, x.n), '{}') into v from (
    select e.key as k, least((e.value #>> '{}')::numeric, case when e.key like 'b%' then 1000 else 1000000000 end) as n
      from jsonb_each(p_werte) e where e.key ~ '^[a-z_]{1,20}$' and case when jsonb_typeof(e.value) = 'number' then (e.value #>> '{}')::numeric > 0 else false end order by e.key limit 60) x;
  if exists (select 1 from konto_spielzeit where user_id = u and geraet = p_geraet) or (select count(*) from konto_spielzeit where user_id = u) < 30 then
    insert into konto_spielzeit as t (user_id, geraet, werte) values (u, p_geraet, v)
    on conflict (user_id, geraet) do update set zeit = now(), werte = (select coalesce(jsonb_object_agg(y.k, y.n), '{}') from (
      select z.key as k, max((z.value #>> '{}')::numeric) as n from (select * from jsonb_each(t.werte) union all select * from jsonb_each(excluded.werte)) z group by z.key order by z.key limit 60) y);
  end if;
  return jsonb_build_object('seit', (select min(seit) from konto_spielzeit where user_id = u), 'werte', (select coalesce(jsonb_object_agg(y.k, y.n), '{}') from (
    select e.key as k, case when e.key like 'b%' then max((e.value #>> '{}')::numeric) else sum((e.value #>> '{}')::numeric) end as n
      from konto_spielzeit t, jsonb_each(t.werte) e where t.user_id = u and t.geraet <> p_geraet group by e.key) y));
end $$;
revoke all on function public.spielzeit_melden(text, jsonb) from public, anon;
grant execute on function public.spielzeit_melden(text, jsonb) to authenticated;
notify pgrst, 'reload schema';
