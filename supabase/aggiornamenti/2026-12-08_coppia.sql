-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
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
