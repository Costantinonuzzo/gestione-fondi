# App Gestione Fondi

App Flutter per PC (Windows) e telefono (Android). Il resto del progetto, i comandi
e la struttura delle cartelle sono descritti nel [README principale](../README.md).

## Test

```bash
flutter analyze
TZ=Europe/Rome flutter test            # tutti i test (circa 20 minuti)
TZ=Europe/Rome flutter test test/widget_test.dart --name "movimenti"   # solo alcuni
```

### Com'è l'app sul telefono

`test/telefono_aree_test.dart` apre le cinque aree, tutte le schede e le pagine più usate a
360×780 punti (uno schermo di telefono) e fallisce se qualcosa esce dai bordi. Con la
variabile `SCHERMATE` salva anche le schermate come PNG, utili per controllare a occhio:

```bash
SCHERMATE=/tmp/schermate TZ=Europe/Rome flutter test test/telefono_aree_test.dart
```

### Test di carico: 2, 5 e 10 anni di movimenti

`test/anni_test.dart` genera anni di movimenti inventati di una famiglia su tutti i
settori del catalogo (`test/aiuti/generatore_anni.dart`: stipendio, 120 pagamenti
abituali con fornitori di esempio, bollette stagionali, rincari a gennaio, spese di ogni
giorno, prelievi, giroconti, acquisti a rate) in un database temporaneo, poi misura i
calcoli pesanti e le schermate, controlla che saldi e totali tornino e che il
riconoscimento delle scadenze trovi ogni voce. Stampa una tabella con i tempi; con
`RAPPORTO_ANNI=<file>` la salva. I dati vengono cancellati alla fine di ogni test.

```sh
ANNI_COMPLETI=1 RAPPORTO_ANNI=/tmp/rapporto_anni.md TZ=Europe/Rome flutter test test/anni_test.dart   # circa 4 minuti
```

Senza `ANNI_COMPLETI=1` gira solo il test a 2 anni (poco più di un minuto): è quello che fa la
CI a ogni build, come guardia contro i calcoli che tornano lenti. L'ultima tabella completa è
in [docs/test-di-carico.md](../docs/test-di-carico.md).

Regola imparata con questo test: nelle query SQL, sul lato destro di un `LEFT JOIN`
SQLite non usa l'indice sulle colonne delle viste di PowerSync (sono espressioni
`json_extract`) e scorre tutta la tabella per ogni riga. Per unire le suddivisioni ai
movimenti si usa la costante `leftJoinSplits` di `lib/dati/archivio.dart`, che passa
dalla tabella `ps_data__transaction_splits` con l'espressione dell'indice.

I dati del test sono inventati; le categorie sono quelle vere di `supabase/seed/categorie.sql`.

### Accessibilità

L'app segue le impostazioni del sistema (testo grande, contrasto alto, screen reader) e in
Profilo > App si possono scegliere una dimensione del testo più grande e il contrasto alto
anche solo per l'app. I test `test/telefono_accessibilita_test.dart` e
`test/telefono_testo_grande_test.dart` controllano a ogni build che:

- ogni cosa toccabile abbia un nome per lo screen reader e misuri almeno 48 punti;
- i testi abbiano contrasto a sufficienza (WCAG, come lo misura Flutter);
- con il testo al 130% niente esca dallo schermo.

I grafici hanno una descrizione a parole (periodo, da dove a dove va ogni linea, minimo e
massimo), le barre un nome, i titoli dei gruppi sono intestazioni.
