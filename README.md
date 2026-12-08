# Gestione Fondi

App per PC e telefono per gestire il conto cointestato Revolut (e, se servono, i conti personali),
con categorie dettagliate, spese ricorrenti, obiettivi di risparmio, grafici in tempo reale ed export Excel.

Specifica completa: documento "App Gestione Fondi — Documentazione di sviluppo".

## Struttura

| Cartella | Contenuto |
| --- | --- |
| `docs/configurazione-powersync.md` | Guida passo passo per attivare la sincronizzazione in tempo reale |
| `powersync/sync-config.yaml` | Regole di sincronizzazione: ogni persona riceve solo i propri spazi |
| `supabase/migrations/` | Schema PostgreSQL, permessi per spazio (RLS), viste per saldi e grafici, pubblicazione PowerSync |
| `supabase/seed/categorie.sql` | Tassonomia di sistema (generata, non modificare a mano) |
| `supabase/tests/` | Stub di Supabase e scenari di test (coppia, ospite, estraneo) |
| `tassonomia/categorie.json` | Sorgente della tassonomia: 26 macro-categorie, 49 categorie, 250 sottocategorie |
| `app/` | App Flutter per Windows, macOS, Android, iOS e web: per ora struttura e anteprima dell'import Revolut |
| `pacchetti/fondi_core/` | Logica Dart condivisa: importi in centesimi, lettore CSV, import estratto conto Revolut |
| `strumenti/` | Generatore del seed e script di test del database |

## Comandi

```bash
# rigenera il seed dopo aver modificato tassonomia/categorie.json
python3 strumenti/genera_seed_categorie.py

# test del database (serve PostgreSQL 15+ installato localmente)
bash strumenti/test_db.sh

# test della logica Dart
cd pacchetti/fondi_core && dart pub get && dart test

# app: test e avvio (su Windows serve Visual Studio con "Sviluppo di applicazioni desktop C++")
cd app && flutter test && flutter run -d windows
```

Ogni push su GitHub esegue i test e compila l'app per Windows e Android. Per `main`, se tutto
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

## Formato Revolut verificato

Export in italiano verificato su un estratto reale (dicembre 2026): colonne Tipo, Prodotto,
Data di inizio, Data di completamento, Descrizione, Importo, Costo, Valuta, State, Saldo;
stato `COMPLETATO`; prodotti `Attuale` e `Risparmi`; saldo = saldo precedente + Importo − Costo.
I file di test contengono solo dati inventati: non aggiungere mai estratti reali al repository.
