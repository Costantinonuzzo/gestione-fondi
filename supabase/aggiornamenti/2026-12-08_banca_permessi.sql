-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- =============================================================================
-- Permessi della funzione "banca".
-- La funzione usa la chiave segreta del progetto (ruolo service_role). Nei
-- progetti Supabase recenti le tabelle non danno permessi automatici a questo
-- ruolo, quindi li diamo in modo esplicito e solo dove serve: legge chi fa parte
-- di uno spazio e i conti, legge e scrive i collegamenti con le banche.
-- =============================================================================
grant usage on schema public to service_role;
grant select on public.space_members, public.accounts to service_role;
grant select, insert, update on public.bank_connections to service_role;
