-- =============================================================================
-- Garanzie e viaggi: righe per spazio, controlli su date e importi.
-- Gira dopo 10_scenario_coppia.sql (Marco e Giulia nello spazio Coppia, Luca ospite).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '66. Garanzie e viaggi'
reset role;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
insert into public.warranties (space_id, prodotto, negozio, data_acquisto, scadenza, created_by)
select id, 'Lavatrice', 'Negozio di esempio', '2026-12-01', '2028-12-01', '11111111-1111-1111-1111-111111111111'
from public.spaces where tipo = 'personale' and owner_id = '11111111-1111-1111-1111-111111111111' limit 1;
insert into public.tags (id, space_id, nome)
  values ('dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'Viaggio a Londra');
insert into public.trips (space_id, nome, dal, al, budget_cent, valuta, tag_id, created_by)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'Londra', '2027-03-10', '2027-03-14', 150000, 'GBP',
          'dddddddd-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111');
do $$ declare bloccato boolean; begin
  assert (select count(*) from public.warranties) = 1, 'Marco non vede la sua garanzia';
  assert (select count(*) from public.trips) = 1, 'Marco non vede il viaggio';
  bloccato := false;
  begin
    insert into public.warranties (space_id, prodotto, data_acquisto, scadenza)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Tv', '2026-12-01', '2026-11-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'garanzia che scade prima dell''acquisto accettata';
  bloccato := false;
  begin
    insert into public.trips (space_id, nome, dal, al)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Al contrario', '2027-03-10', '2027-03-01');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'viaggio che finisce prima di iniziare accettato';
  bloccato := false;
  begin
    insert into public.trips (space_id, nome, dal, al, budget_cent)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Gratis', '2027-03-10', '2027-03-11', 0);
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'budget zero accettato';
  bloccato := false;
  begin
    insert into public.trips (space_id, nome, dal, al, valuta, cambio)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Cambio zero', '2027-03-10', '2027-03-11', 'USD', 0);
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'cambio zero accettato';
end $$;
reset role;

-- Giulia vede il viaggio di coppia ma non la garanzia personale di Marco
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from public.warranties) = 0, 'Giulia vede le garanzie personali di Marco';
  assert (select count(*) from public.trips) = 1, 'Giulia deve vedere il viaggio di coppia';
end $$;
reset role;

-- Luca (ospite) legge ma non scrive
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  assert (select count(*) from public.trips) = 1, 'l''ospite deve leggere il viaggio';
  begin
    insert into public.trips (space_id, nome, dal, al)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Ospite', '2027-01-01', '2027-01-02');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'l''ospite ha scritto un viaggio';
end $$;
reset role;
\echo 'Garanzie e viaggi: tutti i controlli superati.'
