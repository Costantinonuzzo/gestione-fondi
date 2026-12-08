-- =============================================================================
-- Script di manutenzione: svuota tutto il progetto, utenti compresi.
-- Gira per ultimo (cancella i dati degli scenari precedenti).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '80. Svuotare tutto il progetto, utenti compresi'
reset role;
-- un movimento con categoria, etichetta e voce di coppia sul cointestato
do $$
declare
  conto record;
  movimento uuid := gen_random_uuid();
  etichetta uuid := gen_random_uuid();
begin
  select a.id, a.space_id, s.owner_id into conto
  from public.accounts a join public.spaces s on s.id = a.space_id
  where s.tipo = 'condiviso' limit 1;
  insert into public.transactions (id, space_id, account_id, data, importo_cent, importo_eur_cent, tipo, stato)
  values (movimento, conto.space_id, conto.id, current_date, -1000, -1000, 'uscita', 'registrato');
  insert into public.transaction_splits (space_id, transaction_id, category_id, importo_cent)
  values (conto.space_id, movimento,
          (select id from public.categories where space_id is null and livello = 3 limit 1), -1000);
  insert into public.tags (id, space_id, nome) values (etichetta, conto.space_id, 'prova');
  insert into public.transaction_tags (space_id, transaction_id, tag_id) values (conto.space_id, movimento, etichetta);
  insert into public.split_entries (space_id, transaction_id, tipo, user_id, importo_cent, data)
  values (conto.space_id, movimento, 'spesa_condivisa', conto.owner_id, 1000, current_date);
end $$;
select count(*) as sistema from public.categories where space_id is null \gset
do $$ begin
  assert (select count(*) from auth.users) > 0, 'scenario senza utenti';
  assert (select count(*) from public.bank_connections) > 0, 'scenario senza collegamenti';
  assert (select count(*) from public.transactions) > 0, 'scenario senza movimenti';
end $$;

\ir ../manutenzione/svuota_tutto.sql

do $$
declare t text; n bigint;
begin
  foreach t in array array['profiles', 'spaces', 'space_members', 'space_invites', 'accounts',
      'category_overrides', 'payees', 'recurrences', 'bill_readings', 'transactions',
      'transaction_splits', 'tags', 'transaction_tags', 'attachments', 'import_batches', 'rules',
      'budgets', 'budget_lines', 'goals', 'goal_contributions', 'insights', 'audit_log',
      'bank_connections', 'split_entries', 'friend_loans', 'warranties', 'trips'] loop
    execute format('select count(*) from public.%I', t) into n;
    assert n = 0, format('restano righe in %s', t);
  end loop;
  assert (select count(*) from auth.users) = 0, 'restano utenti';
  assert (select count(*) from public.categories where space_id is not null) = 0, 'restano categorie personali';
end $$;
select :sistema = (select count(*) from public.categories where space_id is null) as categorie_intatte \gset
\if :categorie_intatte
\else
  \echo 'Le categorie di sistema sono cambiate'
  select 1/0;
\endif

-- dopo lo svuotamento ci si registra di nuovo: profilo e spazio personale ripartono
insert into auth.users (id, email) values ('33333333-3333-3333-3333-333333333333', 'nuovo@esempio.it');
do $$ begin
  assert (select count(*) from public.spaces where tipo = 'personale') = 1, 'spazio personale non ricreato';
  assert (select count(*) from public.profiles) = 1, 'profilo non ricreato';
end $$;
\echo 'Svuotamento completo: tutti i controlli superati.'
