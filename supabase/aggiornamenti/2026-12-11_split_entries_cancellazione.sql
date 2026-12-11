-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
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
