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
  assert (select count(*) from public.bank_connections) = 0, 'un utente vede i collegamenti';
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
\echo 'Banca: tutti i controlli superati.'
