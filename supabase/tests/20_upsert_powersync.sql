-- =============================================================================
-- L'app scrive tramite PowerSync -> Supabase con "upsert" (INSERT ... ON CONFLICT
-- DO UPDATE), una riga alla volta e nell'ordine in cui sono state create.
-- Questo scenario lo riproduce sui dati dello scenario Coppia.
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '10. Upsert come li invia l''app (nuovo spazio, conto, movimento, split, modifica)'
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","email":"giulia@example.com"}', false) as _c \gset
set role authenticated;

insert into public.spaces (id, nome, tipo, owner_id)
values ('aaaaaaaa-0000-0000-0000-0000000000ff', 'Viaggio Lisbona', 'condiviso', '22222222-2222-2222-2222-222222222222')
on conflict (id) do update set nome = excluded.nome, tipo = excluded.tipo, owner_id = excluded.owner_id;

insert into public.accounts (id, space_id, nome, tipo, istituto)
values ('bbbbbbbb-0000-0000-0000-0000000000ff', 'aaaaaaaa-0000-0000-0000-0000000000ff', 'Cassa viaggio', 'contanti', null)
on conflict (id) do update set nome = excluded.nome;

insert into public.transactions (id, space_id, account_id, tipo, data, importo_cent, importo_eur_cent, descrizione, import_hash)
values ('cccccccc-0000-0000-0000-0000000000ff', 'aaaaaaaa-0000-0000-0000-0000000000ff', 'bbbbbbbb-0000-0000-0000-0000000000ff',
        'uscita', '2026-12-01', -2500, -2500, 'Pasteis', 'h1')
on conflict (id) do update set descrizione = excluded.descrizione;

insert into public.transaction_splits (id, space_id, transaction_id, category_id, importo_cent)
values ('dddddddd-0000-0000-0000-0000000000ff', 'aaaaaaaa-0000-0000-0000-0000000000ff', 'cccccccc-0000-0000-0000-0000000000ff',
        (select id from public.categories where chiave = 'spesa.ristorazione.pasti_fuori.bar_e_colazioni'), -2500)
on conflict (id) do update set importo_cent = excluded.importo_cent;

-- seconda volta = modifica
insert into public.transactions (id, space_id, account_id, tipo, data, importo_cent, importo_eur_cent, descrizione, import_hash)
values ('cccccccc-0000-0000-0000-0000000000ff', 'aaaaaaaa-0000-0000-0000-0000000000ff', 'bbbbbbbb-0000-0000-0000-0000000000ff',
        'uscita', '2026-12-01', -2500, -2500, 'Pasteis de nata', 'h1')
on conflict (id) do update set descrizione = excluded.descrizione;

-- lo stesso movimento importato due volte (stesso hash, id diverso) viene rifiutato
do $$ declare bloccato boolean := false; begin
  begin
    insert into public.transactions (id, space_id, account_id, tipo, data, importo_cent, importo_eur_cent, import_hash)
    values (gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-0000000000ff', 'bbbbbbbb-0000-0000-0000-0000000000ff',
            'uscita', '2026-12-01', -2500, -2500, 'h1');
  exception when unique_violation then bloccato := true; end;
  assert bloccato, 'doppione accettato';
end $$;

do $$ begin
  assert (select descrizione from public.transactions where id = 'cccccccc-0000-0000-0000-0000000000ff') = 'Pasteis de nata',
    'modifica via upsert non applicata';
  assert (select ruolo from public.space_members where space_id = 'aaaaaaaa-0000-0000-0000-0000000000ff'
          and user_id = '22222222-2222-2222-2222-222222222222') = 'owner', 'owner non assegnato';
end $$;

-- Marco non puo' "rubare" con un upsert un movimento di uno spazio dove non e' membro
reset role;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","email":"marco@example.com"}', false) as _c \gset
set role authenticated;
do $$ declare bloccato boolean := false; begin
  begin
    insert into public.transactions (id, space_id, account_id, tipo, data, importo_cent, importo_eur_cent, descrizione)
    values ('cccccccc-0000-0000-0000-0000000000ff', 'aaaaaaaa-0000-0000-0000-0000000000ff', 'bbbbbbbb-0000-0000-0000-0000000000ff',
            'uscita', '2026-12-01', -1, -1, 'manomesso')
    on conflict (id) do update set descrizione = excluded.descrizione;
  exception when others then bloccato := true; end;
  assert bloccato, 'upsert su spazio altrui accettato';
end $$;

reset role;
\echo 'Upsert: tutti i controlli superati.'
