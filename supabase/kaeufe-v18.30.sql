-- Fleu herut! v18.30 – Käufe über Google Play: stündlicher Abgleich mit Google
-- Voraussetzung: supabase/kaeufe-v18.29.sql ist ausgeführt (Tabellen iap_kaeufe, fleu_pass, Funktionen _iap_*).
-- Darf mehrfach laufen.
--
-- Google schickt ohne Pub/Sub (Google Cloud mit Kreditkarte) keine Mitteilungen über Verlängerung, Kündigung und
-- Erstattung. Deshalb fragt die Edge Function „iap“ jede Stunde selbst bei Google nach ({"sync":"google"}):
--   · Abos, die in den nächsten 24 Stunden ablaufen oder vor Kurzem abgelaufen sind → neuer Stand
--   · Erstattungen/Rückbuchungen der letzten 3 Tage (Voided Purchases API) → Kluntje zurück bzw. Pass endet
-- Das Spiel gleicht laufende Abos außerdem bei jedem Start der Android-App ab.

-- Sperre gegen zu häufige Läufe (die Funktion läuft höchstens alle 20 Minuten, egal wer sie anstößt)
create table if not exists public.iap_sync (
  name  text primary key,
  lauf  timestamptz not null default now()
);
alter table public.iap_sync enable row level security;   -- keine Richtlinien: nur die Funktion (Datenbank-Zugang)
revoke all on public.iap_sync from anon, authenticated;

-- Zeitplan: jede Stunde um :23 die Funktion aufrufen
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;

select cron.schedule(
  'iap-google-abgleich',
  '23 * * * *',
  $job$
    select net.http_post(
      url     := 'https://viumdieisapdmcgwribj.supabase.co/functions/v1/iap',
      body    := '{"sync":"google"}'::jsonb,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      timeout_milliseconds := 30000
    );
  $job$
);

-- Kontrolle
select jobid, jobname, schedule, active from cron.job where jobname = 'iap-google-abgleich';
