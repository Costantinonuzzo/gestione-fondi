-- =============================================================================
-- Soldi con gli amici: righe nello spazio personale, visibili solo a chi le scrive.
-- Gira dopo 10_scenario_coppia.sql (Marco e Giulia nello spazio Coppia, Luca ospite).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '65. Soldi con gli amici'
reset role;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
insert into public.friend_loans (space_id, persona, importo_cent, data, descrizione, promemoria, created_by)
select id, 'Luca', 4000, '2026-12-05', 'Cena', '2026-12-20', '11111111-1111-1111-1111-111111111111'
from public.spaces where tipo = 'personale' and owner_id = '11111111-1111-1111-1111-111111111111' limit 1;
insert into public.friend_loans (space_id, persona, importo_cent, data, created_by)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'Sara', -2500, '2026-12-06', '11111111-1111-1111-1111-111111111111');
update public.friend_loans set restituito_cent = 1000 where persona = 'Luca';
do $$ declare bloccato boolean; begin
  assert (select count(*) from public.friend_loans) = 2, 'Marco non vede i suoi prestiti';
  bloccato := false;
  begin
    insert into public.friend_loans (space_id, persona, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Zero', 0, '2026-12-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'importo zero accettato';
  bloccato := false;
  begin
    update public.friend_loans set restituito_cent = 5000 where persona = 'Luca';
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'restituito oltre il dovuto accettato';
  bloccato := false;
  begin
    insert into public.friend_loans (space_id, persona, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', '  ', 100, '2026-12-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'persona vuota accettata';
end $$;
reset role;

-- Giulia vede solo quello nello spazio di coppia, non il personale di Marco
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from public.friend_loans) = 1, 'Giulia vede i prestiti personali di Marco';
  assert (select persona from public.friend_loans) = 'Sara', 'Giulia deve vedere quello di coppia';
end $$;
reset role;

-- Luca (ospite) legge quello di coppia ma non scrive
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  assert (select count(*) from public.friend_loans) = 1, 'l''ospite deve leggere quello di coppia';
  begin
    insert into public.friend_loans (space_id, persona, importo_cent, data)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Ospite', 100, '2026-12-01');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'l''ospite ha scritto un prestito';
end $$;
reset role;
\echo 'Amici: tutti i controlli superati.'
