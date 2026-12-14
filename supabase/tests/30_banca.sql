-- =============================================================================
-- Collegamenti con le banche: invisibili agli utenti, solo la funzione li usa.
-- Gira dopo 10_scenario_coppia.sql (Marco, spazio Coppia, conto Revolut).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '30. Collegamenti PSD2 non accessibili agli utenti'
reset role;
insert into public.bank_connections (space_id, account_id, created_by, banca, paese, session_id)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001',
          '11111111-1111-1111-1111-111111111111', 'Revolut', 'IT', 'sessione-segreta');

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  -- nessun permesso sulla tabella (revoke): la lettura e' rifiutata del tutto
  begin
    perform count(*) from public.bank_connections;
  exception when insufficient_privilege then bloccato := true;
  end;
  assert bloccato, 'un utente vede i collegamenti';
  bloccato := false;
  begin
    insert into public.bank_connections (space_id, account_id, banca, paese)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'X', 'IT');
  exception when insufficient_privilege then bloccato := true;
  end;
  assert bloccato, 'un utente crea collegamenti';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.bank_connections) = 1, 'il collegamento non c''e''';
end $$;
\echo '30b. La funzione (service_role) legge spazi e conti e gestisce i collegamenti'
set role service_role;
do $$ declare nuovo uuid; begin
  assert (select count(*) from public.space_members
          where user_id = '11111111-1111-1111-1111-111111111111') > 0, 'la funzione non vede gli spazi';
  assert (select count(*) from public.accounts
          where id = 'bbbbbbbb-0000-0000-0000-000000000001') = 1, 'la funzione non vede il conto';
  insert into public.bank_connections (space_id, account_id, banca, paese)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'Revolut', 'LT')
    returning id into nuovo;
  update public.bank_connections set stato = 'revocato', updated_at = now() where id = nuovo;
  assert (select stato from public.bank_connections where id = nuovo) = 'revocato', 'aggiornamento non riuscito';
end $$;
reset role;
\echo 'Banca: tutti i controlli superati.'
