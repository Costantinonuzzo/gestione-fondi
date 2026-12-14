# Aggiornamenti eseguiti a mano (fino al 12 dicembre 2026)

Questi file sono le copie delle migrazioni che fino al 12/12/2026 andavano incollate a mano
nell'SQL Editor di Supabase. Restano solo come storico: **non servono piu'**.

Dal 14/12/2026 le migrazioni di `supabase/migrations/` arrivano su Supabase da sole: quando
una modifica entra in `main`, il workflow **Aggiorna Supabase** ripassa gli scenari di test
del database, esegue le migrazioni nuove (una volta sola, ognuna in una transazione, segnate
in `private.migrazioni_applicate`) e ripubblica le funzioni. Vedi `strumenti/aggiorna_database.py`.

Per una modifica nuova allo schema basta aggiungere un file in `supabase/migrations/`.
