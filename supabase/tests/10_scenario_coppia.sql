-- =============================================================================
-- Scenario: Marco e Giulia condividono il conto cointestato Revolut.
-- Luca e' un estraneo, poi diventa ospite in sola lettura.
-- Ogni controllo fallito interrompe lo script (ON_ERROR_STOP).
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\set marco  '''11111111-1111-1111-1111-111111111111'''
\set giulia '''22222222-2222-2222-2222-222222222222'''
\set luca   '''33333333-3333-3333-3333-333333333333'''
\set coppia '''aaaaaaaa-0000-0000-0000-000000000001'''
\set revolut '''bbbbbbbb-0000-0000-0000-000000000001'''
\set vault  '''bbbbbbbb-0000-0000-0000-000000000002'''

create or replace function pg_temp.cat(k text) returns uuid language sql as
$$ select id from public.categories where chiave = k $$;

-- ---------------------------------------------------------------------------
\echo '1. Registrazione: profilo e spazio personale automatici'
insert into auth.users (id, email) values
  (:marco, 'marco@example.com'), (:giulia, 'giulia@example.com'), (:luca, 'luca@example.com');
do $$ begin
  assert (select count(*) from public.profiles) = 3, 'profili non creati';
  assert (select count(*) from public.spaces where tipo = 'personale') = 3, 'spazi personali non creati';
  assert (select count(*) from public.space_members where ruolo = 'owner') = 3, 'owner non assegnati';
  assert (select count(*) from public.categories where space_id is null) = 325, 'tassonomia incompleta';
end $$;

-- ---------------------------------------------------------------------------
\echo '2. Marco crea lo spazio Coppia e invita Giulia'
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","email":"marco@example.com"}', false) as _claims \gset
set role authenticated;

insert into public.spaces (id, nome, tipo, owner_id) values (:coppia, 'Coppia', 'condiviso', :marco);
insert into public.space_invites (space_id, email, ruolo, invited_by, token)
  values (:coppia, 'giulia@example.com', 'owner', :marco, 'tok-giulia');

do $$ declare bloccato boolean := false; begin
  begin
    insert into public.spaces (nome, tipo, owner_id)
      values ('Secondo personale', 'personale', '11111111-1111-1111-1111-111111111111');
  exception when others then bloccato := true; end;
  assert bloccato, 'un utente non deve poter creare spazi personali a mano';
end $$;

reset role;
\echo '3. Giulia accetta l''invito'
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","email":"giulia@example.com"}', false) as _claims \gset
set role authenticated;
select public.accetta_invito('tok-giulia') is not null as invito_accettato \gset
do $$ begin
  assert (select count(*) from public.spaces) = 2, 'Giulia deve vedere solo il suo personale e Coppia';
end $$;

-- ---------------------------------------------------------------------------
reset role;
\echo '4. Marco registra conti e movimenti di novembre'
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","email":"marco@example.com"}', false) as _claims \gset
set role authenticated;

insert into public.accounts (id, space_id, nome, tipo, istituto, saldo_iniziale_cent, data_saldo_iniziale)
values (:revolut, :coppia, 'Revolut cointestato', 'corrente', 'Revolut', 100000, '2026-11-01'),
       (:vault,   :coppia, 'Salvadanaio Vacanze', 'salvadanaio', 'Revolut', 0, '2026-11-01');

-- conto personale di Marco (Giulia non deve vederlo)
insert into public.accounts (space_id, nome, tipo, istituto)
select id, 'Revolut personale Marco', 'corrente', 'Revolut'
from public.spaces where tipo = 'personale' and owner_id = :marco;

insert into public.transactions (id, space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent, descrizione, pagato_da) values
  ('cccccccc-0000-0000-0000-000000000001', :coppia, :revolut, 'entrata',   'registrato',  '2026-11-01',  150000,  150000, 'Versamento Marco', :marco),
  ('cccccccc-0000-0000-0000-000000000002', :coppia, :revolut, 'entrata',   'registrato',  '2026-11-01',  150000,  150000, 'Versamento Giulia', :giulia),
  ('cccccccc-0000-0000-0000-000000000003', :coppia, :revolut, 'uscita',    'registrato',  '2026-11-03',   -8540,   -8540, 'Esselunga', :marco),
  ('cccccccc-0000-0000-0000-000000000004', :coppia, :revolut, 'uscita',    'registrato',  '2026-11-05',  -90000,  -90000, 'Affitto novembre', :marco),
  ('cccccccc-0000-0000-0000-000000000005', :coppia, :revolut, 'uscita',    'registrato',  '2026-11-10',  -12000,  -12000, 'Carrefour', :giulia),
  ('cccccccc-0000-0000-0000-000000000006', :coppia, :revolut, 'giroconto', 'registrato',  '2026-11-15',  -20000,  -20000, 'Al salvadanaio', :marco),
  ('cccccccc-0000-0000-0000-000000000007', :coppia, :vault,   'giroconto', 'registrato',  '2026-11-15',   20000,   20000, 'Dal conto', :marco),
  ('cccccccc-0000-0000-0000-000000000008', :coppia, :revolut, 'rimborso',  'registrato',  '2026-11-20',    2000,    2000, 'Reso Esselunga', :marco),
  ('cccccccc-0000-0000-0000-000000000009', :coppia, :revolut, 'uscita',    'pianificato', '2026-12-02',   -5000,   -5000, 'Bolletta luce', null);

update public.transactions set giroconto_id = 'dddddddd-0000-0000-0000-000000000001'
 where id in ('cccccccc-0000-0000-0000-000000000006', 'cccccccc-0000-0000-0000-000000000007');

insert into public.transaction_splits (space_id, transaction_id, category_id, importo_cent) values
  (:coppia, 'cccccccc-0000-0000-0000-000000000001', pg_temp.cat('entrata.famiglia_entrate.trasferimenti_familiari.versamento_sul_conto_cointestato'), 150000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000002', pg_temp.cat('entrata.famiglia_entrate.trasferimenti_familiari.versamento_sul_conto_cointestato'), 150000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000003', pg_temp.cat('spesa.alimentari.spesa.supermercato'), -8540),
  (:coppia, 'cccccccc-0000-0000-0000-000000000004', pg_temp.cat('spesa.casa.abitazione.affitto'), -90000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000005', pg_temp.cat('spesa.alimentari.spesa.supermercato'), -6000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000005', pg_temp.cat('spesa.casa.prodotti_casa.detersivi'), -6000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000008', pg_temp.cat('spesa.alimentari.spesa.supermercato'), 2000),
  (:coppia, 'cccccccc-0000-0000-0000-000000000009', pg_temp.cat('spesa.casa.utenze.energia_elettrica'), -5000);

\echo '5. Saldi, flusso mensile e totali per categoria'
do $$ begin
  assert (select saldo_cent from public.v_saldi_conti where account_id = 'bbbbbbbb-0000-0000-0000-000000000001') = 271460,
    'saldo cointestato errato';
  assert (select pianificato_cent from public.v_saldi_conti where account_id = 'bbbbbbbb-0000-0000-0000-000000000001') = -5000,
    'pianificato errato';
  assert (select saldo_cent from public.v_saldi_conti where account_id = 'bbbbbbbb-0000-0000-0000-000000000002') = 20000,
    'saldo salvadanaio errato';
  assert (select entrate_cent from public.v_flusso_mensile where mese = '2026-11-01' and space_id = 'aaaaaaaa-0000-0000-0000-000000000001') = 300000,
    'entrate di novembre errate';
  assert (select uscite_cent from public.v_flusso_mensile where mese = '2026-11-01' and space_id = 'aaaaaaaa-0000-0000-0000-000000000001') = 108540,
    'uscite di novembre errate (il giroconto non e'' una spesa, il reso la riduce)';
  assert (select risparmio_netto_cent from public.v_flusso_mensile where mese = '2026-11-01' and space_id = 'aaaaaaaa-0000-0000-0000-000000000001') = 191460,
    'risparmio netto errato';
  assert (select totale_cent from public.v_totali_mensili_categoria
          where mese = '2026-11-01' and sottocategoria_nome = 'Supermercato') = 12540,
    'totale supermercato errato';
  assert (select count(*) from public.v_totali_mensili_categoria
          where mese = '2026-11-01' and macro_nome = 'Casa') = 2,
    'Casa deve avere Affitto e Detersivi';
  assert (select count(*) from public.v_controllo_split) = 0, 'split incoerenti';
end $$;

\echo '6. Marco non puo'' usare il suo conto personale nello spazio Coppia'
do $$ declare bloccato boolean := false; begin
  begin
    insert into public.transactions (space_id, account_id, tipo, data, importo_cent, importo_eur_cent)
    select 'aaaaaaaa-0000-0000-0000-000000000001', a.id, 'uscita', '2026-11-11', -100, -100
    from public.accounts a where a.nome = 'Revolut personale Marco';
  exception when others then bloccato := true; end;
  assert bloccato, 'conto di un altro spazio accettato';
end $$;

-- ---------------------------------------------------------------------------
reset role;
\echo '7. Giulia vede il cointestato ma non il conto personale di Marco, e puo'' scrivere'
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","email":"giulia@example.com"}', false) as _claims \gset
set role authenticated;
do $$ begin
  assert (select count(*) from public.accounts) = 2, 'Giulia deve vedere solo i 2 conti di Coppia';
  assert (select count(*) from public.transactions) = 9, 'Giulia deve vedere i 9 movimenti di Coppia';
  assert (select count(*) from public.profiles) = 2, 'Giulia vede solo il suo profilo e quello di Marco';
  assert (select count(*) from public.audit_log) > 0, 'storico modifiche vuoto';
end $$;
insert into public.transactions (id, space_id, account_id, tipo, data, importo_cent, importo_eur_cent, descrizione, pagato_da)
values ('cccccccc-0000-0000-0000-000000000010', :coppia, :revolut, 'uscita', '2026-11-22', -3550, -3550, 'Pizzeria', :giulia);
do $$ begin
  assert (select count(*) from public.v_controllo_split) = 1, 'movimento senza categoria non segnalato';
end $$;
insert into public.transaction_splits (space_id, transaction_id, category_id, importo_cent)
values (:coppia, 'cccccccc-0000-0000-0000-000000000010', pg_temp.cat('spesa.ristorazione.pasti_fuori.pizzeria'), -3550);
do $$ begin
  assert (select count(*) from public.v_controllo_split) = 0, 'split non riconosciuto';
end $$;

-- ---------------------------------------------------------------------------
reset role;
\echo '8. Luca, estraneo, non vede e non scrive nulla di Coppia'
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","email":"luca@example.com"}', false) as _claims \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  assert (select count(*) from public.transactions) = 0, 'Luca vede movimenti altrui';
  assert (select count(*) from public.accounts) = 0, 'Luca vede conti altrui';
  assert (select count(*) from public.categories) = 325, 'Luca deve vedere solo le categorie di sistema';
  begin
    insert into public.transactions (space_id, account_id, tipo, data, importo_cent, importo_eur_cent)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'uscita', '2026-11-11', -100, -100);
  exception when others then bloccato := true; end;
  assert bloccato, 'Luca ha scritto in Coppia';
end $$;
do $$ declare bloccato boolean := false; begin
  begin perform public.accetta_invito('tok-giulia');
  exception when others then bloccato := true; end;
  assert bloccato, 'invito riutilizzato';
end $$;

reset role;
\echo '9. Luca come ospite in sola lettura'
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","email":"marco@example.com"}', false) as _claims \gset
set role authenticated;
insert into public.space_invites (space_id, email, ruolo, invited_by, token)
  values (:coppia, 'luca@example.com', 'viewer', :marco, 'tok-luca');
reset role;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","email":"luca@example.com"}', false) as _claims \gset
set role authenticated;
select public.accetta_invito('tok-luca') is not null as ok \gset
do $$ declare bloccato boolean := false; begin
  assert (select count(*) from public.transactions) = 10, 'l''ospite deve leggere i movimenti';
  begin
    update public.transactions set descrizione = 'manomesso';
    if found then bloccato := false; else bloccato := true; end if;
  exception when others then bloccato := true; end;
  assert bloccato, 'l''ospite ha modificato dei movimenti';
end $$;

reset role;
\echo 'Tutti i controlli superati.'
