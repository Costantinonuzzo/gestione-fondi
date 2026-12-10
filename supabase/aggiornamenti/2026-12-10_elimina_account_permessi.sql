-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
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
