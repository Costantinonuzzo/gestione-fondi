-- =============================================================================
-- Scontrini: file nel bucket "scontrini" visibili solo ai membri dello spazio.
-- Gira dopo 10_scenario_coppia.sql (Marco e Giulia nello spazio Coppia, Luca ospite).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\set coppia '''aaaaaaaa-0000-0000-0000-000000000001'''

\echo '50. Scontrini nello storage'
reset role;
do $$ begin
  assert (select not public from storage.buckets where id = 'scontrini'), 'il bucket deve essere privato';
end $$;

-- Marco allega lo scontrino di un movimento della Coppia
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
insert into public.attachments (id, space_id, transaction_id, percorso, mime, dimensione_byte)
values ('eeeeeeee-0000-0000-0000-000000000001', :coppia, 'cccccccc-0000-0000-0000-000000000003',
        'aaaaaaaa-0000-0000-0000-000000000001/cccccccc-0000-0000-0000-000000000003/eeeeeeee-0000-0000-0000-000000000001.jpg',
        'image/jpeg', 1234);
insert into storage.objects (bucket_id, name)
values ('scontrini', 'aaaaaaaa-0000-0000-0000-000000000001/cccccccc-0000-0000-0000-000000000003/eeeeeeee-0000-0000-0000-000000000001.jpg');
do $$ declare bloccato boolean; begin
  -- percorso fuori dalla cartella dello spazio
  bloccato := false;
  begin
    insert into public.attachments (space_id, transaction_id, percorso)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'cccccccc-0000-0000-0000-000000000003', 'altro/x.jpg');
  exception when check_violation then bloccato := true; end;
  assert bloccato, 'allegato con percorso di un altro spazio accettato';
  -- file in una cartella che non e' uno spazio di Marco
  bloccato := false;
  begin
    insert into storage.objects (bucket_id, name)
    values ('scontrini', '99999999-9999-9999-9999-999999999999/x/y.jpg');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'file caricato nello spazio di altri';
  bloccato := false;
  begin
    insert into storage.objects (bucket_id, name) values ('scontrini', 'senza-spazio.jpg');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'file caricato fuori dalle cartelle degli spazi';
end $$;
reset role;

-- Giulia lo vede; Luca (ospite) lo vede ma non puo' caricare ne' cancellare
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from storage.objects where bucket_id = 'scontrini') = 1, 'Giulia non vede lo scontrino';
  assert (select count(*) from public.attachments) = 1, 'Giulia non vede l''allegato';
end $$;
reset role;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; n int; begin
  assert (select count(*) from storage.objects) = 1, 'l''ospite deve vedere lo scontrino';
  begin
    insert into storage.objects (bucket_id, name)
    values ('scontrini', 'aaaaaaaa-0000-0000-0000-000000000001/cccccccc-0000-0000-0000-000000000003/z.jpg');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'l''ospite ha caricato uno scontrino';
  delete from storage.objects where bucket_id = 'scontrini';
  get diagnostics n = row_count;
  assert n = 0, 'l''ospite ha cancellato uno scontrino';
end $$;
reset role;

-- un estraneo non vede nulla
insert into auth.users (id, email) values ('55555555-5555-5555-5555-555555555555', 'estraneo@example.com');
select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from storage.objects) = 0, 'un estraneo vede gli scontrini';
end $$;
reset role;

-- Marco lo cancella
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', false) as _claims \gset
set role authenticated;
delete from storage.objects where bucket_id = 'scontrini';
reset role;
do $$ begin
  assert (select count(*) from storage.objects) = 0, 'Marco non ha cancellato lo scontrino';
end $$;
\echo 'Scontrini: tutti i controlli superati.'
