-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- =============================================================================
-- Collegamenti PSD2 con le banche (Enable Banking).
-- Li legge e scrive solo la funzione "banca" con la chiave segreta del progetto:
-- RLS attiva e nessuna policy, quindi gli utenti dell'app non li vedono
-- (l'app chiede lo stato alla funzione). Non vanno nella sincronizzazione.
-- =============================================================================
create table public.bank_connections (
  id                   uuid primary key default gen_random_uuid(),
  space_id             uuid not null references public.spaces (id) on delete cascade,
  account_id           uuid not null references public.accounts (id) on delete cascade,
  created_by           uuid references auth.users (id) on delete set null,
  banca                text not null,                 -- nome dell'ASPSP, es. 'Revolut'
  paese                char(2) not null,              -- paese dell'ASPSP, es. 'IT'
  stato                text not null default 'in_attesa'
                         check (stato in ('in_attesa', 'attivo', 'scaduto', 'revocato', 'errore')),
  richiesta            uuid not null default gen_random_uuid() unique,  -- "state" del ritorno dalla banca
  session_id           text,
  conti                jsonb not null default '[]',   -- conti autorizzati: uid, iban, nome, valuta
  conto_banca          text,                          -- uid del conto della banca abbinato ad account_id
  valido_fino          timestamptz,                   -- scadenza del consenso PSD2
  ultimo_aggiornamento timestamptz,
  errore               text,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create index bank_connections_spazio on public.bank_connections (space_id);

alter table public.bank_connections enable row level security;
revoke all on public.bank_connections from anon, authenticated;
