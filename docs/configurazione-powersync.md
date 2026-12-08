# Attivare la sincronizzazione in tempo reale (PowerSync)

PowerSync tiene il database del telefono e del PC allineato con Supabase:
quello che inserisci su un dispositivo compare sull'altro (e su quelli della
tua compagna) in pochi secondi, e l'app funziona anche senza rete.

Servono circa 15 minuti. Il piano gratuito di PowerSync basta per l'uso di coppia.

> Non condividere con nessuno (nemmeno in chat) la password del database, la
> password di `powersync_role` o la chiave `sb_secret_`. L'indirizzo
> dell'istanza PowerSync invece non è un segreto.

## 1. Database Supabase

Apri **Supabase → il tuo progetto → SQL Editor → New query**.

**Se non hai ancora installato il database**, incolla tutto il file
[`supabase/installazione_completa.sql`](../supabase/installazione_completa.sql)
e premi **Run**. Contiene già tutto quello che serve a PowerSync.

**Se lo avevi già installato prima dell'8 dicembre 2026**, esegui invece
[`supabase/aggiornamenti/2026-12-08_powersync.sql`](../supabase/aggiornamenti/2026-12-08_powersync.sql).

Poi, in una nuova query, crea l'utente con cui PowerSync legge i dati.
**Scegli tu una password lunga e casuale** al posto di `SCEGLI-UNA-PASSWORD`
e conservala (ti serve al passo 2):

```sql
create role powersync_role with replication bypassrls login password 'SCEGLI-UNA-PASSWORD';
grant select on all tables in schema public to powersync_role;
alter default privileges in schema public grant select on tables to powersync_role;
```

La pubblicazione `powersync` (l'elenco delle tabelle da sincronizzare) è già
creata dallo script di installazione: non serve crearla di nuovo.

## 2. Istanza PowerSync

1. Registrati su [dashboard.powersync.com](https://dashboard.powersync.com/)
   e crea un progetto con un'istanza. Come regione scegli l'Europa.
2. In Supabase premi **Connect** (barra in alto) → **Direct** → **Direct
   connection** e copia la stringa di connessione (lascia pure
   `[YOUR-PASSWORD]` così com'è).
3. In PowerSync apri **Database Connection → Postgres** e incolla la stringa
   nel campo **URI**.
4. Cambia **Username** in `powersync_role` e **Password** con quella scelta al
   passo 1. Lascia **SSL Mode** su `verify-full`.
5. Premi **Test Connection**, poi **Save Connection**. La preparazione
   dell'istanza richiede un paio di minuti.

## 3. Accesso con gli utenti dell'app

In PowerSync apri **Client Auth**, spunta **Use Supabase Auth**, lascia vuoto
il campo del JWT secret e premi **Save and Deploy**.

## 4. Regole di sincronizzazione

Apri la sezione **Sync Streams** (o **Sync Config**) dell'istanza, sostituisci
il contenuto con quello del file
[`powersync/sync-config.yaml`](../powersync/sync-config.yaml), premi
**Validate** e poi **Deploy**.

Ogni persona riceve solo i dati degli spazi di cui fa parte: il proprio
spazio personale e lo spazio di coppia.

## 5. Indirizzo dell'istanza

Premi **Connect** nella barra in alto della dashboard PowerSync e copia
l'indirizzo dell'istanza, simile a
`https://xxxxxxxxxxxx.powersync.journeyapps.com`. Mandalo in chat: lo inserisco
nella configurazione dell'app.

Per provarlo subito in locale:

```
flutter run --dart-define=POWERSYNC_URL=https://xxxxxxxxxxxx.powersync.journeyapps.com
```

## Come verificare che funziona

- **Profilo → stato**: deve dire "Sincronizzato in tempo reale".
- Crea un conto sul PC: deve comparire sul telefono senza ricaricare.
- Nel Cruscotto compare la scheda "Inizia dal tuo conto personale": è il
  segno che lo spazio personale creato dal server è arrivato.

## Primo utilizzo in coppia

1. Ognuno crea prima il proprio conto personale dal Cruscotto ("Inizia dal tuo
   conto personale"): lo vede solo lui.
2. Una sola persona crea lo spazio di coppia dal Cruscotto (con il conto
   "Revolut cointestato").
3. Dal **Profilo → Invita** inserisce l'email dell'altra persona e le manda il
   codice ottenuto (vale 7 giorni).
4. L'altra persona si registra con quella email e incolla il codice in
   **"Hai ricevuto un codice di invito?"**.

## Aggiornare le categorie

Quando la tassonomia si allarga (nuove sottocategorie in `tassonomia/categorie.json`),
apri **Supabase → SQL Editor**, incolla il contenuto di `supabase/seed/categorie.sql`
e premi **Run**. Lo script si può rieseguire senza rischi: aggiunge le categorie
nuove e aggiorna le esistenti, senza toccare movimenti e categorie personali.
Le nuove voci arrivano nell'app con la sincronizzazione. Finché non lo fai, le
scadenze che usano una sottocategoria nuova vengono salvate nella categoria
sopra (es. "Streaming" invece di "Pay TV e sport").

## Aggiornamenti del database e della sincronizzazione

Quando una funzione nuova aggiunge tabelle, esegui una volta nel **SQL Editor**
il file indicato e poi ripeti il passo 4 (Sync Streams → incolla
`powersync/sync-config.yaml` → **Validate** → **Deploy**):

| Data | File SQL | Serve per |
| --- | --- | --- |
| 8 dicembre 2026 | `supabase/aggiornamenti/2026-12-08_banca.sql` | collegamento con la banca (non cambia la sincronizzazione) |
| 8 dicembre 2026 | `supabase/aggiornamenti/2026-12-08_coppia.sql` | divisione delle spese di coppia (tabella `split_entries`: ripeti il passo 4) |
| 8 dicembre 2026 | `supabase/aggiornamenti/2026-12-08_scontrini.sql` | foto degli scontrini (bucket privato `scontrini` nello Storage e riga `attachments`: ripeti il passo 4) |

Finché non lo fai, il resto dell'app funziona, ma il server rifiuta i nomi nei
bonifici, le quote e le voci della divisione di coppia: spariscono alla
sincronizzazione successiva e non arrivano all'altra persona.

Senza il file degli scontrini le foto restano sul dispositivo dove le hai
aggiunte (con l'icona della nuvola con la freccia): l'app riprova a inviarle a
ogni apertura e, dopo l'aggiornamento, arrivano anche sugli altri dispositivi.
Le etichette (tag) invece si sincronizzano già.
