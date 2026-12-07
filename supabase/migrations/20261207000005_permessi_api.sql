-- =============================================================================
-- Permessi espliciti per l'API (utenti autenticati). Gli utenti anonimi non
-- hanno accesso a nessuna tabella. Le righe visibili restano decise dalla RLS.
-- =============================================================================
revoke all on all tables in schema public from anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.exchange_rates to authenticated;
revoke insert, update, delete on public.exchange_rates from authenticated;
revoke insert, update, delete on public.audit_log from authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.accetta_invito(text) to authenticated;
