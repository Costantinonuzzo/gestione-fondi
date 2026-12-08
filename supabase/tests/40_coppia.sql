-- =============================================================================
-- Divisione delle spese di coppia: voci nello spazio Coppia.
-- Gira dopo 10_scenario_coppia.sql (Marco e Giulia nello spazio Coppia, Luca ospite).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\set marco  '''11111111-1111-1111-1111-111111111111'''
\set giulia '''22222222-2222-2222-2222-222222222222'''
\set coppia '''aaaaaaaa-0000-0000-0000-000000000001'''

\echo '40. Voci della divisione di coppia'
reset role;
insert into auth.users (id, email) values ('44444444-4444-4444-4444-444444444444', 'altro@example.com');
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
-- nome nei bonifici e quota
update public.space_members set nome_banca = 'MARCO', quota_default = 60
  where space_id = :coppia and user_id = :marco;
insert into public.split_entries (space_id, tipo, user_id, importo_cent, data, descrizione, created_by)
  values (:coppia, 'spesa_condivisa', :marco, 4000, '2026-12-02', 'Cena', :marco);
insert into public.split_entries (space_id, tipo, user_id, verso_user_id, importo_cent, data, created_by)
  values (:coppia, 'pareggio', :giulia, :marco, 2000, '2026-12-09', :marco);
do $$ declare bloccato boolean; begin
  -- persona estranea allo spazio
  bloccato := false;
  begin
    insert into public.split_entries (space_id, tipo, user_id, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'spesa_condivisa',
              '44444444-4444-4444-4444-444444444444', 100, '2026-12-01');
  exception when raise_exception then bloccato := true; end;
  assert bloccato, 'voce di una persona estranea accettata';
  -- pareggio verso se stessi
  bloccato := false;
  begin
    insert into public.split_entries (space_id, tipo, user_id, verso_user_id, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'pareggio', '11111111-1111-1111-1111-111111111111',
              '11111111-1111-1111-1111-111111111111', 100, '2026-12-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'pareggio verso se stessi accettato';
  -- importo non positivo
  bloccato := false;
  begin
    insert into public.split_entries (space_id, tipo, user_id, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'spesa_condivisa', '11111111-1111-1111-1111-111111111111', -5, '2026-12-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'importo negativo accettato';
end $$;
reset role;

-- Giulia vede le voci e il nome di Marco; Luca (ospite) legge ma non scrive
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from public.split_entries) = 2, 'Giulia non vede le voci di coppia';
  assert (select nome_banca from public.space_members
          where user_id = '11111111-1111-1111-1111-111111111111' and space_id = 'aaaaaaaa-0000-0000-0000-000000000001') = 'MARCO',
    'Giulia non vede il nome nei bonifici';
end $$;
reset role;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  assert (select count(*) from public.split_entries) = 2, 'l''ospite deve leggere le voci';
  begin
    insert into public.split_entries (space_id, tipo, user_id, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'spesa_condivisa', '33333333-3333-3333-3333-333333333333', 100, '2026-12-01');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'l''ospite ha scritto una voce';
end $$;
reset role;
\echo 'Coppia: tutti i controlli superati.'
