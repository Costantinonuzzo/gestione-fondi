-- =============================================================================
-- Credenziali Enable Banking per utente (modalita' "chiave propria"): le scrive
-- e legge solo la funzione (service_role); un utente non vede nemmeno la propria
-- riga; cancellando l'utente la riga sparisce.
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1

\echo '68. Credenziali Enable Banking per utente'
\set dora '''88888888-8888-8888-8888-888888888888'''

reset role;
insert into auth.users (id, email) values (:dora, 'dora@example.com');

set role service_role;
insert into public.bank_credentials (user_id, app_id, chiave) values (:dora, 'app-dora', 'v1:cifrata');
insert into public.bank_credentials (user_id, app_id, chiave) values (:dora, 'app-dora-2', 'v1:cifrata-2')
  on conflict (user_id) do update set app_id = excluded.app_id, chiave = excluded.chiave, updated_at = now();
do $$ begin
  if (select app_id from public.bank_credentials where user_id = '88888888-8888-8888-8888-888888888888') <> 'app-dora-2' then
    raise exception 'l''upsert non ha aggiornato la riga';
  end if;
end $$;
update public.bank_connections set chiave_propria = true where false;  -- la colonna esiste

-- l'utente stesso non la legge: niente policy, e nessun permesso al ruolo
reset role;
select set_config('request.jwt.claims', '{"sub":"88888888-8888-8888-8888-888888888888","email":"dora@example.com"}', false) as _claims \gset
set role authenticated;
-- (su Supabase il ruolo non ha proprio il permesso; qui lo stub lo concede e conta la RLS senza policy)
do $$ begin
  begin
    if (select count(*) from public.bank_credentials) <> 0 then
      raise exception 'authenticated vede le righe di bank_credentials';
    end if;
  exception when insufficient_privilege then null;
  end;
end $$;

-- cancellando l'utente (gli stessi passi della funzione elimina-account) sparisce anche la riga
set role service_role;
delete from public.spaces where owner_id = :dora and tipo = 'personale';
reset role;
delete from auth.users where id = :dora;
do $$ begin
  if exists (select 1 from public.bank_credentials where app_id like 'app-dora%') then
    raise exception 'la riga delle credenziali e'' rimasta dopo la cancellazione dell''utente';
  end if;
end $$;
