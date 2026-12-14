# Gestione Fondi

App per PC e telefono per gestire il conto cointestato Revolut (e, se servono, i conti personali),
con categorie dettagliate, spese ricorrenti, obiettivi di risparmio, grafici in tempo reale ed export Excel.

Specifica completa: documento "App Gestione Fondi — Documentazione di sviluppo".

## Struttura

| Cartella | Contenuto |
| --- | --- |
| `app/` | App Flutter (Windows e Android, pronta anche per macOS, iOS e web) |
| `app/lib/schermate/` | Le schermate, una per file |
| `app/lib/dati/` | Dati e logica legata al database locale; `archivio*.dart` e' il cuore (movimenti, conti, scritture) |
| `app/lib/dati/cifratura.dart` | Database locale cifrato (SQLite3MultipleCiphers), chiave nel portachiavi del sistema |
| `app/test/` | Test dell'app per argomento: `archivio_*` (dati), `schermo_*` (schermate), banco comune in `aiuti/` |
| `pacchetti/fondi_core/` | Logica Dart pura con i suoi test: importi in centesimi, import estratti, calcoli finanziari e fiscali |
| `supabase/migrations/` | Schema PostgreSQL, permessi per spazio (RLS), viste, funzioni SQL |
| `supabase/functions/` | Funzioni Edge: `banca` (Enable Banking), `elimina-account`, `versione` |
| `supabase/tests/` | Stub di Supabase e scenari di test del database (coppia, ospite, estraneo, banca, cancellazione) |
| `supabase/seed/categorie.sql` | Tassonomia di sistema (generata da `tassonomia/categorie.json`, non modificare a mano) |
| `powersync/sync-config.yaml` | Regole di sincronizzazione: ogni persona riceve solo i propri spazi |
| `docs/` | Sito pubblico (GitHub Pages, generato da `strumenti/sito/`) e guide di configurazione |
| `strumenti/` | Generatori (seed, installazione, sito), test del database, `aggiorna_database.py` |

## Comandi

```bash
# rigenera il seed dopo aver modificato tassonomia/categorie.json
python3 strumenti/genera_seed_categorie.py

# test del database (serve PostgreSQL 15+ installato localmente)
bash strumenti/test_db.sh

# prove delle funzioni Edge (Node 22)
node --experimental-strip-types --test supabase/functions/tests/*.test.ts

# cosa eseguirebbe l'aggiornamento del database su Supabase (serve SUPABASE_ACCESS_TOKEN)
PROGETTO=nvnaxqrtyxozflxwqddr python3 strumenti/aggiorna_database.py --prova

# test della logica Dart
cd pacchetti/fondi_core && dart pub get && dart test

# app: test e avvio (su Windows serve Visual Studio con "Sviluppo di applicazioni desktop C++")
cd app && flutter test && flutter run -d windows
```

Ogni push su GitHub esegue i test (database, funzioni, logica, app) e compila l'app per Windows e Android.
Quando su `main` cambiano le migrazioni o le funzioni, il workflow **Aggiorna Supabase** le porta
sul progetto Supabase da solo (niente piu' SQL da incollare a mano). Per `main`, se tutto
è verde, la versione viene pubblicata in **Releases** (`GestioneFondi-Windows.zip` e
`GestioneFondi-Android.apk`): l'ultima è sempre in
https://github.com/Costantinonuzzo/gestione-fondi/releases/latest. Per gli altri rami i file
si scaricano dalla pagina dell'esecuzione in Actions, sezione Artifacts.

## Regole del progetto

- Importi sempre in centesimi interi (`bigint` / `int`), mai `double`.
- Ogni record appartiene a uno spazio; i permessi sono applicati dal database (RLS).
- Nessun vincolo tra più righe nel database: PowerSync carica una riga alla volta.
  La coerenza degli split è controllata dall'app e dalla vista `v_controllo_split`.
- Il saldo di un conto non si salva mai: si calcola dai movimenti (`v_saldi_conti`).
- Una modifica al database e' sempre una migrazione nuova in `supabase/migrations/`, mai un file
  esistente cambiato: la CI la esegue una volta sola.
- Il database sul dispositivo e' cifrato: non aprirlo con strumenti esterni senza la chiave.

## Formato Revolut verificato

Export in italiano verificato su un estratto reale (dicembre 2026): colonne Tipo, Prodotto,
Data di inizio, Data di completamento, Descrizione, Importo, Costo, Valuta, State, Saldo;
stato `COMPLETATO`; prodotti `Attuale` e `Risparmi`; saldo = saldo precedente + Importo − Costo.
I file di test contengono solo dati inventati: non aggiungere mai estratti reali al repository.
