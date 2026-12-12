-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- =============================================================================
-- Modalita' "chiave propria": ogni utente puo' usare la propria applicazione
-- Enable Banking (gratuita per i propri conti) invece di quella di chi gestisce
-- l'app. L'ID e la chiave privata arrivano alla funzione "banca", che salva la
-- chiave cifrata (AES-GCM con un segreto che sta solo nei secret della funzione).
-- RLS attiva e nessuna policy: gli utenti non leggono la tabella, nemmeno la
-- propria riga, e non si sincronizza sui dispositivi.
-- =============================================================================
create table public.bank_credentials (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  app_id     text not null,   -- ID dell'applicazione Enable Banking (il "kid" del JWT)
  chiave     text not null,   -- chiave privata cifrata: "v1:" + base64url(iv + testo cifrato)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.bank_credentials enable row level security;
revoke all on public.bank_credentials from anon, authenticated;
grant select, insert, update, delete on public.bank_credentials to service_role;

-- con quale applicazione e' stato fatto il collegamento: di chi gestisce l'app (false)
-- o dell'utente (true); serve per usare la stessa chiave nelle letture successive
alter table public.bank_connections add column chiave_propria boolean not null default false;
