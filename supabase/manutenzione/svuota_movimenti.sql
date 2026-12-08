-- =============================================================================
-- Svuota i movimenti di TUTTO il progetto (tutti gli utenti e tutti gli spazi)
-- e tiene: utenti, spazi, inviti, conti, collegamenti con la banca, categorie,
-- etichette, regole, scadenze, budget e obiettivi.
-- Prima: fai un backup dall'app (Profilo > Backup dei dati) e chiudi l'app su
-- tutti i dispositivi dopo che ha finito di sincronizzare.
-- Dopo: i conti collegati rileggono dalla banca gli ultimi 90 giorni e
-- riprendono il saldo da soli; gli altri ripartono da saldo 0.
-- =============================================================================
begin;
-- i versamenti degli obiettivi restano, senza il movimento collegato
update public.goal_contributions set transaction_id = null where transaction_id is not null;
-- voci di coppia nate dai movimenti (i pareggi inseriti a mano restano)
delete from public.split_entries where transaction_id is not null;
-- movimenti, con le loro righe di categoria, etichette e scontrini
delete from public.transactions;
delete from public.import_batches;
delete from public.insights;
update public.accounts set saldo_iniziale_cent = 0, data_saldo_iniziale = current_date;
-- alla prossima apertura dell'app i conti collegati rileggono 90 giorni dalla banca
update public.bank_connections set ultimo_aggiornamento = null;
commit;
