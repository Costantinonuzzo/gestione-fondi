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

`test/telefono_test.dart` apre le cinque aree, tutte le schede e le pagine più usate a
360×780 punti (uno schermo di telefono) e fallisce se qualcosa esce dai bordi. Con la
variabile `SCHERMATE` salva anche le schermate come PNG, utili per controllare a occhio:

```bash
SCHERMATE=/tmp/schermate TZ=Europe/Rome flutter test test/telefono_test.dart
```

I dati del test sono inventati; le categorie sono quelle vere di `supabase/seed/categorie.sql`.

### Accessibilità

L'app segue le impostazioni del sistema (testo grande, contrasto alto, screen reader) e in
Profilo > App si possono scegliere una dimensione del testo più grande e il contrasto alto
anche solo per l'app. Il test `test/telefono_test.dart` controlla a ogni build che:

- ogni cosa toccabile abbia un nome per lo screen reader e misuri almeno 48 punti;
- i testi abbiano contrasto a sufficienza (WCAG, come lo misura Flutter);
- con il testo al 130% niente esca dallo schermo.

I grafici hanno una descrizione a parole (periodo, da dove a dove va ogni linea, minimo e
massimo), le barre un nome, i titoli dei gruppi sono intestazioni.
