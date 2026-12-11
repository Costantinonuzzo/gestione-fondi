-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- =============================================================================
-- Tabella delle segnalazioni di problemi inviate dall'app (Profilo > Segnala un
-- problema). Senza questa tabella l'app tiene le segnalazioni in coda sul
-- dispositivo e riprova; le leggi in Table Editor > segnalazioni.
-- =============================================================================
create table if not exists public.segnalazioni (
  id uuid primary key,
  user_id uuid default auth.uid() references auth.users (id) on delete set null,
  email text default (auth.jwt() ->> 'email'),
  testo text not null check (char_length(testo) between 1 and 4000),
  atteso text check (char_length(atteso) <= 4000),
  versione integer not null default 0,
  sistema text check (char_length(sistema) <= 200),
  registro text check (char_length(registro) <= 30000),
  stato text not null default 'nuova' check (stato in ('nuova', 'letta', 'risolta')),
  created_at timestamptz not null default now()
);
create index if not exists segnalazioni_stato_idx on public.segnalazioni (stato, created_at desc);

alter table public.segnalazioni enable row level security;
drop policy if exists segnalazioni_invio on public.segnalazioni;
create policy segnalazioni_invio on public.segnalazioni for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists segnalazioni_lettura on public.segnalazioni;
create policy segnalazioni_lettura on public.segnalazioni for select to authenticated
  using (user_id = auth.uid());
grant select, insert on public.segnalazioni to authenticated;
