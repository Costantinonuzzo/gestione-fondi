-- =============================================================================
-- App Gestione Fondi - schema principale
-- Regole:
--   * importi in centesimi interi (bigint), mai numeri in virgola mobile
--   * chiavi UUID generate dal client (creazione offline con PowerSync)
--   * cancellazione logica (deleted_at) per la sincronizzazione
--   * ogni dato appartiene a uno "spazio" (personale o condiviso): confine dei permessi
--   * nessun vincolo che coinvolga piu' righe (es. somma degli split): PowerSync
--     carica le modifiche una riga alla volta, quindi i controlli incrociati
--     sono fatti dall'app e dalla vista v_controllo_split
-- =============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Tipi
-- ---------------------------------------------------------------------------
create type space_kind        as enum ('personale', 'condiviso');
create type member_role       as enum ('owner', 'member', 'viewer');
create type account_kind      as enum ('corrente', 'carta_credito', 'carta_prepagata', 'contanti',
                                       'risparmio', 'salvadanaio', 'investimenti', 'buoni_pasto',
                                       'wallet', 'prestito');
create type category_kind     as enum ('spesa', 'entrata');
create type category_nature   as enum ('fissa', 'variabile_ricorrente', 'variabile');
create type category_need     as enum ('essenziale', 'importante', 'discrezionale');
create type transaction_kind  as enum ('uscita', 'entrata', 'giroconto', 'rimborso');
create type transaction_state as enum ('registrato', 'pianificato');
create type recurrence_kind   as enum ('abbonamento', 'bolletta', 'affitto', 'mutuo', 'rata',
                                       'assicurazione', 'tassa', 'stipendio', 'altro');
create type insight_state     as enum ('nuovo', 'visto', 'ignorato');

-- ---------------------------------------------------------------------------
-- Funzione comune: aggiorna updated_at
-- ---------------------------------------------------------------------------
create or replace function public.tocca_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- Profili e spazi
-- ---------------------------------------------------------------------------
create table public.profiles (
  id                 uuid primary key references auth.users (id) on delete cascade,
  email              text,
  nome               text,
  valuta             char(3) not null default 'EUR',
  giorno_inizio_mese smallint not null default 1 check (giorno_inizio_mese between 1 and 28),
  lingua             text not null default 'it',
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create table public.spaces (
  id         uuid primary key default gen_random_uuid(),
  nome       text not null,
  tipo       space_kind not null,
  owner_id   uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.space_members (
  id            uuid primary key default gen_random_uuid(),
  space_id      uuid not null references public.spaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  ruolo         member_role not null default 'member',
  quota_default numeric(5,2) check (quota_default between 0 and 100),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (space_id, user_id)
);

create table public.space_invites (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  email       text not null,
  ruolo       member_role not null default 'member',
  token       text not null unique default encode(gen_random_bytes(24), 'hex'),
  invited_by  uuid not null references auth.users (id),
  expires_at  timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  accepted_by uuid references auth.users (id),
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Conti
-- ---------------------------------------------------------------------------
create table public.accounts (
  id                    uuid primary key default gen_random_uuid(),
  space_id              uuid not null references public.spaces (id) on delete cascade,
  nome                  text not null,
  tipo                  account_kind not null,
  istituto              text,                    -- es. 'Revolut'
  iban_cifrato          text,                    -- cifrato lato client
  valuta                char(3) not null default 'EUR',
  saldo_iniziale_cent   bigint not null default 0,
  data_saldo_iniziale   date not null default current_date,
  conto_padre_id        uuid references public.accounts (id),  -- salvadanaio -> conto principale
  colore                text,
  icona                 text,
  ordine                integer not null default 0,
  archiviato            boolean not null default false,
  created_by            uuid references auth.users (id),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  deleted_at            timestamptz
);

-- ---------------------------------------------------------------------------
-- Categorie (space_id null = categoria di sistema, uguale per tutti)
-- ---------------------------------------------------------------------------
create table public.categories (
  id               uuid primary key default gen_random_uuid(),
  space_id         uuid references public.spaces (id) on delete cascade,
  parent_id        uuid references public.categories (id),
  chiave           text,                          -- es. 'spesa.casa.utenze.gas' (solo sistema)
  livello          smallint not null check (livello between 1 and 3),
  tipo             category_kind not null,
  nome             text not null,
  natura           category_nature,
  necessita        category_need,
  conta_come_spesa boolean not null default true,
  rif_730          text,
  icona            text,
  colore           text,
  ordine           integer not null default 0,
  nascosta         boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  unique (chiave)
);

-- Categorie di sistema nascoste da uno spazio specifico
create table public.category_overrides (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  category_id uuid not null references public.categories (id) on delete cascade,
  nascosta    boolean not null default false,
  nome        text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (space_id, category_id)
);

-- ---------------------------------------------------------------------------
-- Esercenti / beneficiari
-- ---------------------------------------------------------------------------
create table public.payees (
  id                     uuid primary key default gen_random_uuid(),
  space_id               uuid not null references public.spaces (id) on delete cascade,
  nome                   text not null,
  alias                  text[] not null default '{}',
  categoria_predefinita  uuid references public.categories (id),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  deleted_at             timestamptz
);

-- ---------------------------------------------------------------------------
-- Ricorrenze (abbonamenti, bollette, affitto, bollo, ...)
-- ---------------------------------------------------------------------------
create table public.recurrences (
  id                uuid primary key default gen_random_uuid(),
  space_id          uuid not null references public.spaces (id) on delete cascade,
  tipo              recurrence_kind not null,
  nome              text not null,
  account_id        uuid references public.accounts (id),
  category_id       uuid references public.categories (id),
  payee_id          uuid references public.payees (id),
  importo_cent      bigint not null,               -- negativo = uscita
  importo_stimato   boolean not null default false,
  rrule             text not null,                 -- RFC 5545, es. 'FREQ=MONTHLY;BYMONTHDAY=5'
  data_inizio       date not null,
  data_fine         date,
  prossima_data     date,
  giorni_preavviso  smallint[] not null default '{7,1}',
  fornitore         text,
  numero_contratto  text,
  soglia_variazione numeric(5,2) default 20,       -- % oltre cui segnalare un aumento
  attiva            boolean not null default true,
  note              text,
  created_by        uuid references auth.users (id),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted_at        timestamptz
);

create table public.bill_readings (
  id               uuid primary key default gen_random_uuid(),
  space_id         uuid not null references public.spaces (id) on delete cascade,
  recurrence_id    uuid not null references public.recurrences (id) on delete cascade,
  data             date not null,
  lettura          numeric(14,3),
  unita            text check (unita in ('kWh', 'Smc', 'm3')),
  consumo          numeric(14,3),
  costo_unitario_millesimi bigint,                 -- millesimi di euro per unita'
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz
);

-- ---------------------------------------------------------------------------
-- Movimenti
-- ---------------------------------------------------------------------------
create table public.transactions (
  id                uuid primary key default gen_random_uuid(),
  space_id          uuid not null references public.spaces (id) on delete cascade,
  account_id        uuid not null references public.accounts (id),
  tipo              transaction_kind not null,
  stato             transaction_state not null default 'registrato',
  data              date not null,
  data_valuta       date,
  importo_cent      bigint not null,               -- con segno: negativo = esce dal conto
  valuta            char(3) not null default 'EUR',
  importo_eur_cent  bigint not null,               -- controvalore in euro
  descrizione       text,
  payee_id          uuid references public.payees (id),
  note              text,
  pagato_da         uuid references auth.users (id),   -- chi ha fatto la spesa (conto cointestato)
  carta             text,                          -- es. 'carta fisica Marco', 'virtuale'
  recurrence_id     uuid references public.recurrences (id),
  giroconto_id      uuid,                          -- stesso valore sulle due gambe di un giroconto
  rimborso_di       uuid references public.transactions (id),
  import_hash       text,                          -- impronta per evitare doppioni negli import
  import_batch_id   uuid,
  created_by        uuid references auth.users (id),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted_at        timestamptz,
  check (importo_cent <> 0)
);

create unique index transactions_import_hash_uq
  on public.transactions (account_id, import_hash)
  where import_hash is not null and deleted_at is null;

create table public.transaction_splits (
  id             uuid primary key default gen_random_uuid(),
  space_id       uuid not null references public.spaces (id) on delete cascade,
  transaction_id uuid not null references public.transactions (id) on delete cascade,
  category_id    uuid not null references public.categories (id),
  importo_cent   bigint not null,                  -- stesso segno del movimento
  note           text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz
);

create table public.tags (
  id         uuid primary key default gen_random_uuid(),
  space_id   uuid not null references public.spaces (id) on delete cascade,
  nome       text not null,
  colore     text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.transaction_tags (
  id             uuid primary key default gen_random_uuid(),
  space_id       uuid not null references public.spaces (id) on delete cascade,
  transaction_id uuid not null references public.transactions (id) on delete cascade,
  tag_id         uuid not null references public.tags (id) on delete cascade,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (transaction_id, tag_id)
);

create table public.attachments (
  id              uuid primary key default gen_random_uuid(),
  space_id        uuid not null references public.spaces (id) on delete cascade,
  transaction_id  uuid not null references public.transactions (id) on delete cascade,
  percorso        text not null,                   -- percorso nello storage
  mime            text,
  dimensione_byte bigint,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);

create table public.import_batches (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  account_id  uuid not null references public.accounts (id),
  formato     text not null,                       -- 'revolut_csv', 'csv_generico'
  nome_file   text,
  righe_lette integer not null default 0,
  importati   integer not null default 0,
  duplicati   integer not null default 0,
  scartati    integer not null default 0,
  created_by  uuid references auth.users (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Regole di categorizzazione automatica
-- ---------------------------------------------------------------------------
create table public.rules (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  nome        text not null,
  condizioni  jsonb not null,    -- es. {"descrizione_contiene": ["ENEL"], "importo_min": null}
  azioni      jsonb not null,    -- es. {"category_id": "...", "payee_id": "...", "tag_ids": []}
  priorita    integer not null default 100,
  attiva      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

-- ---------------------------------------------------------------------------
-- Budget
-- ---------------------------------------------------------------------------
create table public.budgets (
  id          uuid primary key default gen_random_uuid(),
  space_id    uuid not null references public.spaces (id) on delete cascade,
  nome        text not null,
  modello     text not null default 'categorie' check (modello in ('categorie', 'buste', '50_30_20')),
  valido_dal  date not null,
  valido_al   date,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create table public.budget_lines (
  id           uuid primary key default gen_random_uuid(),
  space_id     uuid not null references public.spaces (id) on delete cascade,
  budget_id    uuid not null references public.budgets (id) on delete cascade,
  category_id  uuid not null references public.categories (id),
  importo_cent bigint not null check (importo_cent >= 0),   -- limite mensile
  riporto      boolean not null default false,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz,
  unique (budget_id, category_id)
);

-- ---------------------------------------------------------------------------
-- Obiettivi di risparmio
-- ---------------------------------------------------------------------------
create table public.goals (
  id                  uuid primary key default gen_random_uuid(),
  space_id            uuid not null references public.spaces (id) on delete cascade,
  nome                text not null,
  importo_obiettivo_cent bigint not null check (importo_obiettivo_cent > 0),
  scadenza            date,
  account_id          uuid references public.accounts (id),   -- es. salvadanaio Revolut
  priorita            smallint not null default 3 check (priorita between 1 and 5),
  regola_quote        jsonb not null default '{"tipo": "uguale"}',  -- uguale | percentuale | reddito
  icona               text,
  colore              text,
  completato_il       date,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz
);

create table public.goal_contributions (
  id             uuid primary key default gen_random_uuid(),
  space_id       uuid not null references public.spaces (id) on delete cascade,
  goal_id        uuid not null references public.goals (id) on delete cascade,
  user_id        uuid references auth.users (id),
  transaction_id uuid references public.transactions (id),
  importo_cent   bigint not null,
  data           date not null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz
);

-- ---------------------------------------------------------------------------
-- Consigli, cambi, storico modifiche
-- ---------------------------------------------------------------------------
create table public.insights (
  id         uuid primary key default gen_random_uuid(),
  space_id   uuid not null references public.spaces (id) on delete cascade,
  tipo       text not null,          -- es. 'fondo_emergenza', 'categoria_in_crescita'
  periodo    date not null,          -- primo giorno del mese di riferimento
  dati       jsonb not null,
  stato      insight_state not null default 'nuovo',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.exchange_rates (
  data      date not null,
  valuta    char(3) not null,
  tasso_eur numeric(18,8) not null,  -- unita' di valuta per 1 EUR (convenzione BCE)
  primary key (data, valuta)
);

create table public.audit_log (
  id         bigint generated always as identity primary key,
  space_id   uuid not null references public.spaces (id) on delete cascade,
  user_id    uuid,
  tabella    text not null,
  record_id  uuid not null,
  azione     text not null check (azione in ('insert', 'update', 'delete')),
  prima      jsonb,
  dopo       jsonb,
  creato_il  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Indici per grafici e sincronizzazione
-- ---------------------------------------------------------------------------
create index on public.space_members (user_id);
create index on public.accounts (space_id);
create index on public.categories (space_id);
create index on public.categories (parent_id);
create index on public.transactions (space_id, data);
create index on public.transactions (account_id, data);
create index on public.transactions (giroconto_id) where giroconto_id is not null;
create index on public.transaction_splits (transaction_id);
create index on public.transaction_splits (space_id, category_id);
create index on public.recurrences (space_id, prossima_data);
create index on public.goal_contributions (goal_id);
create index on public.audit_log (space_id, creato_il desc);

-- ---------------------------------------------------------------------------
-- updated_at automatico
-- ---------------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','spaces','space_members','accounts','categories','category_overrides','payees',
    'recurrences','bill_readings','transactions','transaction_splits','tags','transaction_tags',
    'attachments','import_batches','rules','budgets','budget_lines','goals','goal_contributions','insights'
  ] loop
    execute format('create trigger tocca_updated_at before update on public.%I
                    for each row execute function public.tocca_updated_at()', t);
  end loop;
end $$;
