# Schede per gli store (bozza da rileggere)

Testi e risposte pronti per Google Play Console e Microsoft Partner Center. Dove c'è
`[...]` manca un dato che solo tu puoi dare. Le pagine pubbliche del sito stanno in
`docs/` e, con GitHub Pages attivo (Settings > Pages, branch `main`, cartella `/docs`),
rispondono a:

- Privacy: https://costantinonuzzo.github.io/gestione-fondi/privacy.html
- Termini: https://costantinonuzzo.github.io/gestione-fondi/termini.html
- Cancellazione account: https://costantinonuzzo.github.io/gestione-fondi/cancellazione-account.html

## Nome e descrizioni

**Nome dell'app** (max 30 caratteri): `Contadue: spese e budget`

Il marchio è **Contadue**; nel titolo dello store si aggiungono le parole che la gente
cerca ("spese", "budget"), perché Play e Microsoft Store le usano nella ricerca. Sul
telefono, sotto l'icona, resta solo "Contadue". Prima di pubblicare conviene una
verifica del nome su https://www.tmdn.org/tmview/ (marchi UE e italiani, gratis).

**Descrizione breve** (max 80 caratteri):
`Conti, spese, scadenze e risparmi in ordine, da soli o in coppia.`

**Descrizione completa** (max 4000 caratteri):

```
Contadue tiene in ordine i tuoi soldi, da solo o in coppia, su telefono e PC.

CONTI E MOVIMENTI
• Tutti i conti in un posto: correnti, conti deposito, salvadanai, carte, contanti, investimenti e prestiti.
• Movimenti a mano, da foto dello scontrino (l'importo si legge da solo) o importati dall'estratto conto. Collegamento facoltativo con la banca, in sola lettura.
• Categorie già pronte, regole automatiche, etichette, movimenti divisi, note e allegati.

SCADENZE E ABBONAMENTI
• Bollette, affitto, abbonamenti e rate: l'app li riconosce dai movimenti, ti ricorda quando arrivano e ti avvisa dei rincari.
• Calendario del mese, promemoria, garanzie dei prodotti.

QUANTO POSSO SPENDERE
• Il saldo spendibile di oggi, tolte le scadenze e il piano di risparmio.
• Previsione a fine mese con il margine di errore e la stagionalità dei tuoi anni passati.

RISPARMIO E OBIETTIVI
• Piano di risparmio con tre intensità, obiettivi con data, fondo di emergenza su misura.
• Proiezione a 1, 3, 5 e 10 anni con l'effetto dell'inflazione.
• Conti deposito: interessi calcolati ogni giorno, imposta di bollo, confronto fra piani.

IN COPPIA
• Uno spazio condiviso con le spese di casa, le quote di ciascuno (anche in proporzione al reddito) e i conti da pareggiare.
• Ognuno vede i propri conti personali e quelli di coppia, mai quelli dell'altro.

ANALISI
• Grafici per categoria, mese e anno; confronto con l'anno scorso; un punteggio di salute finanziaria con i consigli per migliorarlo.
• Mutui e prestiti: piano di ammortamento, TAEG, quanto si risparmia estinguendo prima.
• Lordo e netto dello stipendio con le regole IRPEF dell'anno.
• Investimenti: posizioni, guadagno, imposte stimate, composizione del portafoglio.

FUNZIONA OVUNQUE
• Android e Windows, con i dati sincronizzati fra i dispositivi e disponibili anche offline.
• Blocco con PIN o impronta, backup in un file, esportazione in CSV, Excel e PDF.
• Testo grande e contrasto alto per chi ne ha bisogno.

Gratuita, con un piccolo banner pubblicitario su Android. I tuoi dati finanziari non vengono mai usati per la pubblicità: sono tuoi, li esporti e li cancelli quando vuoi.
Le informazioni e i consigli dell'app sono di carattere generale e non sono consulenza finanziaria.
```

## Google Play Console

- **Categoria**: Finanza. **Tipo**: App. **Gratuita**, senza acquisti in-app. **Contiene annunci: sì** (banner Google AdMob in Cruscotto e Movimenti).
- **Email di contatto** (pubblica): `[indirizzo di assistenza]`. **Sito web**: https://costantinonuzzo.github.io/gestione-fondi/
- **Norme sulla privacy**: l'URL della pagina privacy qui sopra.
- **Cancellazione account** (sezione "Eliminazione dei dati dell'app"): l'app offre la cancellazione dall'interno, URL della pagina di cancellazione qui sopra; vengono cancellati tutti i dati, nessuna conservazione oltre i 7 giorni delle copie di sicurezza.
- **Pubblico di destinazione**: 18 anni e oltre (app di finanza personale, non pensata per minori). Nessuna app per bambini.
- **Classificazione dei contenuti** (questionario IARC): categoria "Utilità, produttività, comunicazione o altro"; nessuna violenza, nessun contenuto sessuale, nessun linguaggio volgare, nessuna sostanza, nessun gioco d'azzardo; l'app non permette agli utenti di interagire con estranei né di condividere contenuti pubblicamente (lo spazio di coppia è solo su invito); non condivide la posizione; non ha acquisti digitali.
- **App finanziaria**: "L'app offre funzioni finanziarie?" sì, di tipo "gestione delle finanze personali / budgeting". Non è una banca, non eroga prestiti, non gestisce pagamenti né cripto-attività.
- **Sicurezza dei dati** (Data safety):
  - L'app raccoglie dati: sì. Cifrati in transito: sì. L'utente può chiedere la cancellazione: sì.
  - *Informazioni personali*: nome e indirizzo email, raccolti, necessari, per la gestione dell'account; non condivisi.
  - *Informazioni finanziarie* > "Altre informazioni finanziarie" (saldi, movimenti, budget): raccolte, necessarie, per le funzionalità dell'app; non condivise. "Informazioni di pagamento dell'utente": no (nessun pagamento nell'app).
  - *Foto e video* > Foto: raccolte, facoltative, per le funzionalità dell'app (scontrini); non condivise.
  - *File e documenti*: facoltativi (estratti conto e PDF importati); non condivisi.
  - Dati raccolti e **condivisi** dall'SDK Google Mobile Ads (AdMob), secondo la [tabella di Google](https://developers.google.com/admob/android/privacy/play-data-disclosure), per *Pubblicità o marketing*, *Analisi* e *Prevenzione delle frodi, sicurezza e conformità*, raccolta automatica (non facoltativa per l'utente, ma con il consenso UMP):
    - *Posizione* > Posizione approssimativa (dall'indirizzo IP).
    - *Attività nell'app* > Interazioni con l'app (tocchi e visualizzazioni degli annunci).
    - *Informazioni e prestazioni dell'app* > Log degli arresti anomali e Diagnostica.
    - *Identificatori del dispositivo o di altro tipo* > ID pubblicità e ID set di app.
  - *Contatti*: non raccolti.
  - Supabase, PowerSync ed Enable Banking agiscono per conto dell'app (non è "condivisione"); Google AdMob invece sì.
- **ID pubblicità** (Contenuti dell'app > ID pubblicità): "La tua app usa l'ID pubblicità?" sì, per *Pubblicità o marketing*. Il permesso `com.google.android.gms.permission.AD_ID` arriva dalla libreria di AdMob.
- **Annunci** (Contenuti dell'app > Annunci): "La tua app contiene annunci?" sì.
- **Autorizzazioni dichiarate**: Internet, notifiche, avvio al riavvio (promemoria), biometria, ID pubblicità (AdMob). Fotocamera e galleria passano dal selettore di sistema: nessuna autorizzazione dedicata.
- **Test chiuso**: almeno 12 tester per 14 giorni prima di chiedere la produzione (account personali creati dopo il 13/11/2023).

## Microsoft Store (Partner Center)

- **Categoria**: Finanza personale. **Prezzo**: gratuita. **Mercati**: Italia (poi gli altri).
- **Fascia d'età**: il questionario IARC come su Play.
- **URL informativa sulla privacy** (obbligatorio): la pagina privacy qui sopra. **Sito di supporto**: la pagina iniziale del sito.
- **Pacchetto**: MSIX firmato dal Partner Center (da preparare dopo la registrazione: servono il nome dell'editore e l'identità del pacchetto che il Partner Center assegna).
- **Note sulla versione**: la prima riga del messaggio di ogni commit, come nelle release di GitHub.

## Immagini da preparare

- **Icona** 512 × 512 PNG (Play) e 300 × 300 (Microsoft): dalla stessa icona dell'app.
- **Immagine in evidenza** Play: 1024 × 500 PNG/JPEG, obbligatoria.
- **Screenshot telefono**: da 2 a 8, PNG/JPEG, lato corto almeno 320 px, proporzioni fra 16:9 e 9:16. Si generano con il test fotografico (`SCHERMATE=/tmp/schermate TZ=Europe/Rome flutter test test/telefono_aree_test.dart`, 360 × 780 punti): usare dati inventati, mai i tuoi. Consigliati: Cruscotto, Movimenti, Quanto posso spendere, Scadenze, Analisi > Anno, Salute, Coppia, Piano di risparmio.
- **Screenshot PC** (Microsoft, e facoltativi per Play tablet): 1366 × 768 o più grandi.
