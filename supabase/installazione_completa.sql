-- Generato da strumenti/genera_installazione.py: non modificare a mano.
-- Da eseguire UNA volta su un progetto Supabase vuoto (SQL Editor).
begin;

-- ===== supabase/migrations/20261207000001_schema.sql =====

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


-- ===== supabase/migrations/20261207000002_permessi.sql =====

-- =============================================================================
-- Permessi (Row Level Security), creazione automatica dello spazio personale,
-- inviti negli spazi condivisi, coerenza tra spazi, storico modifiche.
-- =============================================================================

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- Funzioni di appartenenza (security definer: leggono space_members senza RLS)
-- ---------------------------------------------------------------------------
create or replace function private.ruolo_in(p_space uuid) returns member_role
language sql stable security definer set search_path = '' as $$
  select m.ruolo from public.space_members m
  where m.space_id = p_space and m.user_id = auth.uid()
$$;

create or replace function private.is_member(p_space uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.ruolo_in(p_space) is not null
$$;

create or replace function private.can_write(p_space uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.ruolo_in(p_space) in ('owner', 'member'), false)
$$;

create or replace function private.is_owner(p_space uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.ruolo_in(p_space) = 'owner', false)
$$;

grant usage on schema private to authenticated;
grant execute on all functions in schema private to authenticated;

-- ---------------------------------------------------------------------------
-- Nuovo utente -> profilo + spazio personale
-- ---------------------------------------------------------------------------
create or replace function private.nuovo_utente() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, email, nome)
  values (new.id, new.email, coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)));

  insert into public.spaces (nome, tipo, owner_id)
  values ('Personale', 'personale', new.id);
  return new;
end $$;

create trigger nuovo_utente after insert on auth.users
  for each row execute function private.nuovo_utente();

-- Nuovo spazio -> il creatore diventa owner
create or replace function private.nuovo_spazio() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.space_members (space_id, user_id, ruolo)
  values (new.id, new.owner_id, 'owner')
  on conflict (space_id, user_id) do nothing;
  return new;
end $$;

create trigger nuovo_spazio after insert on public.spaces
  for each row execute function private.nuovo_spazio();

-- ---------------------------------------------------------------------------
-- Inviti: l'invitato accetta con il token ricevuto
-- ---------------------------------------------------------------------------
create or replace function public.accetta_invito(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  inv public.space_invites;
  email_utente text := lower(auth.jwt() ->> 'email');
begin
  if auth.uid() is null then
    raise exception 'Accesso richiesto';
  end if;

  select * into inv from public.space_invites where token = p_token for update;
  if not found then
    raise exception 'Invito non valido';
  end if;
  if inv.accepted_at is not null then
    raise exception 'Invito gia'' utilizzato';
  end if;
  if inv.expires_at < now() then
    raise exception 'Invito scaduto';
  end if;
  if lower(inv.email) <> email_utente then
    raise exception 'Questo invito e'' per un altro indirizzo email';
  end if;

  insert into public.space_members (space_id, user_id, ruolo)
  values (inv.space_id, auth.uid(), inv.ruolo)
  on conflict (space_id, user_id) do update set ruolo = excluded.ruolo;

  update public.space_invites
     set accepted_at = now(), accepted_by = auth.uid()
   where id = inv.id;

  return inv.space_id;
end $$;

grant execute on function public.accetta_invito(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Coerenza: un record non puo' puntare a dati di un altro spazio
-- (controllo su una riga alla volta, compatibile con la sincronizzazione)
-- ---------------------------------------------------------------------------
create or replace function private.verifica_stesso_spazio() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  altro uuid;
begin
  if tg_table_name = 'transactions' then
    select space_id into altro from public.accounts where id = new.account_id;
    if altro is distinct from new.space_id then
      raise exception 'Il conto appartiene a un altro spazio';
    end if;
  elsif tg_table_name in ('transaction_splits', 'transaction_tags', 'attachments') then
    select space_id into altro from public.transactions where id = new.transaction_id;
    if altro is distinct from new.space_id then
      raise exception 'Il movimento appartiene a un altro spazio';
    end if;
  elsif tg_table_name = 'goal_contributions' then
    select space_id into altro from public.goals where id = new.goal_id;
    if altro is distinct from new.space_id then
      raise exception 'L''obiettivo appartiene a un altro spazio';
    end if;
  elsif tg_table_name = 'budget_lines' then
    select space_id into altro from public.budgets where id = new.budget_id;
    if altro is distinct from new.space_id then
      raise exception 'Il budget appartiene a un altro spazio';
    end if;
  end if;

  -- categoria: deve essere di sistema o dello stesso spazio
  if tg_table_name in ('transaction_splits', 'budget_lines') then
    select space_id into altro from public.categories where id = new.category_id;
    if altro is not null and altro <> new.space_id then
      raise exception 'La categoria appartiene a un altro spazio';
    end if;
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['transactions','transaction_splits','transaction_tags','attachments',
                           'goal_contributions','budget_lines'] loop
    execute format('create trigger verifica_stesso_spazio before insert or update on public.%I
                    for each row execute function private.verifica_stesso_spazio()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Storico modifiche negli spazi condivisi
-- ---------------------------------------------------------------------------
create or replace function private.registra_modifica() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  riga_space uuid := coalesce(new.space_id, old.space_id);
begin
  if exists (select 1 from public.spaces s where s.id = riga_space and s.tipo = 'condiviso') then
    insert into public.audit_log (space_id, user_id, tabella, record_id, azione, prima, dopo)
    values (riga_space, auth.uid(), tg_table_name, coalesce(new.id, old.id), lower(tg_op),
            case when tg_op <> 'INSERT' then to_jsonb(old) end,
            case when tg_op <> 'DELETE' then to_jsonb(new) end);
  end if;
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array['accounts','transactions','transaction_splits','recurrences',
                           'goals','goal_contributions','budget_lines'] loop
    execute format('create trigger registra_modifica after insert or update or delete on public.%I
                    for each row execute function private.registra_modifica()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

-- Profili: vedo il mio e quelli di chi condivide uno spazio con me
alter table public.profiles enable row level security;
create policy profili_lettura on public.profiles for select to authenticated
  using (id = auth.uid() or exists (
    select 1 from public.space_members a
    join public.space_members b on a.space_id = b.space_id
    where a.user_id = auth.uid() and b.user_id = profiles.id));
create policy profili_modifica on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Spazi
alter table public.spaces enable row level security;
create policy spazi_lettura on public.spaces for select to authenticated
  using (owner_id = auth.uid() or private.is_member(id));
create policy spazi_creazione on public.spaces for insert to authenticated
  with check (owner_id = auth.uid() and tipo = 'condiviso');
create policy spazi_modifica on public.spaces for update to authenticated
  using (private.is_owner(id)) with check (private.is_owner(id));
create policy spazi_eliminazione on public.spaces for delete to authenticated
  using (private.is_owner(id) and tipo = 'condiviso');

-- Membri
alter table public.space_members enable row level security;
create policy membri_lettura on public.space_members for select to authenticated
  using (private.is_member(space_id));
create policy membri_aggiunta on public.space_members for insert to authenticated
  with check (private.is_owner(space_id));
create policy membri_modifica on public.space_members for update to authenticated
  using (private.is_owner(space_id)) with check (private.is_owner(space_id));
create policy membri_uscita on public.space_members for delete to authenticated
  using (private.is_owner(space_id) or user_id = auth.uid());

-- Inviti (solo gli owner dello spazio)
alter table public.space_invites enable row level security;
create policy inviti_lettura on public.space_invites for select to authenticated
  using (private.is_owner(space_id));
create policy inviti_creazione on public.space_invites for insert to authenticated
  with check (private.is_owner(space_id) and invited_by = auth.uid());
create policy inviti_eliminazione on public.space_invites for delete to authenticated
  using (private.is_owner(space_id));

-- Categorie: quelle di sistema sono leggibili da tutti, non modificabili
alter table public.categories enable row level security;
create policy categorie_lettura on public.categories for select to authenticated
  using (space_id is null or private.is_member(space_id));
create policy categorie_creazione on public.categories for insert to authenticated
  with check (space_id is not null and private.can_write(space_id));
create policy categorie_modifica on public.categories for update to authenticated
  using (space_id is not null and private.can_write(space_id))
  with check (space_id is not null and private.can_write(space_id));
create policy categorie_eliminazione on public.categories for delete to authenticated
  using (space_id is not null and private.can_write(space_id));

-- Tutte le tabelle di dati con space_id: leggono i membri, scrivono owner e member
do $$
declare t text;
begin
  foreach t in array array[
    'accounts','category_overrides','payees','recurrences','bill_readings','transactions',
    'transaction_splits','tags','transaction_tags','attachments','import_batches','rules',
    'budgets','budget_lines','goals','goal_contributions','insights'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy lettura on public.%I for select to authenticated
                    using (private.is_member(space_id))', t);
    execute format('create policy creazione on public.%I for insert to authenticated
                    with check (private.can_write(space_id))', t);
    execute format('create policy modifica on public.%I for update to authenticated
                    using (private.can_write(space_id)) with check (private.can_write(space_id))', t);
    execute format('create policy eliminazione on public.%I for delete to authenticated
                    using (private.can_write(space_id))', t);
  end loop;
end $$;

-- Cambi valuta: sola lettura per tutti gli utenti autenticati
alter table public.exchange_rates enable row level security;
create policy cambi_lettura on public.exchange_rates for select to authenticated using (true);

-- Storico: lettura per i membri, scrittura solo dal trigger
alter table public.audit_log enable row level security;
create policy storico_lettura on public.audit_log for select to authenticated
  using (private.is_member(space_id));


-- ===== supabase/migrations/20261207000003_viste.sql =====

-- =============================================================================
-- Viste per saldi, grafici e controlli.
-- security_invoker = true: ogni vista rispetta i permessi di chi la interroga.
-- Le stesse query esistono anche lato app sul database locale (offline).
-- =============================================================================

-- Categorie con la macro-categoria di appartenenza (livello 1)
create view public.v_categorie_albero with (security_invoker = true) as
select c.id,
       c.space_id,
       c.tipo,
       c.livello,
       c.nome,
       c.conta_come_spesa,
       coalesce(nonno.id, padre.id, c.id)       as macro_id,
       coalesce(nonno.nome, padre.nome, c.nome) as macro_nome,
       case c.livello when 3 then padre.id when 2 then c.id end     as categoria_id,
       case c.livello when 3 then padre.nome when 2 then c.nome end as categoria_nome
from public.categories c
left join public.categories padre on padre.id = c.parent_id
left join public.categories nonno on nonno.id = padre.parent_id
where c.deleted_at is null;

-- Saldo di ogni conto: saldo iniziale + movimenti registrati dalla data del saldo iniziale
create view public.v_saldi_conti with (security_invoker = true) as
select a.id   as account_id,
       a.space_id,
       a.nome,
       a.tipo,
       a.valuta,
       a.saldo_iniziale_cent
         + coalesce(sum(t.importo_cent) filter (
             where t.stato = 'registrato' and t.deleted_at is null and t.data >= a.data_saldo_iniziale), 0)
         as saldo_cent,
       coalesce(sum(t.importo_cent) filter (
             where t.stato = 'pianificato' and t.deleted_at is null), 0)
         as pianificato_cent
from public.accounts a
left join public.transactions t on t.account_id = a.id
where a.deleted_at is null
group by a.id;

-- Righe di categoria pronte per i grafici (in euro, con segno del movimento)
create view public.v_righe_categoria with (security_invoker = true) as
select s.id                                   as split_id,
       t.id                                   as transaction_id,
       t.space_id,
       t.account_id,
       t.data,
       date_trunc('month', t.data)::date      as mese,
       t.tipo                                 as tipo_movimento,
       t.pagato_da,
       ca.tipo                                as tipo_categoria,
       ca.conta_come_spesa,
       ca.macro_id,
       ca.macro_nome,
       ca.categoria_id,
       ca.categoria_nome,
       s.category_id                          as sottocategoria_id,
       ca.nome                                as sottocategoria_nome,
       case when t.importo_cent = t.importo_eur_cent then s.importo_cent
            else round(s.importo_cent::numeric * t.importo_eur_cent / t.importo_cent)::bigint
       end                                    as importo_eur_cent
from public.transaction_splits s
join public.transactions t        on t.id = s.transaction_id
join public.v_categorie_albero ca on ca.id = s.category_id
where s.deleted_at is null
  and t.deleted_at is null
  and t.stato = 'registrato'
  and t.tipo <> 'giroconto';

-- Totali mensili per categoria (spesa netta positiva, entrata positiva)
create view public.v_totali_mensili_categoria with (security_invoker = true) as
select space_id,
       mese,
       tipo_categoria,
       macro_id,
       macro_nome,
       categoria_id,
       categoria_nome,
       sottocategoria_id,
       sottocategoria_nome,
       case when tipo_categoria = 'spesa' then -sum(importo_eur_cent)
            else sum(importo_eur_cent) end as totale_cent,
       count(*)                            as movimenti
from public.v_righe_categoria
where conta_come_spesa
group by space_id, mese, tipo_categoria, macro_id, macro_nome,
         categoria_id, categoria_nome, sottocategoria_id, sottocategoria_nome;

-- Entrate, uscite e risparmio per mese
create view public.v_flusso_mensile with (security_invoker = true) as
select space_id,
       mese,
       coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'entrata'), 0)  as entrate_cent,
       coalesce(-sum(importo_eur_cent) filter (where tipo_categoria = 'spesa'), 0)   as uscite_cent,
       coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'entrata'), 0)
         + coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'spesa'), 0) as risparmio_netto_cent
from public.v_righe_categoria
where conta_come_spesa
group by space_id, mese;

-- Controllo: movimenti senza categoria o con split che non tornano al centesimo
create view public.v_controllo_split with (security_invoker = true) as
select t.id as transaction_id,
       t.space_id,
       t.data,
       t.descrizione,
       t.importo_cent,
       coalesce(sum(s.importo_cent), 0) as somma_split_cent,
       count(s.id)                      as righe
from public.transactions t
left join public.transaction_splits s on s.transaction_id = t.id and s.deleted_at is null
where t.deleted_at is null and t.tipo <> 'giroconto'
group by t.id
having count(s.id) = 0 or coalesce(sum(s.importo_cent), 0) <> t.importo_cent;

-- Prossime scadenze (60 giorni)
create view public.v_prossime_scadenze with (security_invoker = true) as
select r.id as recurrence_id,
       r.space_id,
       r.tipo,
       r.nome,
       r.prossima_data,
       r.importo_cent,
       r.importo_stimato,
       r.giorni_preavviso,
       r.prossima_data - current_date as giorni_mancanti
from public.recurrences r
where r.deleted_at is null
  and r.attiva
  and r.prossima_data between current_date and current_date + 60;

-- Avanzamento obiettivi con contributi per persona
create view public.v_obiettivi with (security_invoker = true) as
select g.id as goal_id,
       g.space_id,
       g.nome,
       g.importo_obiettivo_cent,
       g.scadenza,
       coalesce((select sum(gc.importo_cent) from public.goal_contributions gc
                 where gc.goal_id = g.id and gc.deleted_at is null), 0) as versato_cent,
       coalesce((select jsonb_object_agg(x.user_id, x.tot)
                 from (select gc.user_id, sum(gc.importo_cent) as tot
                       from public.goal_contributions gc
                       where gc.goal_id = g.id and gc.deleted_at is null and gc.user_id is not null
                       group by gc.user_id) x), '{}'::jsonb) as versato_per_persona
from public.goals g
where g.deleted_at is null;


-- ===== supabase/migrations/20261207000004_powersync.sql =====

-- =============================================================================
-- Pubblicazione per PowerSync (replica logica verso i dispositivi).
-- Nel progetto Supabase va creato anche l'utente di replica indicato nella
-- guida PowerSync; qui solo la pubblicazione delle tabelle da sincronizzare.
-- =============================================================================
create publication powersync for table
  public.profiles, public.spaces, public.space_members,
  public.accounts, public.categories, public.category_overrides, public.payees,
  public.recurrences, public.bill_readings,
  public.transactions, public.transaction_splits, public.tags, public.transaction_tags,
  public.attachments, public.import_batches, public.rules,
  public.budgets, public.budget_lines, public.goals, public.goal_contributions,
  public.insights, public.exchange_rates;


-- ===== supabase/migrations/20261207000005_permessi_api.sql =====

-- =============================================================================
-- Permessi espliciti per l'API (utenti autenticati). Gli utenti anonimi non
-- hanno accesso a nessuna tabella. Le righe visibili restano decise dalla RLS.
-- =============================================================================
revoke all on all tables in schema public from anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.exchange_rates to authenticated;
revoke insert, update, delete on public.exchange_rates from authenticated;
revoke insert, update, delete on public.audit_log from authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.accetta_invito(text) to authenticated;


-- ===== supabase/migrations/20261208000006_replica_powersync.sql =====

-- =============================================================================
-- PowerSync: le cancellazioni devono portare la riga intera nel WAL.
-- =============================================================================
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','spaces','space_members','accounts','categories','category_overrides','payees',
    'recurrences','bill_readings','transactions','transaction_splits','tags','transaction_tags',
    'attachments','import_batches','rules','budgets','budget_lines','goals','goal_contributions',
    'insights'
  ] loop
    execute format('alter table public.%I replica identity full', t);
  end loop;
end $$;


-- ===== supabase/migrations/20261208000007_banca.sql =====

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


-- ===== supabase/migrations/20261208000008_coppia.sql =====

-- =============================================================================
-- Divisione delle spese di coppia.
-- - space_members.nome_banca: come compare la persona nei bonifici sul conto
--   comune (es. 'MARIO ROSSI'), per riconoscere versamenti e prelievi.
-- - split_entries: voci registrate a mano nello spazio di coppia: spese di
--   coppia pagate con un conto personale, spese personali pagate col conto
--   comune, pareggi tra le due persone.
-- =============================================================================
alter table public.space_members add column if not exists nome_banca text;

create table public.split_entries (
  id             uuid primary key default gen_random_uuid(),
  space_id       uuid not null references public.spaces (id) on delete cascade,
  tipo           text not null check (tipo in ('spesa_condivisa', 'spesa_personale', 'pareggio')),
  user_id        uuid not null references auth.users (id),  -- chi ha pagato, o di chi e' la spesa personale
  verso_user_id  uuid references auth.users (id),           -- pareggio: chi riceve
  importo_cent   bigint not null check (importo_cent > 0),
  data           date not null,
  descrizione    text,
  transaction_id uuid references public.transactions (id) on delete set null,  -- movimento di partenza
  created_by     uuid references auth.users (id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  check (tipo <> 'pareggio' or (verso_user_id is not null and verso_user_id <> user_id))
);
create index split_entries_spazio on public.split_entries (space_id);

-- Le persone devono essere membri dello spazio; il movimento di partenza deve
-- essere in uno spazio di chi scrive (anche il suo personale).
create or replace function private.verifica_voce_coppia() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.space_members where space_id = new.space_id and user_id = new.user_id) then
    raise exception 'La persona non fa parte dello spazio';
  end if;
  if new.verso_user_id is not null and not exists (
      select 1 from public.space_members where space_id = new.space_id and user_id = new.verso_user_id) then
    raise exception 'La persona non fa parte dello spazio';
  end if;
  if new.transaction_id is not null and auth.uid() is not null and not exists (
      select 1 from public.transactions t join public.space_members m on m.space_id = t.space_id
      where t.id = new.transaction_id and m.user_id = auth.uid()) then
    raise exception 'Il movimento non e'' tuo';
  end if;
  return new;
end $$;

create trigger verifica_voce_coppia before insert or update on public.split_entries
  for each row execute function private.verifica_voce_coppia();
create trigger tocca_updated_at before update on public.split_entries
  for each row execute function public.tocca_updated_at();
create trigger registra_modifica after insert or update or delete on public.split_entries
  for each row execute function private.registra_modifica();

alter table public.split_entries enable row level security;
create policy lettura on public.split_entries for select to authenticated
  using (private.is_member(space_id));
create policy creazione on public.split_entries for insert to authenticated
  with check (private.can_write(space_id));
create policy modifica on public.split_entries for update to authenticated
  using (private.can_write(space_id)) with check (private.can_write(space_id));
create policy eliminazione on public.split_entries for delete to authenticated
  using (private.can_write(space_id));
grant select, insert, update, delete on public.split_entries to authenticated;

-- Sincronizzazione con PowerSync
alter table public.split_entries replica identity full;
alter publication powersync add table public.split_entries;


-- ===== supabase/migrations/20261208000009_scontrini.sql =====

-- =============================================================================
-- Scontrini: foto e PDF nel bucket privato "scontrini" di Supabase Storage.
-- Ogni file sta in {space_id}/{transaction_id}/{attachment_id}.jpg: lo leggono
-- i membri dello spazio, lo caricano e lo cancellano owner e member.
-- La riga in public.attachments collega il file al movimento e si sincronizza.
-- =============================================================================

-- Spazio di un file, dalla prima cartella del percorso (null se non e' un uuid).
create or replace function private.spazio_del_file(p_nome text) returns uuid
language plpgsql immutable set search_path = '' as $$
begin
  return split_part(p_nome, '/', 1)::uuid;
exception when invalid_text_representation then
  return null;
end $$;

grant execute on function private.spazio_del_file(text) to authenticated;

-- il percorso dell'allegato deve stare nella cartella del suo spazio
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'allegato_nel_suo_spazio') then
    alter table public.attachments add constraint allegato_nel_suo_spazio
      check (private.spazio_del_file(percorso) is not distinct from space_id);
  end if;
end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scontrini', 'scontrini', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists scontrini_lettura on storage.objects;
drop policy if exists scontrini_caricamento on storage.objects;
drop policy if exists scontrini_modifica on storage.objects;
drop policy if exists scontrini_eliminazione on storage.objects;

create policy scontrini_lettura on storage.objects for select to authenticated
  using (bucket_id = 'scontrini' and private.is_member(private.spazio_del_file(name)));
create policy scontrini_caricamento on storage.objects for insert to authenticated
  with check (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));
-- per riprovare un invio interrotto (upsert)
create policy scontrini_modifica on storage.objects for update to authenticated
  using (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)))
  with check (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));
create policy scontrini_eliminazione on storage.objects for delete to authenticated
  using (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));


-- ===== supabase/migrations/20261208000010_permessi_funzione_banca.sql =====

-- =============================================================================
-- Permessi della funzione "banca".
-- La funzione usa la chiave segreta del progetto (ruolo service_role). Nei
-- progetti Supabase recenti le tabelle non danno permessi automatici a questo
-- ruolo, quindi li diamo in modo esplicito e solo dove serve: legge chi fa parte
-- di uno spazio e i conti, legge e scrive i collegamenti con le banche.
-- =============================================================================
grant usage on schema public to service_role;
grant select on public.space_members, public.accounts to service_role;
grant select, insert, update on public.bank_connections to service_role;


-- ===== supabase/migrations/20261209000011_amici.sql =====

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


-- ===== supabase/migrations/20261209000012_garanzie_viaggi.sql =====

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


-- ===== supabase/migrations/20261210000013_elimina_account_permessi.sql =====

-- =============================================================================
-- 1. Permessi della funzione "elimina-account" (cancellazione dell'account
--    dall'app, richiesta da Google Play). La funzione usa la chiave segreta del
--    progetto (ruolo service_role): deve poter cancellare o passare ad altri gli
--    spazi dell'utente, azzerare i riferimenti a lui nei dati che restano,
--    cancellare i suoi inviti. L'utente viene tolto da Auth con l'API admin.
-- 2. Ricontrollo delle regole di accesso prima di aprire le registrazioni:
--    nessuno puo' piu' aggiungere direttamente una persona a uno spazio
--    (space_members): si entra solo accettando un invito (accetta_invito) o
--    creando lo spazio. L'app non ha mai usato quell'inserimento diretto.
-- =============================================================================
grant usage on schema public to service_role;
grant select, update, delete on public.spaces to service_role;
grant select, update on public.space_members to service_role;
grant select, update, delete on public.space_invites to service_role;
grant select, update on public.accounts, public.recurrences, public.transactions, public.import_batches,
             public.split_entries, public.goal_contributions to service_role;
do $$
declare t text;
begin
  -- tabelle della fase 4: ci sono solo se e' stato eseguito 2026-12-09_fase4.sql
  foreach t in array array['friend_loans', 'warranties', 'trips'] loop
    if to_regclass('public.' || t) is not null then
      execute format('grant select, update on public.%I to service_role', t);
    end if;
  end loop;
end $$;

drop policy if exists membri_aggiunta on public.space_members;


-- ===== supabase/migrations/20261211000014_segnalazioni.sql =====

-- Segnalazioni di problemi inviate dall'app (Profilo > Segnala un problema).
-- Le legge chi sviluppa l'app dal Table Editor di Supabase; l'utente vede
-- solo le sue. L'id arriva dall'app, cosi' un invio ripetuto non crea doppioni.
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


-- ===== supabase/migrations/20261211000015_split_entries_cancellazione.sql =====

-- =============================================================================
-- Cancellazione dell'account con spese condivise: le righe di split_entries che
-- puntano all'utente (chi ha pagato, chi riceve un pareggio) seguono l'utente
-- quando la sua riga in auth.users viene tolta. Prima i due vincoli non avevano
-- "on delete" e la funzione elimina-account si fermava a meta': spazio personale
-- gia' cancellato, utente ancora in Auth. La funzione puo' anche cancellarle da se'.
-- =============================================================================
do $$
declare c record;
begin
  for c in
    select distinct con.conname
    from pg_constraint con
    join pg_attribute a on a.attrelid = con.conrelid and a.attnum = any (con.conkey)
    where con.conrelid = 'public.split_entries'::regclass and con.contype = 'f'
      and a.attname in ('user_id', 'verso_user_id')
  loop
    execute format('alter table public.split_entries drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.split_entries
  add constraint split_entries_user_id_fkey
    foreign key (user_id) references auth.users (id) on delete cascade,
  add constraint split_entries_verso_user_id_fkey
    foreign key (verso_user_id) references auth.users (id) on delete cascade;
grant delete on public.split_entries to service_role;


-- ===== supabase/migrations/20261212000016_banca_chiave_propria.sql =====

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


-- ===== supabase/migrations/20261214000017_elimina_account_atomica.sql =====

-- =============================================================================
-- Cancellazione dell'account in un'unica transazione.
--
-- Prima la funzione Edge "elimina-account" faceva una quindicina di chiamate
-- separate: se si fermava a meta' (rete, timeout) restavano dati parziali.
-- Ora i passi sul database stanno in una sola funzione SQL: o vanno tutti o
-- nessuno. La funzione Edge fa, nell'ordine:
--   1. file_account_da_eliminare(): i percorsi delle foto degli scontrini negli
--      spazi che verranno cancellati, e li toglie dallo Storage;
--   2. elimina_dati_account(): spazi passati o cancellati, riferimenti azzerati,
--      inviti tolti, tutto insieme;
--   3. toglie l'utente da Auth (profilo e appartenenze seguono a cascata).
-- Ogni passo si puo' ripetere: se il 3 fallisce, un nuovo tentativo trova i
-- dati gia' puliti e finisce il lavoro.
-- Le eseguono solo la chiave segreta (service_role), mai gli utenti.
-- =============================================================================

-- Spazi di cui l'utente e' proprietario e che spariscono con lui: personali, o
-- condivisi senza nessun altro dentro. Gli altri passano a un altro membro.
create or replace function private.spazi_da_cancellare(p_utente uuid) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select s.id from public.spaces s
   where s.owner_id = p_utente
     and (s.tipo <> 'condiviso' or not exists (
       select 1 from public.space_members m where m.space_id = s.id and m.user_id <> p_utente))
$$;
revoke all on function private.spazi_da_cancellare(uuid) from public, anon, authenticated;

create or replace function public.file_account_da_eliminare(p_utente uuid) returns setof text
language sql stable security definer set search_path = '' as $$
  select a.percorso from public.attachments a
   where a.space_id in (select private.spazi_da_cancellare(p_utente))
$$;
revoke all on function public.file_account_da_eliminare(uuid) from public, anon, authenticated;
grant execute on function public.file_account_da_eliminare(uuid) to service_role;

create or replace function public.elimina_dati_account(p_utente uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s record;
  nuovo uuid;
  eliminati int := 0;
  passati int := 0;
  t text;
begin
  if p_utente is null then
    raise exception 'Utente mancante';
  end if;

  for s in select id, tipo from public.spaces where owner_id = p_utente for update loop
    -- prima chi e' gia' proprietario, poi il membro entrato per primo
    select m.user_id into nuovo from public.space_members m
     where m.space_id = s.id and m.user_id <> p_utente and s.tipo = 'condiviso'
     order by (m.ruolo = 'owner') desc, m.created_at, m.user_id
     limit 1;
    if nuovo is not null then
      update public.spaces set owner_id = nuovo where id = s.id;
      update public.space_members set ruolo = 'owner' where space_id = s.id and user_id = nuovo;
      passati := passati + 1;
    else
      delete from public.spaces where id = s.id;
      eliminati := eliminati + 1;
    end if;
  end loop;

  -- riferimenti all'utente nei dati che restano (colonne senza "on delete")
  foreach t in array array['accounts', 'recurrences', 'transactions', 'import_batches', 'split_entries',
                           'friend_loans', 'warranties', 'trips'] loop
    if to_regclass('public.' || t) is not null then
      execute format('update public.%I set created_by = null where created_by = $1', t) using p_utente;
    end if;
  end loop;
  update public.transactions set pagato_da = null where pagato_da = p_utente;
  update public.space_invites set accepted_by = null where accepted_by = p_utente;
  update public.goal_contributions set user_id = null where user_id = p_utente;
  delete from public.space_invites where invited_by = p_utente;

  return jsonb_build_object('spazi_eliminati', eliminati, 'spazi_passati', passati);
end $$;
revoke all on function public.elimina_dati_account(uuid) from public, anon, authenticated;
grant execute on function public.elimina_dati_account(uuid) to service_role;


-- ===== supabase/seed/categorie.sql =====

-- Generato da strumenti/genera_seed_categorie.py: non modificare a mano.
-- Versione tassonomia: 3
insert into public.categories (id, space_id, parent_id, chiave, livello, tipo, nome, natura,
  necessita, conta_come_spesa, rif_730, icona, colore, ordine) values
  ('53b77225-cf39-5853-b24a-9de872700980', null, null, 'spesa.casa', 1, 'spesa', 'Casa', null, null, true, null, 'home', '#4C6EF5', 0),
  ('99f43de1-2b55-5af3-8d16-394964b9ac90', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.abitazione', 2, 'spesa', 'Abitazione', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 0),
  ('8a0e7bb9-ce95-502d-87b0-12157a8b5fb2', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.affitto', 3, 'spesa', 'Affitto', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 0),
  ('947f30eb-778d-5d21-b40a-37e697979310', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.rata_mutuo', 3, 'spesa', 'Rata mutuo', 'fissa', 'essenziale', true, 'Interessi passivi mutuo prima casa', null, '#4C6EF5', 1),
  ('832ec307-4ec4-5c26-9f83-9a9f59295b45', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.spese_condominiali', 3, 'spesa', 'Spese condominiali', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 2),
  ('e108b8c6-0565-561a-9e40-a2d98e89ac1f', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.deposito_cauzionale', 3, 'spesa', 'Deposito cauzionale', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 3),
  ('72b422a0-50f2-52df-a1a5-0ce619300959', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.spese_agenzia', 3, 'spesa', 'Spese agenzia', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 4),
  ('65a80519-034b-50d9-8106-8bd4a030fd43', null, '99f43de1-2b55-5af3-8d16-394964b9ac90', 'spesa.casa.abitazione.garage_posto_auto', 3, 'spesa', 'Garage/Posto auto', 'fissa', 'essenziale', true, null, null, '#4C6EF5', 5),
  ('3c5da993-c524-5f67-a0ff-fe3927ef3e0e', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.utenze', 2, 'spesa', 'Utenze', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 1),
  ('5bdfd03c-9c53-5d66-b5a1-d9b2b79617ac', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.energia_elettrica', 3, 'spesa', 'Energia elettrica', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 0),
  ('e0bf321f-c094-5f8d-8766-843eb7d32aed', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.gas', 3, 'spesa', 'Gas', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 1),
  ('eb460046-353a-56b5-b826-5b560141ab8f', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.acqua', 3, 'spesa', 'Acqua', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 2),
  ('7f9c48c2-a9ea-585f-b41a-52b4567f26ae', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.rifiuti_tari', 3, 'spesa', 'Rifiuti (TARI)', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 3),
  ('57dfda66-2217-5b37-a365-6cddb7e711d0', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.teleriscaldamento', 3, 'spesa', 'Teleriscaldamento', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 4),
  ('efb3f082-85bd-51ff-b53b-642b0673e532', null, '3c5da993-c524-5f67-a0ff-fe3927ef3e0e', 'spesa.casa.utenze.riscaldamento_pellet_gasolio_gpl', 3, 'spesa', 'Riscaldamento (pellet, gasolio, GPL)', 'variabile_ricorrente', 'essenziale', true, null, null, '#4C6EF5', 5),
  ('0ba93249-23bb-5498-b52f-5cde04ae26a0', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.telecomunicazioni', 2, 'spesa', 'Telecomunicazioni', 'fissa', 'importante', true, null, null, '#4C6EF5', 2),
  ('227a89f1-0f8c-5bbe-aff5-3a12186527ae', null, '0ba93249-23bb-5498-b52f-5cde04ae26a0', 'spesa.casa.telecomunicazioni.internet_casa', 3, 'spesa', 'Internet casa', 'fissa', 'importante', true, null, null, '#4C6EF5', 0),
  ('18bd666d-7aeb-5f59-9006-111cf495eb52', null, '0ba93249-23bb-5498-b52f-5cde04ae26a0', 'spesa.casa.telecomunicazioni.telefono_fisso', 3, 'spesa', 'Telefono fisso', 'fissa', 'importante', true, null, null, '#4C6EF5', 1),
  ('c2fcdb91-e0a5-5732-9f55-92e94aee5373', null, '0ba93249-23bb-5498-b52f-5cde04ae26a0', 'spesa.casa.telecomunicazioni.telefonia_mobile', 3, 'spesa', 'Telefonia mobile', 'fissa', 'importante', true, null, null, '#4C6EF5', 2),
  ('3313b182-350b-5849-818b-a42fcc9d4d79', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.manutenzione', 2, 'spesa', 'Manutenzione', 'variabile', 'importante', true, null, null, '#4C6EF5', 3),
  ('ef5579a0-0f4f-5188-8005-68e6a2510ebd', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.riparazioni', 3, 'spesa', 'Riparazioni', 'variabile', 'importante', true, null, null, '#4C6EF5', 0),
  ('d574a070-1703-54e9-ab96-83e2e0fad0be', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.idraulico_elettricista', 3, 'spesa', 'Idraulico/Elettricista', 'variabile', 'importante', true, null, null, '#4C6EF5', 1),
  ('6c11ccd9-b808-55f4-beb4-30edae289cba', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.caldaia_revisione', 3, 'spesa', 'Caldaia (revisione)', 'variabile', 'importante', true, null, null, '#4C6EF5', 2),
  ('6f67eb06-8701-5179-987e-c93cba60922d', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.pulizie', 3, 'spesa', 'Pulizie', 'variabile', 'importante', true, null, null, '#4C6EF5', 3),
  ('48aded0d-ed76-54c5-815a-71e2b9657460', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.giardino', 3, 'spesa', 'Giardino', 'variabile', 'importante', true, null, null, '#4C6EF5', 4),
  ('2df8209e-4f23-596e-ba47-67dca7c91ff3', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.ristrutturazione', 3, 'spesa', 'Ristrutturazione', 'variabile', 'importante', true, null, null, '#4C6EF5', 5),
  ('968bec8e-e5f9-570b-aa64-e9dad2191a38', null, '3313b182-350b-5849-818b-a42fcc9d4d79', 'spesa.casa.manutenzione.allarme_e_vigilanza', 3, 'spesa', 'Allarme e vigilanza', 'variabile', 'importante', true, null, null, '#4C6EF5', 6),
  ('3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.arredamento', 2, 'spesa', 'Arredamento', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 4),
  ('1b0e80f3-012d-5be1-8bc2-8668726c04b9', null, '3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', 'spesa.casa.arredamento.mobili', 3, 'spesa', 'Mobili', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 0),
  ('9c520cf4-f778-5d12-b530-d37a8fb416bc', null, '3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', 'spesa.casa.arredamento.elettrodomestici', 3, 'spesa', 'Elettrodomestici', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 1),
  ('fe77e3ed-ac9f-5add-a194-7b442ab0e401', null, '3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', 'spesa.casa.arredamento.biancheria', 3, 'spesa', 'Biancheria', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 2),
  ('cf763279-d33d-5bf6-9e5b-85c20207b221', null, '3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', 'spesa.casa.arredamento.decorazioni', 3, 'spesa', 'Decorazioni', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 3),
  ('e9c558b9-1301-5830-8945-412c1a3714c5', null, '3f1a8daa-207d-5ee8-985b-0dad0ff7de0e', 'spesa.casa.arredamento.utensili_cucina', 3, 'spesa', 'Utensili cucina', 'variabile', 'discrezionale', true, null, null, '#4C6EF5', 4),
  ('6560590a-cad1-5032-a6a0-5b7c7d97b4aa', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.prodotti_casa', 2, 'spesa', 'Prodotti casa', 'variabile', 'essenziale', true, null, null, '#4C6EF5', 5),
  ('3c943865-b17e-565b-87b6-8699a080163d', null, '6560590a-cad1-5032-a6a0-5b7c7d97b4aa', 'spesa.casa.prodotti_casa.detersivi', 3, 'spesa', 'Detersivi', 'variabile', 'essenziale', true, null, null, '#4C6EF5', 0),
  ('a5f7a3a0-48f8-5142-b97a-e6f72dd2f99f', null, '6560590a-cad1-5032-a6a0-5b7c7d97b4aa', 'spesa.casa.prodotti_casa.prodotti_per_la_pulizia', 3, 'spesa', 'Prodotti per la pulizia', 'variabile', 'essenziale', true, null, null, '#4C6EF5', 1),
  ('542ded2b-837d-51d5-85b7-3e228661d6a1', null, '6560590a-cad1-5032-a6a0-5b7c7d97b4aa', 'spesa.casa.prodotti_casa.piccoli_acquisti', 3, 'spesa', 'Piccoli acquisti', 'variabile', 'essenziale', true, null, null, '#4C6EF5', 2),
  ('8e2faef2-6730-541f-95df-269bef7cb67c', null, '53b77225-cf39-5853-b24a-9de872700980', 'spesa.casa.assicurazione_casa', 2, 'spesa', 'Assicurazione casa', 'fissa', 'importante', true, null, null, '#4C6EF5', 6),
  ('099c5827-b4a1-5126-b82e-9d699cc610a1', null, '8e2faef2-6730-541f-95df-269bef7cb67c', 'spesa.casa.assicurazione_casa.incendio_scoppio', 3, 'spesa', 'Incendio/Scoppio', 'fissa', 'importante', true, null, null, '#4C6EF5', 0),
  ('3b58807a-a4d6-55d0-87ba-10b96b409ccf', null, '8e2faef2-6730-541f-95df-269bef7cb67c', 'spesa.casa.assicurazione_casa.multirischi_abitazione', 3, 'spesa', 'Multirischi abitazione', 'fissa', 'importante', true, null, null, '#4C6EF5', 1),
  ('2511c747-879c-5e33-a08c-3a9498a20838', null, '8e2faef2-6730-541f-95df-269bef7cb67c', 'spesa.casa.assicurazione_casa.rc_capofamiglia', 3, 'spesa', 'RC capofamiglia', 'fissa', 'importante', true, null, null, '#4C6EF5', 2),
  ('d7a4d939-90e3-5b25-86da-a300d5658b07', null, '8e2faef2-6730-541f-95df-269bef7cb67c', 'spesa.casa.assicurazione_casa.tutela_legale', 3, 'spesa', 'Tutela legale', 'fissa', 'importante', true, null, null, '#4C6EF5', 3),
  ('b6c6b460-454f-5e9a-aa00-5c05765fc403', null, null, 'spesa.alimentari', 1, 'spesa', 'Alimentari', null, null, true, null, 'shopping_cart', '#40C057', 1),
  ('fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', null, 'b6c6b460-454f-5e9a-aa00-5c05765fc403', 'spesa.alimentari.spesa', 2, 'spesa', 'Spesa', 'variabile', 'essenziale', true, null, null, '#40C057', 0),
  ('8d4b9645-be58-5f5e-a139-83dd5294ee0f', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.supermercato', 3, 'spesa', 'Supermercato', 'variabile', 'essenziale', true, null, null, '#40C057', 0),
  ('3a1ecce0-9002-54af-9a90-55e48c13928c', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.mercato', 3, 'spesa', 'Mercato', 'variabile', 'essenziale', true, null, null, '#40C057', 1),
  ('13b3cc77-d229-54ba-b308-371bf7d4c4e1', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.macelleria', 3, 'spesa', 'Macelleria', 'variabile', 'essenziale', true, null, null, '#40C057', 2),
  ('1153ef57-87a9-5474-b925-4fc658bc5354', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.panetteria', 3, 'spesa', 'Panetteria', 'variabile', 'essenziale', true, null, null, '#40C057', 3),
  ('e11e4ec0-4328-5a65-b7de-30e2fcaacbed', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.pescheria', 3, 'spesa', 'Pescheria', 'variabile', 'essenziale', true, null, null, '#40C057', 4),
  ('959667e6-7fde-57bf-9c0e-54f2e11eb17d', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.frutta_e_verdura', 3, 'spesa', 'Frutta e verdura', 'variabile', 'essenziale', true, null, null, '#40C057', 5),
  ('356ed529-0103-5eaf-9b02-8c252adbd128', null, 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4', 'spesa.alimentari.spesa.spesa_online', 3, 'spesa', 'Spesa online', 'variabile', 'essenziale', true, null, null, '#40C057', 6),
  ('bd7c6e20-b528-5a0a-8bfb-013462f23491', null, 'b6c6b460-454f-5e9a-aa00-5c05765fc403', 'spesa.alimentari.bevande', 2, 'spesa', 'Bevande', 'variabile', 'importante', true, null, null, '#40C057', 1),
  ('bb09a7bd-b592-56ce-9d1c-12133a76bdd5', null, 'bd7c6e20-b528-5a0a-8bfb-013462f23491', 'spesa.alimentari.bevande.acqua', 3, 'spesa', 'Acqua', 'variabile', 'importante', true, null, null, '#40C057', 0),
  ('14318acf-0e94-57ee-89f6-96f4051fe528', null, 'bd7c6e20-b528-5a0a-8bfb-013462f23491', 'spesa.alimentari.bevande.vino_e_alcolici', 3, 'spesa', 'Vino e alcolici', 'variabile', 'importante', true, null, null, '#40C057', 1),
  ('b16df665-9a7d-52e7-92c0-4a87945720cd', null, null, 'spesa.ristorazione', 1, 'spesa', 'Ristorazione', null, null, true, null, 'restaurant', '#FD7E14', 2),
  ('31ecf722-0886-5f14-8dfb-a11be8260e1b', null, 'b16df665-9a7d-52e7-92c0-4a87945720cd', 'spesa.ristorazione.pasti_fuori', 2, 'spesa', 'Pasti fuori', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 0),
  ('81cc1193-f575-5e46-8263-1ccab021da97', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.ristorante', 3, 'spesa', 'Ristorante', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 0),
  ('9922a3d9-8fe1-5a3c-b84d-ebb07e4c61e1', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.pizzeria', 3, 'spesa', 'Pizzeria', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 1),
  ('5b67e82e-4a10-5999-9490-d2218e633e95', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.fast_food', 3, 'spesa', 'Fast food', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 2),
  ('49784d97-ab48-52a7-b0a4-b51cf3861611', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.bar_e_colazioni', 3, 'spesa', 'Bar e colazioni', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 3),
  ('83ebf40a-15cd-5412-a760-fc2098aa3aa5', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.pausa_pranzo', 3, 'spesa', 'Pausa pranzo', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 4),
  ('f2b84d22-f2e3-5a1d-b1bb-d83b32ad57f6', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.aperitivi', 3, 'spesa', 'Aperitivi', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 5),
  ('f41c8233-85ef-592a-83cb-fd5af2fd3392', null, '31ecf722-0886-5f14-8dfb-a11be8260e1b', 'spesa.ristorazione.pasti_fuori.consegna_a_domicilio', 3, 'spesa', 'Consegna a domicilio', 'variabile', 'discrezionale', true, null, null, '#FD7E14', 6),
  ('24b21b32-f624-5d29-ab40-b113fdef0715', null, null, 'spesa.trasporti', 1, 'spesa', 'Trasporti', null, null, true, null, 'directions_car', '#15AABF', 3),
  ('38409c29-657e-5653-8435-0e61e47b81a2', null, '24b21b32-f624-5d29-ab40-b113fdef0715', 'spesa.trasporti.auto', 2, 'spesa', 'Auto', 'variabile', 'importante', true, null, null, '#15AABF', 0),
  ('79656232-5c01-5624-a25b-54eb93a3fa75', null, '38409c29-657e-5653-8435-0e61e47b81a2', 'spesa.trasporti.auto.carburante', 3, 'spesa', 'Carburante', 'variabile', 'importante', true, null, null, '#15AABF', 0),
  ('5695f95e-8a92-5d82-b397-b0d433c185e7', null, '38409c29-657e-5653-8435-0e61e47b81a2', 'spesa.trasporti.auto.ricarica_elettrica', 3, 'spesa', 'Ricarica elettrica', 'variabile', 'importante', true, null, null, '#15AABF', 1),
  ('e829d344-b754-5b61-a96c-acc05ca9c15d', null, '38409c29-657e-5653-8435-0e61e47b81a2', 'spesa.trasporti.auto.rata_auto_leasing', 3, 'spesa', 'Rata auto/Leasing', 'fissa', 'importante', true, null, null, '#15AABF', 2),
  ('3e537b00-173f-53bb-af93-30eb28657577', null, '38409c29-657e-5653-8435-0e61e47b81a2', 'spesa.trasporti.auto.noleggio_lungo_termine', 3, 'spesa', 'Noleggio lungo termine', 'fissa', 'importante', true, null, null, '#15AABF', 3),
  ('b2ccfc1b-df7e-5b8e-973b-545a43d73beb', null, '24b21b32-f624-5d29-ab40-b113fdef0715', 'spesa.trasporti.auto_fisse', 2, 'spesa', 'Auto - spese fisse', 'fissa', 'essenziale', true, null, null, '#15AABF', 1),
  ('c9b07eca-ef4e-5ab5-86e7-129a9a5c8882', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.bollo_auto', 3, 'spesa', 'Bollo auto', 'fissa', 'essenziale', true, null, null, '#15AABF', 0),
  ('b167f3f0-6530-5677-8eca-5cebc3fba855', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.assicurazione_rc_auto', 3, 'spesa', 'Assicurazione RC auto', 'fissa', 'essenziale', true, null, null, '#15AABF', 1),
  ('0c08d74f-330e-56a4-b6a7-f9f68d42cbc0', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.furto_incendio_kasko', 3, 'spesa', 'Furto/Incendio/Kasko', 'fissa', 'importante', true, null, null, '#15AABF', 2),
  ('96219046-5c5e-5577-be40-172435c5dadd', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.revisione', 3, 'spesa', 'Revisione', 'fissa', 'essenziale', true, null, null, '#15AABF', 3),
  ('55d3f9ab-a2d8-53d7-9f93-97dd5f67babd', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.tagliando', 3, 'spesa', 'Tagliando', 'variabile_ricorrente', 'essenziale', true, null, null, '#15AABF', 4),
  ('b959b43c-0c34-505b-ad9e-b99eaff9f584', null, 'b2ccfc1b-df7e-5b8e-973b-545a43d73beb', 'spesa.trasporti.auto_fisse.manutenzione_auto', 3, 'spesa', 'Manutenzione auto', 'variabile', 'essenziale', true, null, null, '#15AABF', 5),
  ('09878373-fbe9-5c1f-bf86-11ccf37e8522', null, '24b21b32-f624-5d29-ab40-b113fdef0715', 'spesa.trasporti.auto_uso', 2, 'spesa', 'Auto - uso', 'variabile', 'importante', true, null, null, '#15AABF', 2),
  ('5f0ea695-58af-50cb-b908-5768ea2ddfa7', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.parcheggio', 3, 'spesa', 'Parcheggio', 'variabile', 'importante', true, null, null, '#15AABF', 0),
  ('a89f79dd-9e20-5781-8a31-4af0158d74a5', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.pedaggi_autostradali', 3, 'spesa', 'Pedaggi autostradali', 'variabile', 'importante', true, null, null, '#15AABF', 1),
  ('e501058c-82d8-54d2-a7fe-561fa1e6d52a', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.telepass', 3, 'spesa', 'Telepass', 'fissa', 'importante', true, null, null, '#15AABF', 2),
  ('c3b734c9-4a88-5301-bea0-49d715e943ba', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.lavaggio', 3, 'spesa', 'Lavaggio', 'variabile', 'discrezionale', true, null, null, '#15AABF', 3),
  ('b99f2b4b-6059-57c1-809d-2ce0ec0ba4e7', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.multe', 3, 'spesa', 'Multe', 'variabile', 'discrezionale', true, null, null, '#15AABF', 4),
  ('e7800a86-7911-5789-9a88-a368e2a07dd8', null, '09878373-fbe9-5c1f-bf86-11ccf37e8522', 'spesa.trasporti.auto_uso.ztl', 3, 'spesa', 'ZTL', 'variabile', 'importante', true, null, null, '#15AABF', 5),
  ('31790ad2-551b-5cc6-881f-7979c03bdba0', null, '24b21b32-f624-5d29-ab40-b113fdef0715', 'spesa.trasporti.mezzi_pubblici', 2, 'spesa', 'Mezzi pubblici', 'variabile', 'essenziale', true, null, null, '#15AABF', 3),
  ('5d1bca9c-db23-5e04-b58e-664b2229f3cc', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.abbonamento_bus_metro', 3, 'spesa', 'Abbonamento bus/metro', 'fissa', 'essenziale', true, 'Abbonamento trasporto pubblico', null, '#15AABF', 0),
  ('9ba0b606-c684-5d94-a889-4fb046b6b5dc', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.biglietti', 3, 'spesa', 'Biglietti', 'variabile', 'essenziale', true, null, null, '#15AABF', 1),
  ('13172f0d-6f3f-51e2-9503-bd6c1526aa83', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.treno', 3, 'spesa', 'Treno', 'variabile', 'essenziale', true, null, null, '#15AABF', 2),
  ('724e6ae7-3461-5e6a-ad05-a53280c3e869', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.sharing_auto_bici_monopattino', 3, 'spesa', 'Sharing (auto, bici, monopattino)', 'variabile', 'essenziale', true, null, null, '#15AABF', 3),
  ('64d5570d-3103-5acc-96c0-b973ae15923e', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.taxi_ncc', 3, 'spesa', 'Taxi/NCC', 'variabile', 'discrezionale', true, null, null, '#15AABF', 4),
  ('fb9985b5-0a36-5dae-b41f-2c6da269e9be', null, '31790ad2-551b-5cc6-881f-7979c03bdba0', 'spesa.trasporti.mezzi_pubblici.abbonamento_treno', 3, 'spesa', 'Abbonamento treno', 'variabile', 'essenziale', true, null, null, '#15AABF', 5),
  ('0630edbb-66c6-5769-b6ce-8a9082c95a20', null, null, 'spesa.salute', 1, 'spesa', 'Salute', null, null, true, null, 'medical_services', '#E03131', 4),
  ('cd995dba-e807-5314-9b77-8e72bfa69d0a', null, '0630edbb-66c6-5769-b6ce-8a9082c95a20', 'spesa.salute.spese_mediche', 2, 'spesa', 'Spese mediche', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 0),
  ('f07f14f0-dfd6-5073-9298-3e34dbd1ef70', null, 'cd995dba-e807-5314-9b77-8e72bfa69d0a', 'spesa.salute.spese_mediche.visite_specialistiche', 3, 'spesa', 'Visite specialistiche', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 0),
  ('b0d88fff-e15d-5227-9bbf-2f2997277c8f', null, 'cd995dba-e807-5314-9b77-8e72bfa69d0a', 'spesa.salute.spese_mediche.analisi', 3, 'spesa', 'Analisi', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 1),
  ('e5c33701-d76d-5c9a-8dca-030cff1fe01b', null, 'cd995dba-e807-5314-9b77-8e72bfa69d0a', 'spesa.salute.spese_mediche.ticket_ssn', 3, 'spesa', 'Ticket SSN', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 2),
  ('f1ffd056-e98d-563e-9bbc-5e0178df41f1', null, '0630edbb-66c6-5769-b6ce-8a9082c95a20', 'spesa.salute.farmacia', 2, 'spesa', 'Farmacia', 'variabile', 'essenziale', true, null, null, '#E03131', 1),
  ('1119e6c5-a888-55e9-ad58-dd0c1641af58', null, 'f1ffd056-e98d-563e-9bbc-5e0178df41f1', 'spesa.salute.farmacia.farmaci', 3, 'spesa', 'Farmaci', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 0),
  ('4ec34749-4f0f-51b8-8ccd-1f72635b52ed', null, 'f1ffd056-e98d-563e-9bbc-5e0178df41f1', 'spesa.salute.farmacia.occhiali_e_lenti_a_contatto', 3, 'spesa', 'Occhiali e lenti a contatto', 'variabile', 'essenziale', true, 'Spese sanitarie', null, '#E03131', 1),
  ('392314de-cec1-5da5-8a50-a98ef0850a24', null, '0630edbb-66c6-5769-b6ce-8a9082c95a20', 'spesa.salute.assicurazione_sanitaria', 2, 'spesa', 'Assicurazione sanitaria', 'fissa', 'importante', true, null, null, '#E03131', 2),
  ('bde99b98-9764-58e6-b2d6-6fdc44b0f209', null, '392314de-cec1-5da5-8a50-a98ef0850a24', 'spesa.salute.assicurazione_sanitaria.polizza_sanitaria', 3, 'spesa', 'Polizza sanitaria', 'fissa', 'importante', true, null, null, '#E03131', 0),
  ('43509f05-758d-5369-9848-235299566142', null, '392314de-cec1-5da5-8a50-a98ef0850a24', 'spesa.salute.assicurazione_sanitaria.fondo_sanitario_integrativo', 3, 'spesa', 'Fondo sanitario integrativo', 'fissa', 'importante', true, null, null, '#E03131', 1),
  ('f3952427-6eda-5b7c-a431-868e81ad151d', null, null, 'spesa.cura_persona', 1, 'spesa', 'Cura persona', null, null, true, null, 'spa', '#E64980', 5),
  ('6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', null, 'f3952427-6eda-5b7c-a431-868e81ad151d', 'spesa.cura_persona.benessere', 2, 'spesa', 'Benessere', 'variabile', 'importante', true, null, null, '#E64980', 0),
  ('43bd824e-9e17-5700-b1c7-33cec615f0b4', null, '6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', 'spesa.cura_persona.benessere.parrucchiere_barbiere', 3, 'spesa', 'Parrucchiere/Barbiere', 'variabile', 'importante', true, null, null, '#E64980', 0),
  ('9f201bf7-baad-516e-abc2-bb4a3f9a05aa', null, '6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', 'spesa.cura_persona.benessere.estetista', 3, 'spesa', 'Estetista', 'variabile', 'discrezionale', true, null, null, '#E64980', 1),
  ('1b3ef7db-0c8b-5156-b2b7-791f82365261', null, '6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', 'spesa.cura_persona.benessere.cosmetici', 3, 'spesa', 'Cosmetici', 'variabile', 'discrezionale', true, null, null, '#E64980', 2),
  ('12e63751-f1d3-5b81-900b-bda85fc4ceb1', null, '6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', 'spesa.cura_persona.benessere.igiene_personale', 3, 'spesa', 'Igiene personale', 'variabile', 'importante', true, null, null, '#E64980', 3),
  ('a7f2320f-9223-51a1-b2f3-d7b1aa9bcf96', null, '6667e34b-3e0e-5a9b-bf22-66fe1fa43ff4', 'spesa.cura_persona.benessere.trattamenti_estetici', 3, 'spesa', 'Trattamenti estetici', 'variabile', 'discrezionale', true, null, null, '#E64980', 4),
  ('dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', null, 'f3952427-6eda-5b7c-a431-868e81ad151d', 'spesa.cura_persona.sport', 2, 'spesa', 'Sport', 'variabile', 'discrezionale', true, null, null, '#E64980', 1),
  ('cf3f96fb-9d03-5050-8952-e0454bfb6632', null, 'dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', 'spesa.cura_persona.sport.palestra', 3, 'spesa', 'Palestra', 'fissa', 'discrezionale', true, null, null, '#E64980', 0),
  ('0097ca37-bbca-5922-8e6b-6bb5b9a6a9bb', null, 'dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', 'spesa.cura_persona.sport.piscina', 3, 'spesa', 'Piscina', 'variabile', 'discrezionale', true, null, null, '#E64980', 1),
  ('055e6af0-41af-5c1a-b969-863f8192fd02', null, 'dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', 'spesa.cura_persona.sport.corsi_sportivi', 3, 'spesa', 'Corsi sportivi', 'variabile', 'discrezionale', true, null, null, '#E64980', 2),
  ('e4e89493-3819-537f-9d01-ac23970c040c', null, 'dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', 'spesa.cura_persona.sport.attrezzatura', 3, 'spesa', 'Attrezzatura', 'variabile', 'discrezionale', true, null, null, '#E64980', 3),
  ('04e85f55-fc77-5e3f-b476-4746b1645514', null, 'dd9bc8e9-9f72-5ec3-adc9-3a986a8a4a17', 'spesa.cura_persona.sport.abbigliamento_sportivo', 3, 'spesa', 'Abbigliamento sportivo', 'variabile', 'discrezionale', true, null, null, '#E64980', 4),
  ('dc9f545b-4f1c-53c2-88db-52ab7283b213', null, null, 'spesa.abbigliamento', 1, 'spesa', 'Abbigliamento', null, null, true, null, 'checkroom', '#AE3EC9', 6),
  ('b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', null, 'dc9f545b-4f1c-53c2-88db-52ab7283b213', 'spesa.abbigliamento.vestiario', 2, 'spesa', 'Vestiario', 'variabile', 'importante', true, null, null, '#AE3EC9', 0),
  ('1bc1322e-489f-5c2b-a35d-bae852b7ac8f', null, 'b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', 'spesa.abbigliamento.vestiario.abiti', 3, 'spesa', 'Abiti', 'variabile', 'importante', true, null, null, '#AE3EC9', 0),
  ('4859350f-d00b-5e2f-a762-90c2ff3eff4e', null, 'b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', 'spesa.abbigliamento.vestiario.scarpe', 3, 'spesa', 'Scarpe', 'variabile', 'importante', true, null, null, '#AE3EC9', 1),
  ('5ed1c96a-fddf-5a19-ab32-84292eb2d306', null, 'b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', 'spesa.abbigliamento.vestiario.accessori', 3, 'spesa', 'Accessori', 'variabile', 'discrezionale', true, null, null, '#AE3EC9', 2),
  ('daaaca90-9b36-5d41-9276-3172f9b08246', null, 'b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', 'spesa.abbigliamento.vestiario.intimo', 3, 'spesa', 'Intimo', 'variabile', 'importante', true, null, null, '#AE3EC9', 3),
  ('f8e561c6-e22d-5214-87b8-2e27d857a6d2', null, 'b96fd5c1-f2f4-5ed1-81b2-fd879269dd27', 'spesa.abbigliamento.vestiario.lavanderia_sartoria', 3, 'spesa', 'Lavanderia/Sartoria', 'variabile', 'importante', true, null, null, '#AE3EC9', 4),
  ('f0b3a2d6-6805-55b4-94b0-68acb139d9eb', null, null, 'spesa.famiglia', 1, 'spesa', 'Famiglia e figli', null, null, true, null, 'family_restroom', '#F59F00', 7),
  ('1c3ccee4-e275-5baa-8274-e0c9810b3bec', null, 'f0b3a2d6-6805-55b4-94b0-68acb139d9eb', 'spesa.famiglia.figli', 2, 'spesa', 'Figli', 'variabile', 'essenziale', true, null, null, '#F59F00', 0),
  ('83ee37b1-740f-5c39-937c-32961aabbd2e', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.asilo_nido', 3, 'spesa', 'Asilo/Nido', 'fissa', 'essenziale', true, 'Asili nido', null, '#F59F00', 0),
  ('c1e1bdc9-23ef-504b-84b6-a0edfd889c9d', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.retta_scolastica', 3, 'spesa', 'Retta scolastica', 'fissa', 'essenziale', true, 'Spese di istruzione', null, '#F59F00', 1),
  ('6a42fde4-5126-5802-93e7-7febb5213b87', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.mensa', 3, 'spesa', 'Mensa', 'variabile', 'essenziale', true, 'Spese di istruzione', null, '#F59F00', 2),
  ('740faf16-05ac-52fc-9ff2-ca7c578e735b', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.libri_scolastici', 3, 'spesa', 'Libri scolastici', 'variabile', 'essenziale', true, null, null, '#F59F00', 3),
  ('f8d700c8-6dd8-526f-b681-59efa0c4ca0f', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.materiale_scolastico', 3, 'spesa', 'Materiale scolastico', 'variabile', 'essenziale', true, null, null, '#F59F00', 4),
  ('85dd2278-3193-5c8b-9598-aeb500f91e16', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.baby_sitter', 3, 'spesa', 'Baby-sitter', 'variabile', 'essenziale', true, null, null, '#F59F00', 5),
  ('ea4ec05c-b894-5bb8-b067-c9512b285279', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.attivita_extrascolastiche', 3, 'spesa', 'Attivita extrascolastiche', 'variabile', 'importante', true, 'Attivita sportive ragazzi', null, '#F59F00', 6),
  ('16cd6453-4e0c-5f85-9251-66fe8a097874', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.paghetta', 3, 'spesa', 'Paghetta', 'variabile', 'discrezionale', true, null, null, '#F59F00', 7),
  ('2915dcd9-b69d-5b64-b830-26655209d1b4', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.giocattoli', 3, 'spesa', 'Giocattoli', 'variabile', 'discrezionale', true, null, null, '#F59F00', 8),
  ('04b9ac0c-7bd4-55bc-b98b-4a589596d728', null, '1c3ccee4-e275-5baa-8274-e0c9810b3bec', 'spesa.famiglia.figli.pannolini_e_prima_infanzia', 3, 'spesa', 'Pannolini e prima infanzia', 'variabile', 'essenziale', true, null, null, '#F59F00', 9),
  ('e239285b-0d66-5b3c-8c47-52e4ee8a031a', null, 'f0b3a2d6-6805-55b4-94b0-68acb139d9eb', 'spesa.famiglia.familiari', 2, 'spesa', 'Familiari', 'variabile_ricorrente', 'importante', true, null, null, '#F59F00', 1),
  ('92cdf5f3-e5a9-56ae-bd53-1271604bc633', null, 'e239285b-0d66-5b3c-8c47-52e4ee8a031a', 'spesa.famiglia.familiari.aiuto_a_genitori', 3, 'spesa', 'Aiuto a genitori', 'variabile_ricorrente', 'importante', true, null, null, '#F59F00', 0),
  ('790f0d8d-0b92-5253-a703-7b3535e3144d', null, 'e239285b-0d66-5b3c-8c47-52e4ee8a031a', 'spesa.famiglia.familiari.assegno_di_mantenimento', 3, 'spesa', 'Assegno di mantenimento', 'fissa', 'essenziale', true, null, null, '#F59F00', 1),
  ('22bb02f9-7f5f-5bac-bda3-6a40cccedba0', null, 'e239285b-0d66-5b3c-8c47-52e4ee8a031a', 'spesa.famiglia.familiari.badante', 3, 'spesa', 'Badante', 'variabile_ricorrente', 'importante', true, null, null, '#F59F00', 2),
  ('5a9d99f8-d824-524f-ab63-e59873a81a31', null, 'e239285b-0d66-5b3c-8c47-52e4ee8a031a', 'spesa.famiglia.familiari.collaboratrice_domestica_colf', 3, 'spesa', 'Collaboratrice domestica (colf)', 'variabile_ricorrente', 'importante', true, null, null, '#F59F00', 3),
  ('6f7d120d-7ebf-5378-a080-4967c80dec6a', null, 'e239285b-0d66-5b3c-8c47-52e4ee8a031a', 'spesa.famiglia.familiari.contributi_colf_e_badante', 3, 'spesa', 'Contributi colf e badante', 'variabile_ricorrente', 'importante', true, null, null, '#F59F00', 4),
  ('bf8ef990-e30d-5455-9842-094ca1969702', null, null, 'spesa.animali', 1, 'spesa', 'Animali', null, null, true, null, 'pets', '#A0522D', 8),
  ('ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', null, 'bf8ef990-e30d-5455-9842-094ca1969702', 'spesa.animali.animali_domestici', 2, 'spesa', 'Animali domestici', 'variabile', 'importante', true, null, null, '#A0522D', 0),
  ('4dcf45e7-ff4b-5a48-b7db-8cbf95575e6a', null, 'ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', 'spesa.animali.animali_domestici.cibo', 3, 'spesa', 'Cibo', 'variabile', 'importante', true, null, null, '#A0522D', 0),
  ('829c32d0-8f10-56e7-b37c-c2f574c5f935', null, 'ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', 'spesa.animali.animali_domestici.veterinario', 3, 'spesa', 'Veterinario', 'variabile', 'importante', true, 'Spese veterinarie', null, '#A0522D', 1),
  ('8ecc1ca5-8b45-54bf-aef4-2f739465bc6b', null, 'ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', 'spesa.animali.animali_domestici.toelettatura', 3, 'spesa', 'Toelettatura', 'variabile', 'discrezionale', true, null, null, '#A0522D', 2),
  ('e8271c12-b448-5e7b-9c0f-cff25a1e9600', null, 'ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', 'spesa.animali.animali_domestici.accessori', 3, 'spesa', 'Accessori', 'variabile', 'importante', true, null, null, '#A0522D', 3),
  ('a995e308-83ea-501a-ab1f-c2326427c6aa', null, 'ca8890ad-e3cb-51f3-a0c8-8c7a25bbb3d0', 'spesa.animali.animali_domestici.assicurazione_animali', 3, 'spesa', 'Assicurazione animali', 'fissa', 'importante', true, null, null, '#A0522D', 4),
  ('cba8cce2-f104-553f-988f-a9c360b38d65', null, null, 'spesa.istruzione', 1, 'spesa', 'Istruzione', null, null, true, null, 'school', '#1971C2', 9),
  ('22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', null, 'cba8cce2-f104-553f-988f-a9c360b38d65', 'spesa.istruzione.formazione', 2, 'spesa', 'Formazione', 'variabile', 'importante', true, null, null, '#1971C2', 0),
  ('ce8ff8c5-ab33-5dc5-92a6-4305571cefc9', null, '22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', 'spesa.istruzione.formazione.universita_tasse', 3, 'spesa', 'Universita (tasse)', 'variabile', 'importante', true, 'Spese universitarie', null, '#1971C2', 0),
  ('f4f0a5e5-72b2-5740-9fc6-6c323fbad385', null, '22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', 'spesa.istruzione.formazione.corsi', 3, 'spesa', 'Corsi', 'variabile', 'importante', true, null, null, '#1971C2', 1),
  ('b334db29-53ef-529a-99da-612dc9e654f2', null, '22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', 'spesa.istruzione.formazione.libri', 3, 'spesa', 'Libri', 'variabile', 'importante', true, null, null, '#1971C2', 2),
  ('21bcdaf1-903a-519b-a55d-aeba0e92e87f', null, '22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', 'spesa.istruzione.formazione.certificazioni', 3, 'spesa', 'Certificazioni', 'variabile', 'importante', true, null, null, '#1971C2', 3),
  ('009e8bbe-bd81-58ef-947f-bb64618be32b', null, '22e8e490-ff84-50a3-ab1b-dd1da4db5ae6', 'spesa.istruzione.formazione.lingue', 3, 'spesa', 'Lingue', 'variabile', 'importante', true, null, null, '#1971C2', 4),
  ('4940c555-7a18-5275-b181-36f3c4c46d81', null, null, 'spesa.tempo_libero', 1, 'spesa', 'Tempo libero', null, null, true, null, 'theater_comedy', '#7048E8', 10),
  ('0b01f8f2-af58-5eaa-b920-579562db2fb6', null, '4940c555-7a18-5275-b181-36f3c4c46d81', 'spesa.tempo_libero.svago', 2, 'spesa', 'Svago', 'variabile', 'discrezionale', true, null, null, '#7048E8', 0),
  ('6cd0f63e-2e66-50db-bbe5-e7e6a03a4e40', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.cinema', 3, 'spesa', 'Cinema', 'variabile', 'discrezionale', true, null, null, '#7048E8', 0),
  ('2a12999b-193d-58a4-a9ce-fe29c58a78f3', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.teatro', 3, 'spesa', 'Teatro', 'variabile', 'discrezionale', true, null, null, '#7048E8', 1),
  ('9d61dfd0-6c91-5d30-9f8c-569578bf8da9', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.concerti', 3, 'spesa', 'Concerti', 'variabile', 'discrezionale', true, null, null, '#7048E8', 2),
  ('03e8868d-ed38-573d-a3d4-b989d38e0ac6', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.musei', 3, 'spesa', 'Musei', 'variabile', 'discrezionale', true, null, null, '#7048E8', 3),
  ('677892fb-dc23-53d8-a058-f5412ccbb4d9', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.eventi_sportivi', 3, 'spesa', 'Eventi sportivi', 'variabile', 'discrezionale', true, null, null, '#7048E8', 4),
  ('2f54192a-f2b5-5bc5-99fc-2c5de7f8e515', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.hobby', 3, 'spesa', 'Hobby', 'variabile', 'discrezionale', true, null, null, '#7048E8', 5),
  ('9a88c8e9-e73d-5fdd-94cd-53b34fe29fe5', null, '0b01f8f2-af58-5eaa-b920-579562db2fb6', 'spesa.tempo_libero.svago.giochi_e_videogiochi', 3, 'spesa', 'Giochi e videogiochi', 'variabile', 'discrezionale', true, null, null, '#7048E8', 6),
  ('bedcde91-17d9-5418-ac16-864b5977ef25', null, '4940c555-7a18-5275-b181-36f3c4c46d81', 'spesa.tempo_libero.viaggi', 2, 'spesa', 'Viaggi', 'variabile', 'discrezionale', true, null, null, '#7048E8', 1),
  ('3393f79e-4566-5e27-ab82-7bf0c6682804', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.voli', 3, 'spesa', 'Voli', 'variabile', 'discrezionale', true, null, null, '#7048E8', 0),
  ('f75ff11b-afde-5def-9fd6-49a8aab19efe', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.treni_viaggio', 3, 'spesa', 'Treni viaggio', 'variabile', 'discrezionale', true, null, null, '#7048E8', 1),
  ('7d020d93-12d3-5ae3-aae8-f0ff2f2695d4', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.hotel_b_b', 3, 'spesa', 'Hotel/B&B', 'variabile', 'discrezionale', true, null, null, '#7048E8', 2),
  ('4d0b5487-0c49-5a6a-9ef7-4e21a4da6b62', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.affitti_brevi', 3, 'spesa', 'Affitti brevi', 'variabile', 'discrezionale', true, null, null, '#7048E8', 3),
  ('dbddd353-523d-5f25-b4b5-302c24296582', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.pacchetti', 3, 'spesa', 'Pacchetti', 'variabile', 'discrezionale', true, null, null, '#7048E8', 4),
  ('3aebf6df-839b-5ca6-887b-b4df16383939', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.noleggio_auto', 3, 'spesa', 'Noleggio auto', 'variabile', 'discrezionale', true, null, null, '#7048E8', 5),
  ('1ddbb743-541d-57bf-a729-77b33e000931', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.assicurazione_viaggio', 3, 'spesa', 'Assicurazione viaggio', 'variabile', 'discrezionale', true, null, null, '#7048E8', 6),
  ('7ec84e53-51be-5ca3-a552-efcb8bfb7a4c', null, 'bedcde91-17d9-5418-ac16-864b5977ef25', 'spesa.tempo_libero.viaggi.spese_in_loco', 3, 'spesa', 'Spese in loco', 'variabile', 'discrezionale', true, null, null, '#7048E8', 7),
  ('f390316a-756a-54eb-9e9e-0db22e5b6c8f', null, null, 'spesa.abbonamenti', 1, 'spesa', 'Abbonamenti digitali', null, null, true, null, 'subscriptions', '#F03E3E', 11),
  ('82a2c1de-75b2-5fff-93d2-b8ade52ec504', null, 'f390316a-756a-54eb-9e9e-0db22e5b6c8f', 'spesa.abbonamenti.streaming', 2, 'spesa', 'Streaming e media', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 0),
  ('2698aabf-41b6-5d8f-a011-c15d1d257181', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.video_streaming', 3, 'spesa', 'Video streaming', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 0),
  ('2afb6dfd-c0e5-50a1-9825-aad2d027bb3a', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.musica', 3, 'spesa', 'Musica', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 1),
  ('5c9278b3-e289-5f36-a75b-203d3ef0b960', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.giornali_e_riviste', 3, 'spesa', 'Giornali e riviste', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 2),
  ('a30b8728-96a0-580e-9cb8-34882030e6f1', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.audiolibri', 3, 'spesa', 'Audiolibri', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 3),
  ('aa570e19-23b7-55af-bbc1-3aab307cc102', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.gaming_online', 3, 'spesa', 'Gaming online', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 4),
  ('09966a9d-46d1-59c5-bd08-390dce2d382c', null, '82a2c1de-75b2-5fff-93d2-b8ade52ec504', 'spesa.abbonamenti.streaming.pay_tv_e_sport', 3, 'spesa', 'Pay TV e sport', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 5),
  ('aee4cdfb-0910-5183-94f7-cd18a206ad47', null, 'f390316a-756a-54eb-9e9e-0db22e5b6c8f', 'spesa.abbonamenti.software', 2, 'spesa', 'Software e cloud', 'fissa', 'importante', true, null, null, '#F03E3E', 1),
  ('9a79757c-6125-5f59-ab6d-614f473d56c5', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.archiviazione_cloud', 3, 'spesa', 'Archiviazione cloud', 'fissa', 'importante', true, null, null, '#F03E3E', 0),
  ('08e76135-4890-580c-9480-031ce53ae725', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.software', 3, 'spesa', 'Software', 'fissa', 'importante', true, null, null, '#F03E3E', 1),
  ('ded13d93-a95d-52b6-a977-298abf6d94a4', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.app', 3, 'spesa', 'App', 'fissa', 'importante', true, null, null, '#F03E3E', 2),
  ('6bf37cd3-163a-5376-a092-591d5a889b2b', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.servizi_ia', 3, 'spesa', 'Servizi IA', 'fissa', 'importante', true, null, null, '#F03E3E', 3),
  ('741d4df4-9f87-5c68-b282-54c47a829a42', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.domini_e_hosting', 3, 'spesa', 'Domini e hosting', 'fissa', 'importante', true, null, null, '#F03E3E', 4),
  ('a9de4eaa-95a7-559d-9f56-56caf1e2d58d', null, 'aee4cdfb-0910-5183-94f7-cd18a206ad47', 'spesa.abbonamenti.software.vpn', 3, 'spesa', 'VPN', 'fissa', 'importante', true, null, null, '#F03E3E', 5),
  ('f39125df-3d94-56d6-a48d-b4d518c02476', null, 'f390316a-756a-54eb-9e9e-0db22e5b6c8f', 'spesa.abbonamenti.altri_abbonamenti', 2, 'spesa', 'Altri abbonamenti', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 2),
  ('1acc4595-1e45-5012-abf6-ac89d253e173', null, 'f39125df-3d94-56d6-a48d-b4d518c02476', 'spesa.abbonamenti.altri_abbonamenti.abbonamenti_spedizioni', 3, 'spesa', 'Abbonamenti spedizioni', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 0),
  ('8598f173-93fa-57d7-a0d3-2f2641f36bd3', null, 'f39125df-3d94-56d6-a48d-b4d518c02476', 'spesa.abbonamenti.altri_abbonamenti.box_e_club', 3, 'spesa', 'Box e club', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 1),
  ('8423b2b1-9c6a-515a-a0e2-d38201f10b58', null, 'f39125df-3d94-56d6-a48d-b4d518c02476', 'spesa.abbonamenti.altri_abbonamenti.associazioni', 3, 'spesa', 'Associazioni', 'fissa', 'discrezionale', true, null, null, '#F03E3E', 2),
  ('fc83f5fa-160e-54ef-a874-8b98b5d9ca88', null, null, 'spesa.tecnologia', 1, 'spesa', 'Tecnologia', null, null, true, null, 'devices', '#495057', 12),
  ('8fb652e2-0e73-5b9e-95ea-08876fef4ce8', null, 'fc83f5fa-160e-54ef-a874-8b98b5d9ca88', 'spesa.tecnologia.dispositivi', 2, 'spesa', 'Dispositivi', 'variabile', 'discrezionale', true, null, null, '#495057', 0),
  ('bca7114a-808e-560e-8369-483610ca0635', null, '8fb652e2-0e73-5b9e-95ea-08876fef4ce8', 'spesa.tecnologia.dispositivi.smartphone', 3, 'spesa', 'Smartphone', 'variabile', 'discrezionale', true, null, null, '#495057', 0),
  ('c888ac72-75d6-527f-ba5e-75c9e2d31e7a', null, '8fb652e2-0e73-5b9e-95ea-08876fef4ce8', 'spesa.tecnologia.dispositivi.computer', 3, 'spesa', 'Computer', 'variabile', 'discrezionale', true, null, null, '#495057', 1),
  ('7141de23-a213-54bf-b2c7-30a72754b0a6', null, '8fb652e2-0e73-5b9e-95ea-08876fef4ce8', 'spesa.tecnologia.dispositivi.tablet', 3, 'spesa', 'Tablet', 'variabile', 'discrezionale', true, null, null, '#495057', 2),
  ('c27c0155-e67f-5858-b5d5-e503c868d56a', null, '8fb652e2-0e73-5b9e-95ea-08876fef4ce8', 'spesa.tecnologia.dispositivi.accessori', 3, 'spesa', 'Accessori', 'variabile', 'discrezionale', true, null, null, '#495057', 3),
  ('c5c30d4e-d294-5116-9aac-3c5dc7e36067', null, '8fb652e2-0e73-5b9e-95ea-08876fef4ce8', 'spesa.tecnologia.dispositivi.riparazioni', 3, 'spesa', 'Riparazioni', 'variabile', 'importante', true, null, null, '#495057', 4),
  ('c2a829a7-ca65-59f9-b8f1-1252742b0c3e', null, null, 'spesa.tasse', 1, 'spesa', 'Tasse e Stato', null, null, true, null, 'account_balance', '#343A40', 13),
  ('521c1706-3ade-566c-b3ff-3eacb72b9781', null, 'c2a829a7-ca65-59f9-b8f1-1252742b0c3e', 'spesa.tasse.imposte', 2, 'spesa', 'Imposte', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 0),
  ('d363a40c-8e3b-5e00-b595-c7602acf33ca', null, '521c1706-3ade-566c-b3ff-3eacb72b9781', 'spesa.tasse.imposte.irpef_saldo_e_acconti', 3, 'spesa', 'IRPEF/Saldo e acconti', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 0),
  ('64be790e-9730-5b82-824b-41181bde94de', null, '521c1706-3ade-566c-b3ff-3eacb72b9781', 'spesa.tasse.imposte.imu', 3, 'spesa', 'IMU', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 1),
  ('78162bcd-c9f6-5e6b-baee-ce37c5cecc59', null, '521c1706-3ade-566c-b3ff-3eacb72b9781', 'spesa.tasse.imposte.addizionali', 3, 'spesa', 'Addizionali', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 2),
  ('fa978993-e8f1-5f12-bbb3-abdbe0dfc0c8', null, '521c1706-3ade-566c-b3ff-3eacb72b9781', 'spesa.tasse.imposte.f24', 3, 'spesa', 'F24', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 3),
  ('ae334f04-d2f6-5fed-aefc-e26decf1c901', null, '521c1706-3ade-566c-b3ff-3eacb72b9781', 'spesa.tasse.imposte.imposta_di_bollo_conti_titoli', 3, 'spesa', 'Imposta di bollo conti/titoli', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 4),
  ('fb353e6f-cf13-5353-9908-59d305937e15', null, 'c2a829a7-ca65-59f9-b8f1-1252742b0c3e', 'spesa.tasse.canoni_tributi', 2, 'spesa', 'Canoni e tributi', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 1),
  ('0b67cfee-772e-5753-b527-93fcdca80afa', null, 'fb353e6f-cf13-5353-9908-59d305937e15', 'spesa.tasse.canoni_tributi.canone_rai', 3, 'spesa', 'Canone RAI', 'fissa', 'essenziale', true, null, null, '#343A40', 0),
  ('4de3f0df-009a-5c2e-9e12-bbf55e5cc544', null, 'fb353e6f-cf13-5353-9908-59d305937e15', 'spesa.tasse.canoni_tributi.passaporto_documenti', 3, 'spesa', 'Passaporto/Documenti', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 1),
  ('8ed02a76-6552-5295-8a06-08e626282c45', null, 'fb353e6f-cf13-5353-9908-59d305937e15', 'spesa.tasse.canoni_tributi.marche_da_bollo', 3, 'spesa', 'Marche da bollo', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 2),
  ('2d38d705-5023-54ed-89cb-c64a7a3a179c', null, 'fb353e6f-cf13-5353-9908-59d305937e15', 'spesa.tasse.canoni_tributi.diritti_e_certificati', 3, 'spesa', 'Diritti e certificati', 'variabile_ricorrente', 'essenziale', true, null, null, '#343A40', 3),
  ('7f61ba47-459b-5c87-a446-88539cf8a0c0', null, 'c2a829a7-ca65-59f9-b8f1-1252742b0c3e', 'spesa.tasse.professionisti', 2, 'spesa', 'Professionisti', 'variabile', 'importante', true, null, null, '#343A40', 2),
  ('64201d46-ba70-52e7-93d9-7a9153dac199', null, '7f61ba47-459b-5c87-a446-88539cf8a0c0', 'spesa.tasse.professionisti.commercialista', 3, 'spesa', 'Commercialista', 'variabile', 'importante', true, null, null, '#343A40', 0),
  ('2f449cdd-b8f4-5b88-a9fd-36c4b8d9335c', null, '7f61ba47-459b-5c87-a446-88539cf8a0c0', 'spesa.tasse.professionisti.caf_730', 3, 'spesa', 'CAF/730', 'variabile', 'importante', true, null, null, '#343A40', 1),
  ('66978207-36e3-512e-bed3-6bc455a61d33', null, '7f61ba47-459b-5c87-a446-88539cf8a0c0', 'spesa.tasse.professionisti.notaio', 3, 'spesa', 'Notaio', 'variabile', 'importante', true, null, null, '#343A40', 2),
  ('bd149659-f708-5ef5-a787-466d7b37295d', null, '7f61ba47-459b-5c87-a446-88539cf8a0c0', 'spesa.tasse.professionisti.avvocato', 3, 'spesa', 'Avvocato', 'variabile', 'importante', true, null, null, '#343A40', 3),
  ('7825619a-65f4-57e1-9979-b825ac3515f8', null, null, 'spesa.finanza', 1, 'spesa', 'Finanza e banca', null, null, true, null, 'credit_card', '#0CA678', 14),
  ('1c13d832-61bf-541e-9ae3-3140c0ebad45', null, '7825619a-65f4-57e1-9979-b825ac3515f8', 'spesa.finanza.costi_bancari', 2, 'spesa', 'Costi bancari', 'variabile_ricorrente', 'essenziale', true, null, null, '#0CA678', 0),
  ('2ab76c62-eea1-5620-9cc7-d7342b690ad3', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.canone_conto', 3, 'spesa', 'Canone conto', 'fissa', 'essenziale', true, null, null, '#0CA678', 0),
  ('c62c4bb5-cc64-5427-9ee3-687e18422745', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.commissioni_bonifico', 3, 'spesa', 'Commissioni bonifico', 'variabile_ricorrente', 'essenziale', true, null, null, '#0CA678', 1),
  ('3d49a3e0-a095-5608-ab1a-221c454c191e', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.commissioni_prelievo', 3, 'spesa', 'Commissioni prelievo', 'variabile_ricorrente', 'essenziale', true, null, null, '#0CA678', 2),
  ('c40fdd11-9b9d-5e50-a0db-f716b5eebdcd', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.commissioni_cambio_valuta', 3, 'spesa', 'Commissioni cambio valuta', 'variabile_ricorrente', 'essenziale', true, null, null, '#0CA678', 3),
  ('9e77b8ed-e394-5318-a535-6f8d8cc4a12f', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.canone_carta', 3, 'spesa', 'Canone carta', 'fissa', 'essenziale', true, null, null, '#0CA678', 4),
  ('f3f116a4-dded-5748-a3d0-fd35c63e4854', null, '1c13d832-61bf-541e-9ae3-3140c0ebad45', 'spesa.finanza.costi_bancari.interessi_passivi', 3, 'spesa', 'Interessi passivi', 'variabile_ricorrente', 'essenziale', true, null, null, '#0CA678', 5),
  ('4f020246-5bc3-50de-b8c1-589ff5081e7f', null, '7825619a-65f4-57e1-9979-b825ac3515f8', 'spesa.finanza.debiti', 2, 'spesa', 'Debiti', 'fissa', 'essenziale', true, null, null, '#0CA678', 1),
  ('3d347464-5589-59ba-82fd-03fa0900e538', null, '4f020246-5bc3-50de-b8c1-589ff5081e7f', 'spesa.finanza.debiti.rata_prestito_personale', 3, 'spesa', 'Rata prestito personale', 'fissa', 'essenziale', true, null, null, '#0CA678', 0),
  ('0f9e03a4-1f2e-53ac-973e-acd5d3973f17', null, '4f020246-5bc3-50de-b8c1-589ff5081e7f', 'spesa.finanza.debiti.finanziamento_a_rate', 3, 'spesa', 'Finanziamento a rate', 'fissa', 'essenziale', true, null, null, '#0CA678', 1),
  ('349238b8-4ea5-5197-8dcb-64993332edca', null, '4f020246-5bc3-50de-b8c1-589ff5081e7f', 'spesa.finanza.debiti.carta_revolving', 3, 'spesa', 'Carta revolving', 'fissa', 'essenziale', true, null, null, '#0CA678', 2),
  ('79c67672-c849-589b-bd76-81c3136bc121', null, '4f020246-5bc3-50de-b8c1-589ff5081e7f', 'spesa.finanza.debiti.restituzione_a_privati', 3, 'spesa', 'Restituzione a privati', 'variabile', 'essenziale', true, null, null, '#0CA678', 3),
  ('e5e9fe26-e77f-5c61-bc21-91ec34920766', null, '4f020246-5bc3-50de-b8c1-589ff5081e7f', 'spesa.finanza.debiti.cessione_del_quinto', 3, 'spesa', 'Cessione del quinto', 'fissa', 'essenziale', true, null, null, '#0CA678', 4),
  ('ec9bf533-13aa-5285-a939-cf97401dc70b', null, '7825619a-65f4-57e1-9979-b825ac3515f8', 'spesa.finanza.assicurazioni_vita', 2, 'spesa', 'Assicurazioni vita', 'fissa', 'importante', true, 'Premi assicurativi', null, '#0CA678', 2),
  ('c3c54361-de55-5640-a235-9be2ff9ca2ef', null, 'ec9bf533-13aa-5285-a939-cf97401dc70b', 'spesa.finanza.assicurazioni_vita.vita_tcm', 3, 'spesa', 'Vita/TCM', 'fissa', 'importante', true, 'Premi assicurativi', null, '#0CA678', 0),
  ('94c0859e-ddad-57de-833c-8dc2f0fbc27a', null, 'ec9bf533-13aa-5285-a939-cf97401dc70b', 'spesa.finanza.assicurazioni_vita.infortuni', 3, 'spesa', 'Infortuni', 'fissa', 'importante', true, 'Premi assicurativi', null, '#0CA678', 1),
  ('3646945f-7738-5d52-909e-aacb6889aff2', null, null, 'spesa.regali', 1, 'spesa', 'Regali e donazioni', null, null, true, null, 'redeem', '#D6336C', 15),
  ('981ed035-679b-56cc-ae2f-d9f043b5e3a5', null, '3646945f-7738-5d52-909e-aacb6889aff2', 'spesa.regali.regali_fatti', 2, 'spesa', 'Regali', 'variabile', 'discrezionale', true, null, null, '#D6336C', 0),
  ('d3b773e7-0e6e-55c6-8686-f2272b2f93bf', null, '981ed035-679b-56cc-ae2f-d9f043b5e3a5', 'spesa.regali.regali_fatti.compleanni', 3, 'spesa', 'Compleanni', 'variabile', 'discrezionale', true, null, null, '#D6336C', 0),
  ('ec3c3238-f3f5-5101-aa9b-3f1ff97b257d', null, '981ed035-679b-56cc-ae2f-d9f043b5e3a5', 'spesa.regali.regali_fatti.natale', 3, 'spesa', 'Natale', 'variabile', 'discrezionale', true, null, null, '#D6336C', 1),
  ('044de2b3-7018-52f8-924a-b9b85492378f', null, '981ed035-679b-56cc-ae2f-d9f043b5e3a5', 'spesa.regali.regali_fatti.matrimoni_cerimonie', 3, 'spesa', 'Matrimoni/Cerimonie', 'variabile', 'discrezionale', true, null, null, '#D6336C', 2),
  ('d7c3dab2-5da5-592f-830d-191d73105308', null, '981ed035-679b-56cc-ae2f-d9f043b5e3a5', 'spesa.regali.regali_fatti.ricorrenze', 3, 'spesa', 'Ricorrenze', 'variabile', 'discrezionale', true, null, null, '#D6336C', 3),
  ('738573c6-62b9-5038-b6a2-33ca728df356', null, '3646945f-7738-5d52-909e-aacb6889aff2', 'spesa.regali.donazioni', 2, 'spesa', 'Donazioni', 'variabile', 'discrezionale', true, 'Erogazioni liberali', null, '#D6336C', 1),
  ('ca26a8d7-654e-5526-a314-02a5914534f2', null, '738573c6-62b9-5038-b6a2-33ca728df356', 'spesa.regali.donazioni.beneficenza', 3, 'spesa', 'Beneficenza', 'variabile', 'discrezionale', true, 'Erogazioni liberali', null, '#D6336C', 0),
  ('89f2d808-04fc-5a77-8eb8-4a18000660c0', null, '738573c6-62b9-5038-b6a2-33ca728df356', 'spesa.regali.donazioni.raccolte_fondi', 3, 'spesa', 'Raccolte fondi', 'variabile', 'discrezionale', true, 'Erogazioni liberali', null, '#D6336C', 1),
  ('68fa27b6-c04f-5add-9c74-f5fce0b561ec', null, '738573c6-62b9-5038-b6a2-33ca728df356', 'spesa.regali.donazioni.adozione_a_distanza', 3, 'spesa', 'Adozione a distanza', 'variabile', 'discrezionale', true, 'Erogazioni liberali', null, '#D6336C', 2),
  ('626060ff-a32d-5a3f-8b31-c6051f1b3a3f', null, '738573c6-62b9-5038-b6a2-33ca728df356', 'spesa.regali.donazioni.quote_associative', 3, 'spesa', 'Quote associative', 'variabile', 'discrezionale', true, 'Erogazioni liberali', null, '#D6336C', 3),
  ('de8a7776-720a-5b55-8b88-697db3895d57', null, null, 'spesa.lavoro', 1, 'spesa', 'Lavoro', null, null, true, null, 'work', '#5C7CFA', 16),
  ('a9bf41dc-9f93-5038-8915-d72172f202d9', null, 'de8a7776-720a-5b55-8b88-697db3895d57', 'spesa.lavoro.spese_professionali', 2, 'spesa', 'Spese professionali', 'variabile', 'importante', true, null, null, '#5C7CFA', 0),
  ('5ed88961-5479-5df9-80f0-6cc9fda6137c', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.materiale_ufficio', 3, 'spesa', 'Materiale ufficio', 'variabile', 'importante', true, null, null, '#5C7CFA', 0),
  ('a5ef8d89-d1da-57c7-9c87-bc95278b21e9', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.contributi_inps_partita_iva', 3, 'spesa', 'Contributi INPS (Partita IVA)', 'variabile_ricorrente', 'essenziale', true, null, null, '#5C7CFA', 1),
  ('8faea7a4-7472-57ab-a28e-12cd18d23bce', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.spese_trasferta', 3, 'spesa', 'Spese trasferta', 'variabile', 'importante', true, null, null, '#5C7CFA', 2),
  ('a34b4257-f053-5728-9c3f-f9a0c818bddb', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.abbigliamento_lavoro', 3, 'spesa', 'Abbigliamento lavoro', 'variabile', 'importante', true, null, null, '#5C7CFA', 3),
  ('30b22ac1-c707-5834-9d51-b535c632df35', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.ordine_professionale_albo', 3, 'spesa', 'Ordine professionale/Albo', 'variabile', 'importante', true, null, null, '#5C7CFA', 4),
  ('6837c960-46f9-55cb-a0dd-1b8a0f595b28', null, 'a9bf41dc-9f93-5038-8915-d72172f202d9', 'spesa.lavoro.spese_professionali.coworking', 3, 'spesa', 'Coworking', 'variabile', 'importante', true, null, null, '#5C7CFA', 5),
  ('452b3975-5333-5fce-a002-7308174dd454', null, null, 'spesa.shopping', 1, 'spesa', 'Shopping vario', null, null, true, null, 'shopping_bag', '#BE4BDB', 17),
  ('2f328494-1299-5a83-8d83-fe78f4deaba5', null, '452b3975-5333-5fce-a002-7308174dd454', 'spesa.shopping.acquisti', 2, 'spesa', 'Acquisti', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 0),
  ('d39c01c7-21de-58c6-931f-8b4ae6236bf5', null, '2f328494-1299-5a83-8d83-fe78f4deaba5', 'spesa.shopping.acquisti.marketplace_online', 3, 'spesa', 'Marketplace online', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 0),
  ('84658868-bddc-5ae7-a7c1-aa85766623d9', null, '2f328494-1299-5a83-8d83-fe78f4deaba5', 'spesa.shopping.acquisti.libri', 3, 'spesa', 'Libri', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 1),
  ('a635875d-cfef-53e3-89cb-bf4a4b6d7168', null, '2f328494-1299-5a83-8d83-fe78f4deaba5', 'spesa.shopping.acquisti.casa', 3, 'spesa', 'Casa', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 2),
  ('f92e85b4-6e2b-5f71-a357-ca8382f96b7a', null, '2f328494-1299-5a83-8d83-fe78f4deaba5', 'spesa.shopping.acquisti.hobby', 3, 'spesa', 'Hobby', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 3),
  ('cd40ecfe-3f4c-5886-a37f-5e90e0a5dc01', null, '2f328494-1299-5a83-8d83-fe78f4deaba5', 'spesa.shopping.acquisti.altro', 3, 'spesa', 'Altro', 'variabile', 'discrezionale', true, null, null, '#BE4BDB', 4),
  ('73cb0171-f892-5318-952f-e25a11e27e22', null, null, 'spesa.risparmio', 1, 'spesa', 'Risparmio e investimenti', null, null, false, null, 'savings', '#2F9E44', 18),
  ('ea919624-f7da-52aa-909a-6d745b67d344', null, '73cb0171-f892-5318-952f-e25a11e27e22', 'spesa.risparmio.accantonamenti', 2, 'spesa', 'Accantonamenti', 'variabile', 'importante', false, null, null, '#2F9E44', 0),
  ('dd6511cf-28ea-56b6-93b9-cffccc1d8a76', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.versamento_obiettivo', 3, 'spesa', 'Versamento obiettivo', 'variabile', 'importante', false, null, null, '#2F9E44', 0),
  ('c8e1e037-7eb3-5ca6-8e6a-b434585c09f3', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.salvadanaio_revolut', 3, 'spesa', 'Salvadanaio Revolut', 'variabile', 'importante', false, null, null, '#2F9E44', 1),
  ('7a8446ec-ce0f-5753-8f57-54c7bffc1681', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.conto_deposito', 3, 'spesa', 'Conto deposito', 'variabile', 'importante', false, null, null, '#2F9E44', 2),
  ('f1ea845e-0c82-5060-afde-2eafee40dfa1', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.fondo_pensione', 3, 'spesa', 'Fondo pensione', 'variabile', 'importante', false, 'Previdenza complementare', null, '#2F9E44', 3),
  ('743ca7f6-2e44-5037-99f6-aae2c89388a3', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.pac', 3, 'spesa', 'PAC', 'variabile', 'importante', false, null, null, '#2F9E44', 4),
  ('c93539c9-bb40-5a51-92eb-0afa263ae05c', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.acquisto_titoli_etf', 3, 'spesa', 'Acquisto titoli/ETF', 'variabile', 'importante', false, null, null, '#2F9E44', 5),
  ('76981f00-81be-51fe-959e-ddbf2086df2e', null, 'ea919624-f7da-52aa-909a-6d745b67d344', 'spesa.risparmio.accantonamenti.crypto', 3, 'spesa', 'Crypto', 'variabile', 'importante', false, null, null, '#2F9E44', 6),
  ('5324fd12-fb21-5ecf-abcf-cfc4f6055c79', null, null, 'spesa.altro', 1, 'spesa', 'Altro', null, null, true, null, 'more_horiz', '#868E96', 19),
  ('c5f115b3-19c1-5264-b939-50ff54da470d', null, '5324fd12-fb21-5ecf-abcf-cfc4f6055c79', 'spesa.altro.varie', 2, 'spesa', 'Varie', 'variabile', 'discrezionale', true, null, null, '#868E96', 0),
  ('5e41bac7-74ff-5553-bb48-51f4a8d91adb', null, 'c5f115b3-19c1-5264-b939-50ff54da470d', 'spesa.altro.varie.contanti_prelevati_non_tracciati', 3, 'spesa', 'Contanti prelevati non tracciati', 'variabile', 'discrezionale', true, null, null, '#868E96', 0),
  ('45580761-dcd5-53ef-955a-28c30d1c9dd9', null, 'c5f115b3-19c1-5264-b939-50ff54da470d', 'spesa.altro.varie.da_categorizzare', 3, 'spesa', 'Da categorizzare', 'variabile', 'discrezionale', true, null, null, '#868E96', 1),
  ('2e9ee0d4-78aa-5d92-8665-4063b632dc9a', null, 'c5f115b3-19c1-5264-b939-50ff54da470d', 'spesa.altro.varie.rettifica_saldo', 3, 'spesa', 'Rettifica saldo', 'variabile', 'discrezionale', false, null, null, '#868E96', 2),
  ('6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f', null, null, 'entrata.lavoro', 1, 'entrata', 'Lavoro e reddito', null, null, true, null, 'payments', '#2B8A3E', 0),
  ('58921dfe-1ae7-5c3e-8729-b389f161341a', null, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f', 'entrata.lavoro.stipendio', 2, 'entrata', 'Stipendio', 'fissa', null, true, null, null, '#2B8A3E', 0),
  ('5cb69bce-d3a3-5e61-a66f-345a85e90341', null, '58921dfe-1ae7-5c3e-8729-b389f161341a', 'entrata.lavoro.stipendio.stipendio', 3, 'entrata', 'Stipendio', 'fissa', null, true, null, null, '#2B8A3E', 0),
  ('c019f26a-b6b5-5ac7-95e0-9fff281d7646', null, '58921dfe-1ae7-5c3e-8729-b389f161341a', 'entrata.lavoro.stipendio.straordinari', 3, 'entrata', 'Straordinari', 'variabile', null, true, null, null, '#2B8A3E', 1),
  ('dda4d3b5-d69a-5860-8b18-6b6514d4b7bd', null, '58921dfe-1ae7-5c3e-8729-b389f161341a', 'entrata.lavoro.stipendio.buoni_pasto', 3, 'entrata', 'Buoni pasto', 'fissa', null, true, null, null, '#2B8A3E', 2),
  ('d513b890-8dc7-5dab-bede-58ad2f54f8bb', null, '58921dfe-1ae7-5c3e-8729-b389f161341a', 'entrata.lavoro.stipendio.tfr', 3, 'entrata', 'TFR', 'variabile', null, true, null, null, '#2B8A3E', 3),
  ('b86411c5-0db9-577f-a48b-0aff85c3c3c0', null, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f', 'entrata.lavoro.mensilita_bonus', 2, 'entrata', 'Tredicesima, quattordicesima e bonus', 'variabile_ricorrente', null, true, null, null, '#2B8A3E', 1),
  ('12f3b880-b0b0-5958-b6cf-e69fb54e9644', null, 'b86411c5-0db9-577f-a48b-0aff85c3c3c0', 'entrata.lavoro.mensilita_bonus.tredicesima', 3, 'entrata', 'Tredicesima', 'variabile_ricorrente', null, true, null, null, '#2B8A3E', 0),
  ('b8d398f4-8686-537e-a1dc-b9d5ad84c1e9', null, 'b86411c5-0db9-577f-a48b-0aff85c3c3c0', 'entrata.lavoro.mensilita_bonus.quattordicesima', 3, 'entrata', 'Quattordicesima', 'variabile_ricorrente', null, true, null, null, '#2B8A3E', 1),
  ('a1786c20-b4d3-5e87-a8c6-cf0c5f782fe6', null, 'b86411c5-0db9-577f-a48b-0aff85c3c3c0', 'entrata.lavoro.mensilita_bonus.premi_e_bonus', 3, 'entrata', 'Premi e bonus', 'variabile', null, true, null, null, '#2B8A3E', 2),
  ('f5feb340-9b2c-5c2b-9f9b-200926a45faf', null, 'b86411c5-0db9-577f-a48b-0aff85c3c3c0', 'entrata.lavoro.mensilita_bonus.welfare_aziendale', 3, 'entrata', 'Welfare aziendale', 'variabile', null, true, null, null, '#2B8A3E', 3),
  ('da3b44cd-9c9c-5e20-bb82-b1970945ad3b', null, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f', 'entrata.lavoro.compensi', 2, 'entrata', 'Compensi, parcelle e consulenze', 'variabile', null, true, null, null, '#2B8A3E', 2),
  ('8fbac2d5-be34-56eb-9683-2eeff0b30ad0', null, 'da3b44cd-9c9c-5e20-bb82-b1970945ad3b', 'entrata.lavoro.compensi.fatture_e_parcelle', 3, 'entrata', 'Fatture e parcelle', 'variabile', null, true, null, null, '#2B8A3E', 0),
  ('29388dd6-83e8-5a8e-ba1d-a04b268f4d73', null, 'da3b44cd-9c9c-5e20-bb82-b1970945ad3b', 'entrata.lavoro.compensi.consulenze', 3, 'entrata', 'Consulenze', 'variabile', null, true, null, null, '#2B8A3E', 1),
  ('36d4f75f-ae6c-5c06-a8a8-19e8e29cb26a', null, 'da3b44cd-9c9c-5e20-bb82-b1970945ad3b', 'entrata.lavoro.compensi.prestazioni_occasionali', 3, 'entrata', 'Prestazioni occasionali', 'variabile', null, true, null, null, '#2B8A3E', 2),
  ('05ec5344-16f0-50fc-816f-a7120a2d200c', null, 'da3b44cd-9c9c-5e20-bb82-b1970945ad3b', 'entrata.lavoro.compensi.diritti_d_autore', 3, 'entrata', 'Diritti d''autore', 'variabile', null, true, null, null, '#2B8A3E', 3),
  ('9f4e4cf7-24af-5cf5-8fd3-b61c8e8a34c0', null, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f', 'entrata.lavoro.rimborsi_spese', 2, 'entrata', 'Rimborso spese', 'variabile', null, true, null, null, '#2B8A3E', 3),
  ('f328515c-4ccc-53d8-ae69-ae8e1b083c75', null, '9f4e4cf7-24af-5cf5-8fd3-b61c8e8a34c0', 'entrata.lavoro.rimborsi_spese.rimborsi_spese_aziendali', 3, 'entrata', 'Rimborsi spese aziendali', 'variabile', null, true, null, null, '#2B8A3E', 0),
  ('8714193e-e101-5d0d-9ffd-364f2c6f5029', null, '9f4e4cf7-24af-5cf5-8fd3-b61c8e8a34c0', 'entrata.lavoro.rimborsi_spese.rimborsi_chilometrici', 3, 'entrata', 'Rimborsi chilometrici', 'variabile', null, true, null, null, '#2B8A3E', 1),
  ('fea3952b-cadc-510d-a3b3-048659d4dec2', null, '9f4e4cf7-24af-5cf5-8fd3-b61c8e8a34c0', 'entrata.lavoro.rimborsi_spese.trasferte', 3, 'entrata', 'Trasferte', 'variabile', null, true, null, null, '#2B8A3E', 2),
  ('461f9a83-804e-598d-a58d-4783f115b883', null, null, 'entrata.patrimonio', 1, 'entrata', 'Patrimonio e investimenti', null, null, true, null, 'trending_up', '#0B7285', 1),
  ('4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a', null, '461f9a83-804e-598d-a58d-4783f115b883', 'entrata.patrimonio.rendimenti', 2, 'entrata', 'Interessi, cedole e dividendi', 'variabile', null, true, null, null, '#0B7285', 0),
  ('9d6df0c8-fe43-52af-a216-b2b536d634e4', null, '4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a', 'entrata.patrimonio.rendimenti.interessi_sul_conto', 3, 'entrata', 'Interessi sul conto', 'variabile', null, true, null, null, '#0B7285', 0),
  ('a5d0ef12-9034-5fc5-8c71-fb1f4ce16500', null, '4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a', 'entrata.patrimonio.rendimenti.interessi_salvadanaio_revolut', 3, 'entrata', 'Interessi salvadanaio Revolut', 'variabile', null, true, null, null, '#0B7285', 1),
  ('96d8bc8b-0eff-507a-ba38-1316418dc94a', null, '4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a', 'entrata.patrimonio.rendimenti.cedole', 3, 'entrata', 'Cedole', 'variabile', null, true, null, null, '#0B7285', 2),
  ('870f73c2-ca46-5a29-a02e-8b494daa9429', null, '4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a', 'entrata.patrimonio.rendimenti.dividendi', 3, 'entrata', 'Dividendi', 'variabile', null, true, null, null, '#0B7285', 3),
  ('d698d9d4-21c7-55a8-aa90-75f54322343e', null, '461f9a83-804e-598d-a58d-4783f115b883', 'entrata.patrimonio.vendite_investimenti', 2, 'entrata', 'Plusvalenze e vendita investimenti', 'variabile', null, true, null, null, '#0B7285', 1),
  ('c2d79536-74a6-556d-bd4a-e09626d0b9dc', null, 'd698d9d4-21c7-55a8-aa90-75f54322343e', 'entrata.patrimonio.vendite_investimenti.plusvalenze', 3, 'entrata', 'Plusvalenze', 'variabile', null, true, null, null, '#0B7285', 0),
  ('6c67a3ed-67a1-555c-a6f2-fc0595ac7313', null, 'd698d9d4-21c7-55a8-aa90-75f54322343e', 'entrata.patrimonio.vendite_investimenti.vendita_titoli_ed_etf', 3, 'entrata', 'Vendita titoli ed ETF', 'variabile', null, true, null, null, '#0B7285', 1),
  ('fd64864f-cd39-5ca4-8b64-cdeca17e1d41', null, 'd698d9d4-21c7-55a8-aa90-75f54322343e', 'entrata.patrimonio.vendite_investimenti.vendita_crypto', 3, 'entrata', 'Vendita crypto', 'variabile', null, true, null, null, '#0B7285', 2),
  ('0961171a-e24c-5a4b-b89c-1cd1d808a513', null, 'd698d9d4-21c7-55a8-aa90-75f54322343e', 'entrata.patrimonio.vendite_investimenti.riscatto_di_polizze_e_fondi', 3, 'entrata', 'Riscatto di polizze e fondi', 'variabile', null, true, null, null, '#0B7285', 3),
  ('40f5e82b-3f94-5c9c-a4c6-e05b0d0b9ac3', null, '461f9a83-804e-598d-a58d-4783f115b883', 'entrata.patrimonio.affitti', 2, 'entrata', 'Affitti percepiti', 'fissa', null, true, null, null, '#0B7285', 2),
  ('62190ce2-362a-53a1-8f17-e9b36312402d', null, '40f5e82b-3f94-5c9c-a4c6-e05b0d0b9ac3', 'entrata.patrimonio.affitti.affitti_percepiti', 3, 'entrata', 'Affitti percepiti', 'fissa', null, true, null, null, '#0B7285', 0),
  ('3590b69b-f50a-5db8-aa38-90a82c0c8941', null, '40f5e82b-3f94-5c9c-a4c6-e05b0d0b9ac3', 'entrata.patrimonio.affitti.affitti_brevi', 3, 'entrata', 'Affitti brevi', 'variabile', null, true, null, null, '#0B7285', 1),
  ('c5ebe002-070e-5044-99d3-6e929d3e77bd', null, null, 'entrata.stato_welfare', 1, 'entrata', 'Pensione e sussidi', null, null, true, null, 'account_balance', '#1864AB', 2),
  ('2e899c71-a056-5b4c-bd13-27a07fff5514', null, 'c5ebe002-070e-5044-99d3-6e929d3e77bd', 'entrata.stato_welfare.prestazioni', 2, 'entrata', 'Pensione, assegni e sussidi', 'variabile_ricorrente', null, true, null, null, '#1864AB', 0),
  ('bb432e1f-e60b-5f48-967c-c9a5d59855a5', null, '2e899c71-a056-5b4c-bd13-27a07fff5514', 'entrata.stato_welfare.prestazioni.pensione', 3, 'entrata', 'Pensione', 'fissa', null, true, null, null, '#1864AB', 0),
  ('4f11536d-b040-55f6-9901-f9e98727e51d', null, '2e899c71-a056-5b4c-bd13-27a07fff5514', 'entrata.stato_welfare.prestazioni.assegno_unico', 3, 'entrata', 'Assegno unico', 'fissa', null, true, null, null, '#1864AB', 1),
  ('f6cafa49-baaa-5e01-987d-e95cf7b6b345', null, '2e899c71-a056-5b4c-bd13-27a07fff5514', 'entrata.stato_welfare.prestazioni.indennita_naspi_malattia_maternita', 3, 'entrata', 'Indennità (NASpI, malattia, maternità)', 'variabile_ricorrente', null, true, null, null, '#1864AB', 2),
  ('17c4a406-62c4-5983-a3a4-46a9cd15c407', null, '2e899c71-a056-5b4c-bd13-27a07fff5514', 'entrata.stato_welfare.prestazioni.bonus_statali', 3, 'entrata', 'Bonus statali', 'variabile', null, true, null, null, '#1864AB', 3),
  ('1a8d6c6a-b87e-543d-ad4e-5892a351c65b', null, null, 'entrata.personale', 1, 'entrata', 'Altro e personale', null, null, true, null, 'volunteer_activism', '#F08C00', 3),
  ('670a67ee-a2fc-5a1c-bb3f-a8db0873f10d', null, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b', 'entrata.personale.regali', 2, 'entrata', 'Regali e mance', 'variabile', null, true, null, null, '#F08C00', 0),
  ('238e9bca-2255-58c0-ade7-726301a0e0a8', null, '670a67ee-a2fc-5a1c-bb3f-a8db0873f10d', 'entrata.personale.regali.regali_ricevuti', 3, 'entrata', 'Regali ricevuti', 'variabile', null, true, null, null, '#F08C00', 0),
  ('8a6264a8-7da7-54b5-8959-9ba55ebcf90a', null, '670a67ee-a2fc-5a1c-bb3f-a8db0873f10d', 'entrata.personale.regali.mance', 3, 'entrata', 'Mance', 'variabile', null, true, null, null, '#F08C00', 1),
  ('5b7e77ae-1050-57c1-97a0-681001fcc2f2', null, '670a67ee-a2fc-5a1c-bb3f-a8db0873f10d', 'entrata.personale.regali.paghetta', 3, 'entrata', 'Paghetta', 'variabile', null, true, null, null, '#F08C00', 2),
  ('f7af1be3-7a21-5c06-83f2-4f30604a956e', null, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b', 'entrata.personale.rimborsi', 2, 'entrata', 'Rimborsi, cashback e prestiti ricevuti', 'variabile', null, true, null, null, '#F08C00', 1),
  ('815cd0c1-6c1a-589c-bf07-9fc08b5e207a', null, 'f7af1be3-7a21-5c06-83f2-4f30604a956e', 'entrata.personale.rimborsi.rimborsi_fiscali_730', 3, 'entrata', 'Rimborsi fiscali (730)', 'variabile', null, true, null, null, '#F08C00', 0),
  ('e1057df5-e0ff-53dd-953a-b443d58320e1', null, 'f7af1be3-7a21-5c06-83f2-4f30604a956e', 'entrata.personale.rimborsi.ticket_e_spese_sanitarie_rimborsate', 3, 'entrata', 'Ticket e spese sanitarie rimborsate', 'variabile', null, true, null, null, '#F08C00', 1),
  ('080687b0-5304-5bc6-8230-e53ecc7fb338', null, 'f7af1be3-7a21-5c06-83f2-4f30604a956e', 'entrata.personale.rimborsi.cashback_e_premi', 3, 'entrata', 'Cashback e premi', 'variabile', null, true, null, null, '#F08C00', 2),
  ('c2177cb9-ecbd-5a7d-aad3-add5278bb5b9', null, 'f7af1be3-7a21-5c06-83f2-4f30604a956e', 'entrata.personale.rimborsi.rimborsi_da_amici_e_parenti', 3, 'entrata', 'Rimborsi da amici e parenti', 'variabile', null, true, null, null, '#F08C00', 3),
  ('67e17ecf-5915-501c-985d-3586c49d930e', null, 'f7af1be3-7a21-5c06-83f2-4f30604a956e', 'entrata.personale.rimborsi.prestiti_ricevuti', 3, 'entrata', 'Prestiti ricevuti', 'variabile', null, true, null, null, '#F08C00', 4),
  ('1de14e12-6396-53e7-8b3e-008ba28f7040', null, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b', 'entrata.personale.famiglia', 2, 'entrata', 'Famiglia e coppia', 'variabile_ricorrente', null, true, null, null, '#F08C00', 2),
  ('08211481-fe1c-56ce-9540-a9f139fb2654', null, '1de14e12-6396-53e7-8b3e-008ba28f7040', 'entrata.personale.famiglia.versamento_sul_conto_cointestato', 3, 'entrata', 'Versamento sul conto cointestato', 'variabile_ricorrente', null, true, null, null, '#F08C00', 0),
  ('8f80f458-6d79-5dee-80c4-e3dadc2d4893', null, '1de14e12-6396-53e7-8b3e-008ba28f7040', 'entrata.personale.famiglia.mantenimento_ricevuto', 3, 'entrata', 'Mantenimento ricevuto', 'fissa', null, true, null, null, '#F08C00', 1),
  ('e621c996-98a5-5b3e-8b7a-a21561c34c9a', null, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b', 'entrata.personale.varie', 2, 'entrata', 'Varie', 'variabile', null, true, null, null, '#F08C00', 3),
  ('af76594a-e5a3-564e-a860-a10aeab42313', null, 'e621c996-98a5-5b3e-8b7a-a21561c34c9a', 'entrata.personale.varie.vincite', 3, 'entrata', 'Vincite', 'variabile', null, true, null, null, '#F08C00', 0),
  ('d9c74d25-e50f-5612-b1a9-bf0454e0f673', null, 'e621c996-98a5-5b3e-8b7a-a21561c34c9a', 'entrata.personale.varie.vendita_oggetti_usati', 3, 'entrata', 'Vendita oggetti usati', 'variabile', null, true, null, null, '#F08C00', 1),
  ('0c85e950-5f1a-5c63-a31f-08d335728199', null, 'e621c996-98a5-5b3e-8b7a-a21561c34c9a', 'entrata.personale.varie.rettifica_saldo', 3, 'entrata', 'Rettifica saldo', 'variabile', null, true, null, null, '#F08C00', 2),
  ('8410bf43-4858-5cb8-9e0c-4ff0ead344bb', null, 'e621c996-98a5-5b3e-8b7a-a21561c34c9a', 'entrata.personale.varie.varie', 3, 'entrata', 'Varie', 'variabile', null, true, null, null, '#F08C00', 3)
on conflict (chiave) do update set nome = excluded.nome, natura = excluded.natura,
  necessita = excluded.necessita, conta_come_spesa = excluded.conta_come_spesa,
  rif_730 = excluded.rif_730, icona = excluded.icona, colore = excluded.colore,
  ordine = excluded.ordine;

-- Categorie tolte o spostate ("spostate" in tassonomia/categorie.json): quello che le usa
-- passa alla nuova, poi la vecchia viene cancellata.
do $$
declare m record;
begin
  for m in select * from (values
    ('16ee7b60-c379-51f8-ac2d-c9ed56a25677'::uuid, '8d4b9645-be58-5f5e-a139-83dd5294ee0f'::uuid),
    ('3e998e00-40c5-5676-adee-12b57b48fc1d'::uuid, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f'::uuid),
    ('780c7ff9-a52d-5b8f-9136-bd5bde8accb2'::uuid, '58921dfe-1ae7-5c3e-8729-b389f161341a'::uuid),
    ('a86e465b-f745-5ed5-86c4-8fb521dbda92'::uuid, '5cb69bce-d3a3-5e61-a66f-345a85e90341'::uuid),
    ('e49cd160-db25-58c5-801f-cf23df76fba1'::uuid, '12f3b880-b0b0-5958-b6cf-e69fb54e9644'::uuid),
    ('d2db4b13-42b1-5898-b793-9f3766c0c256'::uuid, 'b8d398f4-8686-537e-a1dc-b9d5ad84c1e9'::uuid),
    ('449f2d08-8b3b-57bd-b746-a615a466a719'::uuid, 'c019f26a-b6b5-5ac7-95e0-9fff281d7646'::uuid),
    ('8958acae-c7aa-5eb0-a490-80295a51439f'::uuid, 'a1786c20-b4d3-5e87-a8c6-cf0c5f782fe6'::uuid),
    ('b66d934d-ce9d-51ba-a0ad-3dbc20d075f6'::uuid, 'dda4d3b5-d69a-5860-8b18-6b6514d4b7bd'::uuid),
    ('c77a246f-39f6-5eed-b187-53057778e5e5'::uuid, 'f328515c-4ccc-53d8-ae69-ae8e1b083c75'::uuid),
    ('c6e63d16-08f3-54bf-a490-a79fd46f7732'::uuid, 'd513b890-8dc7-5dab-bede-58ad2f54f8bb'::uuid),
    ('3861724a-decb-5b81-adb0-89bcf4d18ae6'::uuid, '6a4115bc-1ca9-50ba-b8c4-0dfaa878d83f'::uuid),
    ('21d7ce6c-e212-573a-a36b-ecf99e73966b'::uuid, 'da3b44cd-9c9c-5e20-bb82-b1970945ad3b'::uuid),
    ('b5928a5d-b61d-5971-a3d7-777859ab236e'::uuid, '8fbac2d5-be34-56eb-9683-2eeff0b30ad0'::uuid),
    ('54d47974-c2cf-5aab-bc80-17a5c1428109'::uuid, '29388dd6-83e8-5a8e-ba1d-a04b268f4d73'::uuid),
    ('214f65e8-33ee-5dcd-8881-83d0002177a4'::uuid, '05ec5344-16f0-50fc-816f-a7120a2d200c'::uuid),
    ('5420d745-b7f0-5f3a-8e0d-9de5d5fea4e1'::uuid, '4f5e0a25-f14c-5481-82c2-6d48ca6ecd6a'::uuid),
    ('35395207-426b-5f4e-976a-1fb2426e1f5f'::uuid, '62190ce2-362a-53a1-8f17-e9b36312402d'::uuid),
    ('a35aea85-632a-52ac-8775-331d2fcf59c4'::uuid, '9d6df0c8-fe43-52af-a216-b2b536d634e4'::uuid),
    ('4adb6d4f-6ca2-5a10-bacf-83a3f3ffb33b'::uuid, 'a5d0ef12-9034-5fc5-8c71-fb1f4ce16500'::uuid),
    ('3b878716-c6cd-5bbf-86e4-246bd1cf370f'::uuid, '870f73c2-ca46-5a29-a02e-8b494daa9429'::uuid),
    ('442c965e-f130-52ca-9bb2-ede47712d1f9'::uuid, '96d8bc8b-0eff-507a-ba38-1316418dc94a'::uuid),
    ('c0cf1e56-d2e8-5de7-b4f8-33699e9180db'::uuid, 'c2d79536-74a6-556d-bd4a-e09626d0b9dc'::uuid),
    ('6da48148-8178-5b31-aa03-b8a192af8069'::uuid, 'd9c74d25-e50f-5612-b1a9-bf0454e0f673'::uuid),
    ('f86caa1e-0419-5734-bf9a-0354da4e1392'::uuid, '815cd0c1-6c1a-589c-bf07-9fc08b5e207a'::uuid),
    ('5ec3f606-6e92-52ef-870d-a42a8b8d3548'::uuid, 'f6cafa49-baaa-5e01-987d-e95cf7b6b345'::uuid),
    ('7fdf9509-29b7-5cd6-aa81-b2bbfd8fd82c'::uuid, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b'::uuid),
    ('61923b30-191d-5c89-b210-e7ab70f4f409'::uuid, '1de14e12-6396-53e7-8b3e-008ba28f7040'::uuid),
    ('1ae4f563-314a-5792-99fe-d3e43dfd5740'::uuid, '238e9bca-2255-58c0-ade7-726301a0e0a8'::uuid),
    ('3eccd0a3-850f-59b7-97aa-9932dbf20a6d'::uuid, '08211481-fe1c-56ce-9540-a9f139fb2654'::uuid),
    ('c102f11b-3621-530e-bc31-a4703c6c7356'::uuid, '5b7e77ae-1050-57c1-97a0-681001fcc2f2'::uuid),
    ('70f2ae29-1a29-5991-b588-ff35879ace16'::uuid, '8f80f458-6d79-5dee-80c4-e3dadc2d4893'::uuid),
    ('1f8dd296-e213-517e-99a8-380e6165c1e9'::uuid, '1a8d6c6a-b87e-543d-ad4e-5892a351c65b'::uuid),
    ('d097b47a-5fc7-57c8-9482-af7646a95708'::uuid, 'e621c996-98a5-5b3e-8b7a-a21561c34c9a'::uuid),
    ('cf560de0-fa18-5426-afae-e5accb6c98c4'::uuid, 'c2177cb9-ecbd-5a7d-aad3-add5278bb5b9'::uuid),
    ('ade0f4d9-00e2-5c73-a03b-9fafb38706c8'::uuid, '080687b0-5304-5bc6-8230-e53ecc7fb338'::uuid),
    ('dc1bad20-6924-5f55-b3ca-e21bdbd7bb57'::uuid, 'af76594a-e5a3-564e-a860-a10aeab42313'::uuid),
    ('f1dc81ab-76f5-5158-b70b-079c87ad8467'::uuid, 'd9c74d25-e50f-5612-b1a9-bf0454e0f673'::uuid),
    ('b79c381c-958c-5a08-b27e-19164828b41f'::uuid, '8410bf43-4858-5cb8-9e0c-4ff0ead344bb'::uuid),
    ('d86bb5d3-2d2b-578c-a1db-8cc5258c5465'::uuid, 'b959b43c-0c34-505b-ad9e-b99eaff9f584'::uuid),
    ('250ed2ee-1480-5223-8fa5-6be1560f0dd5'::uuid, '38409c29-657e-5653-8435-0e61e47b81a2'::uuid),
    ('db350a79-4e1b-57b8-b64b-a4531b06e6ea'::uuid, '79656232-5c01-5624-a25b-54eb93a3fa75'::uuid),
    ('f8462dcf-fef2-577e-85da-abf4b64816f9'::uuid, 'b167f3f0-6530-5677-8eca-5cebc3fba855'::uuid),
    ('a82a91f8-aa3d-5ec3-b50c-146bec276d7a'::uuid, 'c9b07eca-ef4e-5ab5-86e7-129a9a5c8882'::uuid),
    ('5987a312-9ad1-53e3-a96f-14146448a3cb'::uuid, 'b959b43c-0c34-505b-ad9e-b99eaff9f584'::uuid),
    ('01a8d2ba-513a-5c30-a6c1-8568931d15bf'::uuid, 'f07f14f0-dfd6-5073-9298-3e34dbd1ef70'::uuid),
    ('b17a3622-db92-5a8f-9874-2c19a1f0caa0'::uuid, 'f07f14f0-dfd6-5073-9298-3e34dbd1ef70'::uuid),
    ('eb230e54-a548-586c-a9ab-2ab455a2188a'::uuid, 'f07f14f0-dfd6-5073-9298-3e34dbd1ef70'::uuid),
    ('01587c4d-c755-5cb7-b44f-1350a05bf2e3'::uuid, 'f07f14f0-dfd6-5073-9298-3e34dbd1ef70'::uuid),
    ('1ecc4566-11ae-5222-a501-fcb0794838ec'::uuid, '1119e6c5-a888-55e9-ad58-dd0c1641af58'::uuid),
    ('747dfb1f-6d3e-5ecf-9eac-87e5b185511c'::uuid, '4ec34749-4f0f-51b8-8ccd-1f72635b52ed'::uuid),
    ('3de5c543-de40-566d-8cb6-20df73d2d613'::uuid, '4ec34749-4f0f-51b8-8ccd-1f72635b52ed'::uuid),
    ('45a2a85a-76f6-54e4-9bfa-db0d7c70b42c'::uuid, 'a635875d-cfef-53e3-89cb-bf4a4b6d7168'::uuid)
  ) as v (vecchia, nuova) loop
    update public.transaction_splits set category_id = m.nuova where category_id = m.vecchia;
    update public.recurrences set category_id = m.nuova where category_id = m.vecchia;
    update public.payees set categoria_predefinita = m.nuova where categoria_predefinita = m.vecchia;
    update public.budget_lines b set category_id = m.nuova where b.category_id = m.vecchia
      and not exists (select 1 from public.budget_lines x
                      where x.budget_id = b.budget_id and x.category_id = m.nuova);
    update public.rules set azioni = jsonb_set(azioni, '{category_id}', to_jsonb(m.nuova::text))
      where azioni ->> 'category_id' = m.vecchia::text;
    update public.categories set parent_id = m.nuova where parent_id = m.vecchia and space_id is not null;
    update public.categories set deleted_at = now() where id = m.vecchia and deleted_at is null;
  end loop;
end $$;

commit;
