-- Eigene Vereine, Werfer und Bahnweiser im Konto (ab 18.44, 29.12.2026): mit demselben Konto auf jedem Gerät dieselben
-- Nur eine neue Tabelle und eine neue Funktion, ändert nichts Vorhandenes. Kann beliebig oft laufen.
-- Je Konto und Sache eine Zeile. art: k = Verein, w = Werfer, b = Bahnweiser, e = Einstellung (Stammverein). d = Inhalt, leer = gelöscht.
-- t = Zeitpunkt der Änderung (Millisekunden, vom Gerät, nie in der Zukunft): die neuere Änderung gilt. nr = laufende Nummer je Konto, damit ein Gerät nur Neues holt.
-- Der Konto-Werfer selbst und der Verein für die Bestenliste bleiben in profiles.
-- Rückbau: drop function if exists public.konto_sachen_abgleich(bigint, jsonb); drop table if exists public.konto_sachen;
create table if not exists public.konto_sachen (
  user_id uuid not null references public.profiles(id) on delete cascade,
  id      text not null,
  art     text not null,
  d       jsonb,
  t       bigint not null,
  nr      bigint not null,
  primary key (user_id, id)
);
create index if not exists konto_sachen_nr on public.konto_sachen (user_id, nr);
alter table public.konto_sachen enable row level security;   -- keine Richtlinien: nur über die Funktion
revoke all on public.konto_sachen from public, anon, authenticated;

-- p_seit = letzte bekannte Nummer, p_sachen = geänderte Sachen [{id, art, d, t}]
-- zurück: nr = neueste Nummer, ok = {id: t} der angenommenen, sachen = alles Neue seit p_seit und die neuere Fassung von abgelehnten
create or replace function public.konto_sachen_abgleich(p_seit bigint, p_sachen jsonb default '[]') returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); x jsonb; v_id text; v_d jsonb; v_t bigint; v_nr bigint; v_n int; v_b bigint; v_ok jsonb := '{}'; v_weg text[] := '{}'; v_at bigint; v_ab bigint; v_neu boolean;
  v_jetzt bigint := floor(extract(epoch from clock_timestamp()) * 1000);
begin
  if u is null or not exists (select 1 from profiles where id = u) then return null; end if;
  if jsonb_typeof(p_sachen) is distinct from 'array' or jsonb_array_length(p_sachen) > 60 then raise exception 'ungültig'; end if;
  perform pg_advisory_xact_lock(hashtextextended('konto_sachen:' || u::text, 0));   -- zwei Geräte gleichzeitig: nacheinander, sonst übersieht eins eine Nummer
  select coalesce(max(nr), 0), count(*), coalesce(sum(octet_length(d::text)), 0) into v_nr, v_n, v_b from konto_sachen where user_id = u;
  for x in select * from jsonb_array_elements(p_sachen) loop
    v_id := x->>'id'; v_d := nullif(x->'d', 'null'::jsonb);
    continue when jsonb_typeof(x) <> 'object' or v_id is null or v_id !~ '^[A-Za-z0-9_-]{2,40}$' or coalesce(x->>'art', '') not in ('k', 'w', 'b', 'e')
      or jsonb_typeof(x->'t') is distinct from 'number' or (v_d is not null and (jsonb_typeof(v_d) <> 'object' or octet_length(v_d::text) > 100000));
    v_t := least(greatest((x->>'t')::numeric, 1), v_jetzt)::bigint;
    select t, coalesce(octet_length(d::text), 0) into v_at, v_ab from konto_sachen where user_id = u and id = v_id;
    v_neu := not found; if v_neu then v_ab := 0; end if;
    if not v_neu and v_at >= v_t then v_weg := v_weg || v_id; continue; end if;
    if v_d is not null then   -- Grenzen je Konto: 1000 Zeilen (auch gelöschte) und 6 MB. Löschen geht immer
      continue when v_b - v_ab + octet_length(v_d::text) > 6000000 or (v_neu and v_n >= 1000);
    end if;
    v_ok := v_ok || jsonb_build_object(v_id, v_t);
    continue when v_d is null and v_neu;   -- gelöscht, bevor es je hier war
    v_nr := v_nr + 1; v_b := v_b - v_ab + coalesce(octet_length(v_d::text), 0); if v_neu then v_n := v_n + 1; end if;
    insert into konto_sachen (user_id, id, art, d, t, nr) values (u, v_id, x->>'art', v_d, v_t, v_nr)
      on conflict (user_id, id) do update set art = excluded.art, d = excluded.d, t = excluded.t, nr = excluded.nr;
  end loop;
  return jsonb_build_object('nr', v_nr, 'ok', v_ok, 'sachen', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'art', art, 'd', d, 't', t) order by nr), '[]')
    from konto_sachen where user_id = u and (nr > coalesce(p_seit, 0) or id = any(v_weg)) and not v_ok ? id));
end $$;
revoke all on function public.konto_sachen_abgleich(bigint, jsonb) from public, anon;
grant execute on function public.konto_sachen_abgleich(bigint, jsonb) to authenticated;
notify pgrst, 'reload schema';
