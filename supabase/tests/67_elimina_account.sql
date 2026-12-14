-- =============================================================================
-- Cancellazione dell'account: gli stessi passi SQL della funzione Edge
-- "elimina-account", eseguiti come service_role. Anna condivide lo spazio Casa
-- con Bruno e cancella il suo account: Casa passa a Bruno, il personale di Anna
-- sparisce, i riferimenti ad Anna si azzerano e la riga in auth.users si puo'
-- togliere senza violare vincoli. Scenario a parte: Marco, Giulia e Luca restano.
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '67. Cancellazione dell''account'
\set anna  '''66666666-6666-6666-6666-666666666666'''
\set bruno '''77777777-7777-7777-7777-777777777777'''
\set casa  '''aaaaaaaa-0000-0000-0000-000000000067'''
\set contocasa '''bbbbbbbb-0000-0000-0000-000000000067'''

reset role;
create temp table utenti_prima as select count(*) as n from auth.users;
insert into auth.users (id, email) values (:anna, 'anna@example.com'), (:bruno, 'bruno@example.com');

-- Anna crea Casa, invita Bruno, registra un conto e un movimento, lascia un invito in sospeso
select set_config('request.jwt.claims', '{"sub":"66666666-6666-6666-6666-666666666666","email":"anna@example.com"}', false) as _claims \gset
set role authenticated;
insert into public.spaces (id, nome, tipo, owner_id) values (:casa, 'Casa', 'condiviso', :anna);
insert into public.space_invites (space_id, email, ruolo, invited_by, token)
  values (:casa, 'bruno@example.com', 'owner', :anna, 'tok-bruno');
insert into public.space_invites (space_id, email, invited_by) values (:casa, 'terzo@example.com', :anna);
insert into public.accounts (id, space_id, nome, tipo, created_by)
  values (:contocasa, :casa, 'Conto casa', 'corrente', :anna);
insert into public.transactions (space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent, descrizione, pagato_da, created_by)
  values (:casa, :contocasa, 'uscita', 'registrato', '2026-12-01', -5000, -5000, 'Spesa di Anna', :anna, :anna);
insert into public.friend_loans (space_id, persona, importo_cent, data, created_by)
  values (:casa, 'Carla', 2000, '2026-12-02', :anna);
insert into public.split_entries (space_id, tipo, user_id, importo_cent, data, descrizione, created_by)
  values (:casa, 'spesa_condivisa', :anna, 6000, '2026-12-01', 'Spesa condivisa pagata da Anna', :anna);

-- nessuno aggiunge piu' persone a mano: si entra solo con un invito
do $$ declare bloccato boolean := false; begin
  begin
    insert into public.space_members (space_id, user_id, ruolo)
      values ('aaaaaaaa-0000-0000-0000-000000000067', '77777777-7777-7777-7777-777777777777', 'member');
  exception when others then bloccato := true; end;
  assert bloccato, 'un owner non deve poter aggiungere membri senza invito';
end $$;

reset role;
select set_config('request.jwt.claims', '{"sub":"77777777-7777-7777-7777-777777777777","email":"bruno@example.com"}', false) as _claims \gset
set role authenticated;
select public.accetta_invito('tok-bruno') is not null as invito_accettato \gset
-- Bruno paga una spesa condivisa e pareggia qualcosa verso Anna
insert into public.split_entries (space_id, tipo, user_id, importo_cent, data, descrizione, created_by)
  values (:casa, 'spesa_condivisa', :bruno, 4000, '2026-12-03', 'Spesa condivisa pagata da Bruno', :bruno);
insert into public.split_entries (space_id, tipo, user_id, verso_user_id, importo_cent, data, created_by)
  values (:casa, 'pareggio', :bruno, :anna, 1000, '2026-12-04', :bruno);
reset role;

-- ---------------------------------------------------------------------------
-- Anna ha una foto di scontrino nel suo spazio personale e una in Casa
select id as personale from public.spaces
 where owner_id = '66666666-6666-6666-6666-666666666666' and tipo = 'personale' \gset
insert into public.accounts (id, space_id, nome, tipo)
  values ('bbbbbbbb-1111-0000-0000-000000000067', :'personale', 'Personale', 'corrente');
insert into public.transactions (id, space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent)
  values ('cccccccc-1111-0000-0000-000000000067', :'personale', 'bbbbbbbb-1111-0000-0000-000000000067',
          'uscita', 'registrato', '2026-12-01', -100, -100);
insert into public.attachments (space_id, transaction_id, percorso)
  values (:'personale', 'cccccccc-1111-0000-0000-000000000067',
          :'personale' || '/cccccccc-1111-0000-0000-000000000067/foto.jpg');
insert into public.attachments (space_id, transaction_id, percorso)
  select :casa, id, :casa || '/' || id || '/foto.jpg' from public.transactions where space_id = :casa;

-- gli utenti non possono chiamare le funzioni di cancellazione, neppure per se'
select set_config('request.jwt.claims', '{"sub":"66666666-6666-6666-6666-666666666666","email":"anna@example.com"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  begin
    perform public.elimina_dati_account('77777777-7777-7777-7777-777777777777');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'un utente non deve poter cancellare i dati di un altro';
  bloccato := false;
  begin
    perform public.file_account_da_eliminare('66666666-6666-6666-6666-666666666666');
  exception when insufficient_privilege then bloccato := true; end;
  assert bloccato, 'un utente non deve poter chiamare file_account_da_eliminare';
end $$;
reset role;

-- I passi della funzione Edge, con la chiave segreta (service_role)
set role service_role;
do $$ begin
  assert (select count(*) from public.spaces where owner_id = '66666666-6666-6666-6666-666666666666') = 2,
    'Anna deve avere il personale e Casa';
end $$;
-- 1. le foto da togliere dallo Storage: solo quelle del personale (Casa resta a Bruno)
create temp table file_anna as
  select * from public.file_account_da_eliminare('66666666-6666-6666-6666-666666666666') as percorso;
do $$ begin
  assert (select count(*) from file_anna) = 1, 'deve esserci solo la foto del personale';
  assert (select percorso from file_anna) like '%/cccccccc-1111-0000-0000-000000000067/foto.jpg', 'foto sbagliata';
end $$;
-- 2. tutti i passi sul database in una transazione
create temp table esiti as
  select 1 as giro, public.elimina_dati_account('66666666-6666-6666-6666-666666666666') as esito;
-- ripetere non fa danni
insert into esiti select 2, public.elimina_dati_account('66666666-6666-6666-6666-666666666666');
do $$ begin
  assert (select esito from esiti where giro = 1) = '{"spazi_eliminati": 1, "spazi_passati": 1}'::jsonb,
    'esito: ' || (select esito from esiti where giro = 1);
  assert (select esito from esiti where giro = 2) = '{"spazi_eliminati": 0, "spazi_passati": 0}'::jsonb,
    'ripetizione: ' || (select esito from esiti where giro = 2);
end $$;
reset role;
drop table file_anna;
drop table esiti;
-- 3. Auth toglie l'utente (qui a mano): profilo e appartenenze seguono a cascata
delete from auth.users where id = '66666666-6666-6666-6666-666666666666';

do $$ begin
  assert (select owner_id from public.spaces where id = 'aaaaaaaa-0000-0000-0000-000000000067')
    = '77777777-7777-7777-7777-777777777777', 'Casa non e'' passata a Bruno';
  assert (select ruolo from public.space_members where space_id = 'aaaaaaaa-0000-0000-0000-000000000067'
          and user_id = '77777777-7777-7777-7777-777777777777') = 'owner', 'Bruno non e'' owner di Casa';
  assert not exists (select 1 from public.profiles where id = '66666666-6666-6666-6666-666666666666'), 'profilo di Anna rimasto';
  assert not exists (select 1 from public.space_members where user_id = '66666666-6666-6666-6666-666666666666'), 'Anna ancora membro';
  assert not exists (select 1 from public.spaces where owner_id = '66666666-6666-6666-6666-666666666666'), 'spazi di Anna rimasti';
  assert (select count(*) from public.transactions where space_id = 'aaaaaaaa-0000-0000-0000-000000000067') = 1,
    'il movimento di Casa deve restare a Bruno';
  assert (select created_by is null and pagato_da is null from public.transactions
          where space_id = 'aaaaaaaa-0000-0000-0000-000000000067'), 'il movimento punta ancora ad Anna';
  assert not exists (select 1 from public.space_invites where space_id = 'aaaaaaaa-0000-0000-0000-000000000067'
          and email = 'terzo@example.com'), 'invito in sospeso di Anna rimasto';
  assert (select count(*) from auth.users) = (select n from utenti_prima) + 1, 'gli altri utenti e Bruno devono restare';
  assert (select count(*) from public.attachments where space_id = 'aaaaaaaa-0000-0000-0000-000000000067') = 1,
    'la foto di Casa deve restare a Bruno';
  assert (select count(*) from public.split_entries where space_id = 'aaaaaaaa-0000-0000-0000-000000000067') = 1
    and not exists (select 1 from public.split_entries where user_id = '66666666-6666-6666-6666-666666666666'
      or verso_user_id = '66666666-6666-6666-6666-666666666666'),
    'le spese condivise di Anna e i pareggi verso di lei devono sparire, quella di Bruno restare';
end $$;
drop table utenti_prima;
\echo 'Cancellazione account: tutti i controlli superati.'
