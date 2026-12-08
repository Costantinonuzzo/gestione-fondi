-- =============================================================================
-- Categorie tolte o spostate dalla tassonomia: movimenti e regole passano alla
-- nuova, la vecchia viene cancellata. Gira dopo 10_scenario_coppia.sql.
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '60. Categorie spostate: i riferimenti passano alla nuova'
reset role;
-- "Discount" della versione precedente, ancora usata da un movimento e da una regola
insert into public.categories (id, parent_id, chiave, livello, tipo, nome)
values ('16ee7b60-c379-51f8-ac2d-c9ed56a25677', 'fee455c6-bcbc-5a9a-99a6-3073d6b02ff4',
        'spesa.alimentari.spesa.discount', 3, 'spesa', 'Discount');
update public.transaction_splits set category_id = '16ee7b60-c379-51f8-ac2d-c9ed56a25677'
where transaction_id = 'cccccccc-0000-0000-0000-000000000003';
insert into public.rules (space_id, nome, condizioni, azioni)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'Regola discount', '{"descrizione_contiene": ["LIDL"]}',
        '{"category_id": "16ee7b60-c379-51f8-ac2d-c9ed56a25677", "verso": "spesa"}');

\ir ../seed/categorie.sql
-- rieseguirlo non cambia nulla
\ir ../seed/categorie.sql

do $$ begin
  assert (select category_id from public.transaction_splits
          where transaction_id = 'cccccccc-0000-0000-0000-000000000003')
         = '8d4b9645-be58-5f5e-a139-83dd5294ee0f', 'il movimento non e'' passato a Supermercato';
  assert (select azioni ->> 'category_id' from public.rules where nome = 'Regola discount')
         = '8d4b9645-be58-5f5e-a139-83dd5294ee0f', 'la regola non e'' passata a Supermercato';
  assert (select azioni ->> 'verso' from public.rules where nome = 'Regola discount') = 'spesa',
         'la regola ha perso le altre azioni';
  assert (select deleted_at from public.categories where chiave = 'spesa.alimentari.spesa.discount') is not null,
         'Discount non cancellata';
  assert not exists (select 1 from public.categories where chiave like 'entrata.altre_entrate%'),
         'una vecchia categoria delle entrate e'' stata creata';
  assert (select count(*) from public.categories where chiave like 'entrata.%' and livello = 1
          and deleted_at is null) = 4, 'le macro-categorie delle entrate non sono 4';
end $$;
\echo 'Tassonomia: tutti i controlli superati.'
