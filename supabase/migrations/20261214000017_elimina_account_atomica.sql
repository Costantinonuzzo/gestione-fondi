-- =============================================================================
-- Cancellazione dell'account in un'unica transazione.
--
-- Prima la funzione Edge "elimina-account" faceva una quindicina di chiamate
-- separate: se si fermava a meta' (rete, timeout) restavano dati parziali.
-- Ora i passi sul database stanno in una sola funzione SQL: o vanno tutti o
-- nessuno. La funzione Edge fa, nell'ordine:
--   1. file_account_da_eliminare(): i percorsi delle foto degli scontrini negli
--      spazi che verranno cancellati, e li toglie dallo Storage;
--   2. elimina_dati_account(): spazi passati o cancellati, riferimenti azzerati,
--      inviti tolti, tutto insieme;
--   3. toglie l'utente da Auth (profilo e appartenenze seguono a cascata).
-- Ogni passo si puo' ripetere: se il 3 fallisce, un nuovo tentativo trova i
-- dati gia' puliti e finisce il lavoro.
-- Le eseguono solo la chiave segreta (service_role), mai gli utenti.
-- =============================================================================

-- Spazi di cui l'utente e' proprietario e che spariscono con lui: personali, o
-- condivisi senza nessun altro dentro. Gli altri passano a un altro membro.
create or replace function private.spazi_da_cancellare(p_utente uuid) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select s.id from public.spaces s
   where s.owner_id = p_utente
     and (s.tipo <> 'condiviso' or not exists (
       select 1 from public.space_members m where m.space_id = s.id and m.user_id <> p_utente))
$$;
revoke all on function private.spazi_da_cancellare(uuid) from public, anon, authenticated;

create or replace function public.file_account_da_eliminare(p_utente uuid) returns setof text
language sql stable security definer set search_path = '' as $$
  select a.percorso from public.attachments a
   where a.space_id in (select private.spazi_da_cancellare(p_utente))
$$;
revoke all on function public.file_account_da_eliminare(uuid) from public, anon, authenticated;
grant execute on function public.file_account_da_eliminare(uuid) to service_role;

create or replace function public.elimina_dati_account(p_utente uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s record;
  nuovo uuid;
  eliminati int := 0;
  passati int := 0;
  t text;
begin
  if p_utente is null then
    raise exception 'Utente mancante';
  end if;

  for s in select id, tipo from public.spaces where owner_id = p_utente for update loop
    -- prima chi e' gia' proprietario, poi il membro entrato per primo
    select m.user_id into nuovo from public.space_members m
     where m.space_id = s.id and m.user_id <> p_utente and s.tipo = 'condiviso'
     order by (m.ruolo = 'owner') desc, m.created_at, m.user_id
     limit 1;
    if nuovo is not null then
      update public.spaces set owner_id = nuovo where id = s.id;
      update public.space_members set ruolo = 'owner' where space_id = s.id and user_id = nuovo;
      passati := passati + 1;
    else
      delete from public.spaces where id = s.id;
      eliminati := eliminati + 1;
    end if;
  end loop;

  -- riferimenti all'utente nei dati che restano (colonne senza "on delete")
  foreach t in array array['accounts', 'recurrences', 'transactions', 'import_batches', 'split_entries',
                           'friend_loans', 'warranties', 'trips'] loop
    if to_regclass('public.' || t) is not null then
      execute format('update public.%I set created_by = null where created_by = $1', t) using p_utente;
    end if;
  end loop;
  update public.transactions set pagato_da = null where pagato_da = p_utente;
  update public.space_invites set accepted_by = null where accepted_by = p_utente;
  update public.goal_contributions set user_id = null where user_id = p_utente;
  delete from public.space_invites where invited_by = p_utente;

  return jsonb_build_object('spazi_eliminati', eliminati, 'spazi_passati', passati);
end $$;
revoke all on function public.elimina_dati_account(uuid) from public, anon, authenticated;
grant execute on function public.elimina_dati_account(uuid) to service_role;
