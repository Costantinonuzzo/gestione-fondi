-- =============================================================================
-- Script di manutenzione: svuota i movimenti e tiene utenti, spazi e conti.
-- Gira per ultimo (cancella i dati degli scenari precedenti).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '70. Svuotare i movimenti senza toccare utenti, spazi, conti e banca'
reset role;
select count(*) as utenti from auth.users \gset
select count(*) as spazi from public.spaces \gset
select count(*) as conti from public.accounts \gset
select count(*) as collegamenti from public.bank_connections \gset
update public.bank_connections set ultimo_aggiornamento = now();
do $$ begin
  assert (select count(*) from public.transactions) > 0, 'scenario senza movimenti';
end $$;

\ir ../manutenzione/svuota_movimenti.sql

do $$ begin
  assert (select count(*) from public.transactions) = 0, 'restano movimenti';
  assert (select count(*) from public.transaction_splits) = 0, 'restano righe di categoria';
  assert (select count(*) from public.import_batches) = 0, 'restano import';
  assert (select count(*) from public.split_entries where transaction_id is not null) = 0, 'restano voci di coppia';
  assert (select count(*) from public.accounts where saldo_iniziale_cent <> 0) = 0, 'saldi non azzerati';
  assert (select count(*) from public.bank_connections where ultimo_aggiornamento is not null) = 0,
         'la banca non rileggera'' lo storico';
end $$;
select :utenti = (select count(*) from auth.users)
   and :spazi = (select count(*) from public.spaces)
   and :conti = (select count(*) from public.accounts)
   and :collegamenti = (select count(*) from public.bank_connections) as intatti \gset
\if :intatti
\else
  \echo 'Utenti, spazi, conti o collegamenti cambiati'
  select 1/0;
\endif
\echo 'Svuotamento: tutti i controlli superati.'
