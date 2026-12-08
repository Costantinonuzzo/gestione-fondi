-- =============================================================================
-- Svuota TUTTO il progetto: utenti (anche gli account di accesso), spazi,
-- inviti, conti, movimenti, collegamenti con la banca, scadenze, budget,
-- obiettivi, etichette e regole.
-- Restano: tabelle, categorie di sistema, funzioni, Sync Streams e secret.
--
-- Prima: se vuoi tenere una copia fai un backup dall'app (Profilo > Backup dei
-- dati), poi premi Esci (Profilo) su tutti i dispositivi: cosi' l'app cancella
-- anche la copia locale e non rimanda dati vecchi al server.
-- Dopo: ci si registra di nuovo (anche con la stessa email) e si ricollega la
-- banca dall'app; i conti collegati nel pannello di Enable Banking restano.
-- Gli scontrini caricati restano nel bucket "scontrini": si cancellano da
-- Storage, non da SQL.
-- =============================================================================
begin;
-- a cascata: membri, inviti, conti, movimenti, categorie personali, scadenze,
-- budget, obiettivi, etichette, regole, consigli, voci di coppia, banca
delete from public.spaces;
delete from public.audit_log;
delete from public.profiles;
delete from auth.users;
commit;
