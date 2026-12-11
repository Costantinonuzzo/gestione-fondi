# Test di carico: 2, 5 e 10 anni di movimenti

Risultati di `app/test/anni_test.dart` dell'11 dicembre 2026 (Flutter 3.50.2, test su PC
in un database SQLite temporaneo, dati inventati dal generatore `test/aiuti/generatore_anni.dart`
su tutte le 123 voci del catalogo dei settori). I tempi sono quelli dei calcoli dell'app con
il database locale, non quelli di rete.

Si rilancia con:

```
cd app
ANNI_COMPLETI=1 RAPPORTO_ANNI=/tmp/rapporto_anni.md TZ=Europe/Rome flutter test test/anni_test.dart
```

Nella CI gira solo la colonna "2 anni", come guardia sulle prestazioni (limiti: 15 s per
calcolo, 30 s per schermata).

| Misura | 2 anni | 5 anni | 10 anni |
|---|---:|---:|---:|
| Movimenti generati | 3281 | 8117 | 16189 |
| Inserimento dei dati | 559 ms | 656 ms | 961 ms |
| Conti con saldo | 21 ms | 17 ms | 30 ms |
| Conti | 6 | 6 | 6 |
| Elenco movimenti (ultimi 5000) | 89 ms | 78 ms | 68 ms |
| Albero delle categorie | 12 ms | 4 ms | 4 ms |
| Totali del mese | 7 ms | 3 ms | 3 ms |
| Spese per categoria del mese | 6 ms | 3 ms | 3 ms |
| Andamento 12 mesi | 17 ms | 13 ms | 13 ms |
| Andamento 24 mesi | 27 ms |  |  |
| Analisi di un anno intero | 42 ms | 25 ms | 27 ms |
| Analisi di tutti gli anni | 58 ms | 97 ms | 176 ms |
| Il tuo anno (in corso) | 135 ms | 110 ms | 157 ms |
| Il tuo anno (scorso) | 94 ms | 108 ms | 157 ms |
| Previsione di fine mese | 154 ms | 190 ms | 240 ms |
| Accuratezza della previsione | 28 ms | 45 ms | 76 ms |
| Quanto posso spendere | 195 ms | 243 ms | 312 ms |
| Consigli | 123 ms | 127 ms | 155 ms |
| Consigli trovati | 8 | 9 | 8 |
| Salute finanziaria | 124 ms | 149 ms | 193 ms |
| Punteggio salute | 72 | 78 | 70 |
| Storico del punteggio | 1 ms | 0 ms | 0 ms |
| Piano di risparmio | 48 ms | 56 ms | 84 ms |
| Stagionalita' | 42 ms | 52 ms | 58 ms |
| Stagionalita' affidabile | si' | si' | si' |
| Mesi cari | febbraio | agosto, giugno | agosto |
| Patrimonio 12 mesi | 14 ms | 28 ms | 52 ms |
| Patrimonio tutti gli anni | 17 ms | 28 ms | 59 ms |
| Resoconto di un anno (dati) | 36 ms | 26 ms | 28 ms |
| Resoconto di un anno in Excel | 80 ms | 38 ms | 34 ms |
| Excel di un anno (KB) | 122 | 122 | 122 |
| Resoconto di un anno in PDF | 14 ms | 6 ms | 3 ms |
| PDF di un anno (KB) | 4 | 4 | 4 |
| Flusso dei soldi (12 mesi) | 21 ms | 15 ms | 15 ms |
| Calendario delle spese | 4 ms | 2 ms | 2 ms |
| ISEE, bollo e interessi | 32 ms | 48 ms | 99 ms |
| Spese di coppia | 13 ms | 14 ms | 50 ms |
| Resoconto di coppia del mese | 9 ms | 17 ms | 37 ms |
| Budget del mese | 12 ms | 8 ms | 14 ms |
| Dove vanno le entrate | 37 ms | 38 ms | 58 ms |
| Suggerimenti di budget | 11 ms | 8 ms | 21 ms |
| Riepilogo del mese (avvisi) | 0 ms | 0 ms | 0 ms |
| Riepilogo della settimana (avvisi) | 0 ms | 0 ms | 0 ms |
| Acquisti durevoli (garanzie) | 24 ms | 20 ms | 29 ms |
| Acquisti a rate proposti | 49 ms | 55 ms | 73 ms |
| Piani a rate proposti | 2 | 2 | 2 |
| Pagina contanti (dati) | 15 ms | 19 ms | 29 ms |
| Amici e rimborsi | 0 ms | 0 ms | 0 ms |
| Movimenti da aggiungere al viaggio | 6 ms | 2 ms | 2 ms |
| Backup completo | 278 ms | 628 ms | 1.0 s |
| Backup (KB) | 5995 | 14746 | 29423 |
| Riconoscimento delle scadenze | 84 ms | 105 ms | 84 ms |
| Scadenze proposte | 110 | 109 | 109 |
| Voci del catalogo attese | 108 | 108 | 108 |
| Voci attese trovate | 108 | 108 | 108 |
| Voci non proposte per regola | 12 (bolletta che cambia troppo con le stagioni (oltre il 35%); importi che cambiano oltre il 35%; ogni 2 anni: fuori dalle frequenze riconosciute; 2 pagamenti in 25 mesi; acquisto a rate: lo riconosce la pagina Rate; giroconto tra conti propri) | 12 (importi che cambiano oltre il 35%; ogni 2 anni: fuori dalle frequenze riconosciute; 2 pagamenti in 25 mesi; acquisto a rate: lo riconosce la pagina Rate; giroconto tra conti propri) | 12 (importi che cambiano oltre il 35%; ogni 2 anni: fuori dalle frequenze riconosciute; 2 pagamenti in 25 mesi; acquisto a rate: lo riconosce la pagina Rate; giroconto tra conti propri) |
| Salvataggio di 108 scadenze | 1.8 s | 1.5 s | 1.7 s |
| Elenco scadenze | 23 ms | 21 ms | 25 ms |
| Riconoscimento dopo il salvataggio | 50 ms | 63 ms | 104 ms |
| Controllo abbonamenti | 31 ms | 21 ms | 33 ms |
| Abbonamenti sotto controllo | 36 | 36 | 36 |
| Rincari trovati | 9 | 15 | 17 |
| Bollette piu' alte del solito | 0 | 0 | 1 |
| Doppioni | 0 | 0 | 0 |
| Tredicesima e quattordicesima | 33 ms | 40 ms | 57 ms |
| Mensilita' extra proposte | 0 | 0 | 0 |
| Rate in corso | 0 | 0 | 0 |
| Schermata: Cruscotto | 1.7 s | 856 ms | 754 ms |
| Schermata: Movimenti | 1.3 s | 943 ms | 869 ms |
| Movimenti: scorrere fino in fondo (40 pagine) | 5.6 s | 4.5 s | 3.5 s |
| Schermata: Pianifica | 85 ms | 36 ms | 25 ms |
| Schermata: Pianifica > Piano di risparmio | 32 ms | 10 ms | 7 ms |
| Schermata: Pianifica > Budget del mese | 26 ms | 12 ms | 16 ms |
| Schermata: Pianifica > Obiettivi | 20 ms | 11 ms | 12 ms |
| Schermata: Pianifica > Da mettere da parte | 37 ms | 18 ms | 24 ms |
| Schermata: Pianifica > Viaggi | 24 ms | 13 ms | 17 ms |
| Schermata: Analisi | 682 ms | 520 ms | 558 ms |
| Schermata: Analisi > Anno | 13 ms | 10 ms | 9 ms |
| Schermata: Analisi > Flusso dei soldi | 45 ms | 28 ms | 23 ms |
| Schermata: Analisi > Calendario | 12 ms | 13 ms | 10 ms |
| Schermata: Profilo | 122 ms | 57 ms | 48 ms |
| Schermata: Quanto posso spendere | 102 ms | 38 ms | 33 ms |
| Schermata: Salute finanziaria | 49 ms | 32 ms | 30 ms |
| Schermata: Previsione di fine mese | 34 ms | 30 ms | 31 ms |
| Schermata: Consigli | 38 ms | 32 ms | 32 ms |
| Schermata: Controllo abbonamenti | 36 ms | 31 ms | 34 ms |
| Schermata: Patrimonio netto | 53 ms | 39 ms | 40 ms |
| Schermata: Piano di risparmio | 41 ms | 30 ms | 32 ms |
| Schermata: Il tuo anno | 48 ms | 34 ms | 31 ms |
| Schermata: ISEE, bollo e interessi | 43 ms | 30 ms | 35 ms |
| Schermata: Calendario | 43 ms | 29 ms | 29 ms |
| Schermata: Spese di coppia | 39 ms | 37 ms | 32 ms |
| Schermata: Amici e rimborsi | 42 ms | 27 ms | 39 ms |
| Schermata: Viaggi ed eventi | 51 ms | 34 ms | 38 ms |
| Schermata: Garanzie | 38 ms | 27 ms | 30 ms |
| Schermata: Contanti | 648 ms | 566 ms | 621 ms |
| Schermata: Conto deposito | 37 ms | 26 ms | 27 ms |
| Schermata: Acquisti a rate | 35 ms | 25 ms | 25 ms |
| Schermata: Simulatore | 35 ms | 23 ms | 26 ms |
| Schermata: Esporta il resoconto | 95 ms | 31 ms | 28 ms |
| Telefono: Cruscotto | 855 ms | 712 ms | 801 ms |
| Telefono: Movimenti | 690 ms | 618 ms | 779 ms |
| Telefono: Analisi | 768 ms | 651 ms | 725 ms |
| Andamento 60 mesi |  | 51 ms |  |
| Andamento 120 mesi |  |  | 98 ms |
