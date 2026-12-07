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
