-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- Crea le tabelle nuove: soldi con gli amici, garanzie, viaggi ed eventi.
-- Dopo, in PowerSync: Sync Streams > incolla powersync/sync-config.yaml > Deploy.

-- =============================================================================
-- Soldi con gli amici: chi ti deve quanto (e quanto devi tu), con promemoria.
-- importo_cent > 0: l'amico ti deve; < 0: devi tu. restituito_cent e' quanto
-- e' gia' tornato (sempre positivo). Le righe stanno nello spazio personale
-- (o in quello di coppia, se il prestito e' di tutti e due).
-- =============================================================================
create table if not exists public.friend_loans (
  id              uuid primary key default gen_random_uuid(),
  space_id        uuid not null references public.spaces (id) on delete cascade,
  persona         text not null check (length(btrim(persona)) > 0),
  importo_cent    bigint not null check (importo_cent <> 0),
  restituito_cent bigint not null default 0 check (restituito_cent >= 0),
  data            date not null,
  descrizione     text,
  transaction_id  uuid references public.transactions (id) on delete set null,  -- movimento di partenza
  promemoria      date,                                                         -- quando ricordarlo
  saldato_il      date,
  created_by      uuid references auth.users (id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  check (restituito_cent <= abs(importo_cent))
);
create index if not exists friend_loans_spazio on public.friend_loans (space_id);

drop trigger if exists tocca_updated_at on public.friend_loans;
create trigger tocca_updated_at before update on public.friend_loans
  for each row execute function public.tocca_updated_at();
drop trigger if exists registra_modifica on public.friend_loans;
create trigger registra_modifica after insert or update or delete on public.friend_loans
  for each row execute function private.registra_modifica();

alter table public.friend_loans enable row level security;
drop policy if exists lettura on public.friend_loans;
drop policy if exists creazione on public.friend_loans;
drop policy if exists modifica on public.friend_loans;
drop policy if exists eliminazione on public.friend_loans;
create policy lettura on public.friend_loans for select to authenticated
  using (private.is_member(space_id));
create policy creazione on public.friend_loans for insert to authenticated
  with check (private.can_write(space_id));
create policy modifica on public.friend_loans for update to authenticated
  using (private.can_write(space_id)) with check (private.can_write(space_id));
create policy eliminazione on public.friend_loans for delete to authenticated
  using (private.can_write(space_id));
grant select, insert, update, delete on public.friend_loans to authenticated;

-- Sincronizzazione con PowerSync
alter table public.friend_loans replica identity full;
do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'powersync' and schemaname = 'public' and tablename = 'friend_loans') then
    alter publication powersync add table public.friend_loans;
  end if;
end $$;

-- =============================================================================
-- Garanzie e viaggi.
-- - warranties: garanzie dei prodotti comprati (di solito 24 mesi), collegate
--   al movimento (e quindi ai suoi scontrini).
-- - trips: viaggi ed eventi con periodo, budget e valuta; i movimenti del
--   viaggio sono quelli con la sua etichetta (tag_id).
-- =============================================================================
create table if not exists public.warranties (
  id             uuid primary key default gen_random_uuid(),
  space_id       uuid not null references public.spaces (id) on delete cascade,
  transaction_id uuid references public.transactions (id) on delete set null,
  prodotto       text not null check (length(btrim(prodotto)) > 0),
  negozio        text,
  data_acquisto  date not null,
  scadenza       date not null,
  note           text,
  created_by     uuid references auth.users (id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  check (scadenza >= data_acquisto)
);
create index if not exists warranties_spazio on public.warranties (space_id);

create table if not exists public.trips (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  nome        text not null check (length(btrim(nome)) > 0),
  dal         date not null,
  al          date not null,
  budget_cent bigint check (budget_cent is null or budget_cent > 0),
  valuta      char(3),                                                   -- es. USD, GBP
  cambio      numeric(18,6) check (cambio is null or cambio > 0),       -- unita' di valuta per 1 euro
  tag_id      uuid references public.tags (id) on delete set null,       -- etichetta dei movimenti
  note        text,
  created_by  uuid references auth.users (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  check (al >= dal)
);
create index if not exists trips_spazio on public.trips (space_id);

do $$
declare t text;
begin
  foreach t in array array['warranties', 'trips'] loop
    execute format('drop trigger if exists tocca_updated_at on public.%I', t);
    execute format('create trigger tocca_updated_at before update on public.%I
                    for each row execute function public.tocca_updated_at()', t);
    execute format('drop trigger if exists registra_modifica on public.%I', t);
    execute format('create trigger registra_modifica after insert or update or delete on public.%I
                    for each row execute function private.registra_modifica()', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists lettura on public.%I', t);
    execute format('drop policy if exists creazione on public.%I', t);
    execute format('drop policy if exists modifica on public.%I', t);
    execute format('drop policy if exists eliminazione on public.%I', t);
    execute format('create policy lettura on public.%I for select to authenticated
                    using (private.is_member(space_id))', t);
    execute format('create policy creazione on public.%I for insert to authenticated
                    with check (private.can_write(space_id))', t);
    execute format('create policy modifica on public.%I for update to authenticated
                    using (private.can_write(space_id)) with check (private.can_write(space_id))', t);
    execute format('create policy eliminazione on public.%I for delete to authenticated
                    using (private.can_write(space_id))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('alter table public.%I replica identity full', t);
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'powersync' and schemaname = 'public' and tablename = t) then
      execute format('alter publication powersync add table public.%I', t);
    end if;
  end loop;
end $$;
