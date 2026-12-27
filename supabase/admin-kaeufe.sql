-- Admin-Menü: Wer hat was gekauft? (27.12.2026)
-- Nur eine neue Lese-Funktion für Admin-Konten. Ändert keine Tabelle und keine vorhandene Funktion. Kann beliebig oft laufen.
-- Testkäufe (Sandbox) zählen nicht mit, erstattete Käufe stehen in der Liste, zählen aber nicht in die Summe.
-- Gezählt wird die gekaufte Menge ohne Paket-Bonus. Die Spalte bonus darf dabei auch noch fehlen.
-- Rückbau: drop function if exists public.admin_kaeufe();
create or replace function public.admin_kaeufe() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _admin_pflicht();
  return jsonb_build_object(
    'summe', (select coalesce(jsonb_object_agg(x.user_id, jsonb_build_object('kl', x.kl, 'n', x.n, 'abo', x.abo)), '{}') from (
      select k.user_id, sum(k.kl - coalesce((to_jsonb(k)->>'bonus')::int, 0)) as kl, count(*) filter (where k.kl > 0) as n, count(*) filter (where k.kl = 0) as abo from iap_kaeufe k
       where user_id is not null and widerrufen is null and umgebung is distinct from 'Sandbox' group by user_id) x),
    'liste', (select coalesce(jsonb_agg(to_jsonb(y)), '[]') from (
      select k.user_id as konto, p.name, k.produkt, k.store, coalesce(k.gekauft, k.erstellt) as zeit, k.widerrufen from iap_kaeufe k left join profiles p on p.id = k.user_id
       where k.umgebung is distinct from 'Sandbox' order by coalesce(k.gekauft, k.erstellt) desc, k.id desc limit 100) y));
end $$;
revoke all on function public.admin_kaeufe() from public, anon;
grant execute on function public.admin_kaeufe() to authenticated;
notify pgrst, 'reload schema';
