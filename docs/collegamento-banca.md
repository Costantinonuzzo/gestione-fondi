# Collegare i conti Revolut alla banca (PSD2)

Con il collegamento l'app legge da sola, in sola lettura, saldo e movimenti dei
conti Revolut: non serve più scaricare l'estratto conto. Passa per
[Enable Banking](https://enablebanking.com), gratuito per l'uso personale
("restricted production": solo i conti collegati da te nel loro pannello).

> La chiave privata di Enable Banking (il file `.pem`) non va mai mandata a
> nessuno, nemmeno in chat. La incolli solo nei secret di Supabase.

## Come funziona

- L'app chiama la funzione `banca` su Supabase (cartella
  [`supabase/functions/banca`](../supabase/functions/banca)), l'unica che conosce
  la chiave di Enable Banking.
- Collegando un conto, la funzione apre la pagina della banca; dato il consenso,
  la banca rimanda alla funzione e il collegamento diventa attivo.
- All'apertura dell'app (al massimo ogni 4 ore, o subito con "Aggiorna ora") i
  movimenti contabilizzati passano dalle stesse regole dell'estratto CSV:
  categorie automatiche, scadenze riconosciute, nessun doppione. Su un conto
  ancora vuoto il saldo di partenza viene allineato a quello della banca.
- **Movimenti in attesa, come Revolut**: le voci PDNG diventano movimenti veri
  (`leggiMovimentiInAttesa` in fondi_core), con `stato = 'registrato'` e
  l'impronta `import_hash` che comincia con `attesa:`: contano subito nei saldi
  e nei totali, su tutti i dispositivi (nessuna modifica al database). A ogni
  lettura (`_RiconciliaAttese` in archivio.dart): le voci nuove si salvano, quelle
  contabilizzate diventano definitive sullo stesso movimento (categorie,
  etichette e scontrini restano; abbinamento per riferimento della banca, poi
  importo uguale entro 5 giorni, poi stessa descrizione con importo entro il
  20%), quelle sparite senza contabilizzazione vengono tolte e i soldi
  rientrano. La lettura parte almeno dalla voce in attesa piu' vecchia.
  Scollegando la banca le voci in attesa restano come movimenti normali.
- **Saldo della banca**: l'app deve avere il saldo *disponibile*, voci in attesa
  comprese (`saldoDisponibileBanca`): quello della banca se e' gia' un
  disponibile (ITAV, CLAV, FWAV, XPCD, INTM: Revolut da' ITAV), altrimenti il
  contabile piu' le voci in attesa. Il saldo di partenza di un conto vuoto si
  calcola sui soli contabilizzati (`saldoContabileBanca`), poi si aggiungono le
  voci in attesa. A ogni lettura la tabella locale `saldi_banca` ricorda saldo,
  tipo, voci in attesa e saldo atteso; la pagina Banca li mostra sotto il conto
  e una differenza con l'app diventa da sola una correzione "Allineamento al
  saldo della banca" di oggi. Se non si puo' scrivere (saldo di partenza dopo
  oggi) resta segnalata (punto di attenzione nel Cruscotto, "Allinea il saldo"
  in Banca).
- **Scollega** chiede se togliere anche i movimenti arrivati dal collegamento
  (`togliMovimentiBanca`: righe dei lotti `psd2`, loro gambe senza impronta e
  correzioni "Allineamento al saldo della banca"; restano quelli a mano e degli
  estratti). Serve quando il collegamento ha letto il conto di un'altra persona:
  una connessione fatta senza chiave propria usa l'applicazione di chi gestisce
  l'app, che vede solo i conti del suo Control Panel.
- Il consenso PSD2 dura al massimo 180 giorni (o meno, se la banca lo limita):
  14 giorni prima l'app propone "Rinnova consenso".

## 1. Enable Banking

Nel [Control Panel](https://enablebanking.com/cp/applications) registra
un'applicazione **Production** con:

- Redirect URL: `https://nvnaxqrtyxozflxwqddr.supabase.co/functions/v1/banca/ritorno`
- Privacy: `https://nvnaxqrtyxozflxwqddr.supabase.co/functions/v1/banca/privacy`
- Termini: `https://nvnaxqrtyxozflxwqddr.supabase.co/functions/v1/banca/termini`

Fai generare la chiave al browser e conserva il file `.pem` (il suo nome è
l'ID dell'applicazione). Poi **Activate by linking accounts** e collega i conti
Revolut (cointestato e personali): in modalità gratuita l'app può leggere solo
quelli.

## 2. Database

Supabase → SQL Editor → New query: incolla
[`supabase/aggiornamenti/2026-12-08_banca.sql`](../supabase/aggiornamenti/2026-12-08_banca.sql)
e premi **Run**, poi fai lo stesso con
[`supabase/aggiornamenti/2026-12-08_banca_permessi.sql`](../supabase/aggiornamenti/2026-12-08_banca_permessi.sql)
(dà alla funzione il permesso di leggere spazi e conti: senza, l'app mostra
"permission denied for table space_members"). Chi installa da zero con
`installazione_completa.sql` ha già entrambi.

## 3. Secret della funzione

Supabase → **Edge Functions → Secrets** → aggiungi:

| Nome | Valore |
| --- | --- |
| `ENABLE_BANKING_APP_ID` | l'ID dell'applicazione (come il nome del file `.pem`, senza `.pem`) |
| `ENABLE_BANKING_PRIVATE_KEY` | tutto il contenuto del file `.pem`, aperto con il Blocco note, comprese le righe `-----BEGIN` e `-----END` |

## 4. Pubblicare la funzione

1. Crea un token su [supabase.com → Account → Access Tokens](https://supabase.com/dashboard/account/tokens).
2. Aggiungilo al repository come secret `SUPABASE_ACCESS_TOKEN`:
   [Settings → Secrets and variables → Actions → New repository secret](https://github.com/Costantinonuzzo/gestione-fondi/settings/secrets/actions/new).
3. [Actions → Pubblica la funzione banca → Run workflow](https://github.com/Costantinonuzzo/gestione-fondi/actions/workflows/funzione-banca.yml).

Prova: aprendo
<https://nvnaxqrtyxozflxwqddr.supabase.co/functions/v1/banca/privacy> deve
comparire la pagina "Gestione Fondi: privacy". Va ripubblicata solo quando cambia
il codice in `supabase/functions/banca`.

## 5. Nell'app

**Movimenti → Banca** (oppure **Profilo → Collegamento con la banca**):

1. **Collega** sul conto dell'app (es. "Revolut cointestato").
2. Scegli **Revolut** (paese Italia; se non compare, prova "Lituania" per i
   conti con IBAN LT) e dai il consenso nella pagina che si apre.
3. Torna all'app: i movimenti degli ultimi 90 giorni arrivano da soli. Se Revolut
   autorizza più conti insieme, scegli quale leggere in "Conto della banca da leggere".

Se sul conto c'erano già movimenti importati dal CSV, la prima lettura parte dal
giorno dopo l'ultimo, così non si creano doppioni.

## Il conto personale dell'altra persona dello spazio

Ognuno ha il suo spazio **Personale**, creato da solo alla registrazione: i
conti e i movimenti che ci stanno li vede solo chi lo possiede. Il cointestato
sta nello spazio di coppia e lo vedono entrambi, con il collegamento alla banca
già fatto da chi l'ha collegato per primo (non va ricollegato).

Per collegare anche il conto personale dell'altra persona:

1. Chi ha creato lo spazio di coppia va in **Profilo → Invita** e manda il
   codice all'altra persona, che si registra nell'app e lo inserisce nel
   Cruscotto in "Hai ricevuto un codice di invito?".
2. Nel Cruscotto preme **Crea** su "Inizia dal tuo conto personale".
3. Nel [Control Panel](https://enablebanking.com/cp/applications) di Enable
   Banking, sull'applicazione di Gestione Fondi, **Link accounts**: sceglie
   Revolut e accede con il **proprio** Revolut. In modalità gratuita l'app legge
   solo i conti collegati qui.
4. Nell'app, **Movimenti → Banca → Collega** sul suo conto personale.

In alto in Cruscotto e Movimenti la scelta **Tutto · Personale · Coppia**
mostra tutti i conti, solo i propri personali o solo quelli condivisi. Resta
salvata sul dispositivo.

## Aprire il collegamento a tutti gli utenti

La modalità gratuita di Enable Banking ("restricted production") legge solo i
conti collegati nel Control Panel, con la persona presente per dare il consenso
alla propria banca. Perché chiunque possa collegare la propria banca dall'app
serve la produzione completa: un contratto con Enable Banking (verifica
dell'azienda e prezzo per conto collegato al mese, su preventivo scrivendo a
<info@enablebanking.com>). L'app è già pronta per quel momento:

1. Firmato il contratto, in Supabase → **Edge Functions → Secrets** aggiungi
   `BANCA_MODALITA` = `aperta`. Non serve ripubblicare né la funzione né l'app.
2. La funzione risponde `{"modalita":"aperta"}` su `GET banca/stato` e la pagina
   Banca smette di dire "su richiesta" e di proporre "Chiedi l'abilitazione".
3. Aggiorna il sito (`strumenti/sito/p2.py`, sezione "Perché su richiesta").

Senza il secret, o con qualsiasi altro valore, la modalità è **ristretta**: la
pagina Banca avvisa e offre due strade: **Usa la tua applicazione Enable
Banking** (sotto) oppure **Chiedi l'abilitazione del tuo conto** (anche **Chiedi
l'abilitazione** sotto un conto il cui collegamento non è riuscito). La richiesta
arriva nella tabella `segnalazioni` con banca e paese, mai l'IBAN. Per abilitare
davvero il conto va fatto **Link accounts** nel Control Panel insieme alla
persona, che si autentica con la propria banca.

## Modalità "chiave propria": ogni utente con la propria applicazione

È la strada gratuita e nelle regole di Enable Banking ("free for personal use of
your own accounts"): ogni utente crea la **propria** applicazione Enable Banking,
collega i propri conti e dà all'app il suo ID e la sua chiave. I passi per
l'utente sono nella pagina Banca › "Usa la tua applicazione Enable Banking" e sul
sito ([collegamento-banca.html](https://costantinonuzzo.github.io/gestione-fondi/collegamento-banca.html#chiave-propria)).
Come Privacy policy e Terms of service URL registra le pagine del sito
(`…github.io/gestione-fondi/privacy.html` e `termini.html`, che l'app mostra
con il bottone per copiarle). Come Redirect URL l'utente registra lo stesso `…/functions/v1/banca/ritorno`
dell'app (la funzione lo mostra in `GET banca/stato`).

Lato server:

- Tabella `public.bank_credentials` (una riga per utente: `app_id`, `chiave`
  cifrata) e colonna `bank_connections.chiave_propria`. SQL una tantum:
  [`supabase/aggiornamenti/2026-12-12_banca_chiave_propria.sql`](../supabase/aggiornamenti/2026-12-12_banca_chiave_propria.sql)
  (già in `installazione_completa.sql`). RLS senza policy e nessun permesso a
  `authenticated`: la legge solo la funzione.
- `POST banca/credenziali {app_id, chiave}`: la funzione controlla la forma,
  importa la chiave, fa una chiamata di prova a Enable Banking firmata con quella
  coppia (se la rifiuta: errore 400 chiaro) e salva la chiave cifrata con
  AES-256-GCM. La chiave di cifratura si ricava dal secret `BANCA_CIFRATURA` se
  c'è, altrimenti dalla chiave segreta del progetto: in entrambi i casi non sta
  nel database. Se un giorno ruoti quel segreto, gli utenti reinseriscono la
  chiave (la funzione risponde "non è leggibile: inseriscila di nuovo").
- `POST banca/rimuovi_credenziali`: chiude le sessioni dei collegamenti fatti
  con quella applicazione, li segna `revocato` e cancella la riga. Cancellando
  l'account la riga sparisce da sola (`on delete cascade`).
- Ogni collegamento ricorda con quale applicazione è nato (`chiave_propria`) e
  usa la stessa per leggere e scollegare; chi ha la propria applicazione la usa
  anche per l'elenco delle banche e i nuovi collegamenti, gli altri usano quella
  di chi gestisce l'app (se c'è).

## Aggiornamenti automatici e avvisi

- **App aperta**: i movimenti si rileggono all'apertura, quando l'app torna in
  primo piano e, se resta aperta (es. sul PC), da sola ogni 4 ore circa.
- **Telefono, app chiusa**: circa ogni 6 ore Android legge la banca, scarica i
  movimenti dell'altra persona e manda gli avvisi. Si spegne in **Profilo →
  Avvisi → Controlla anche ad app chiusa**. Senza l'utente presente la banca
  concede 4 letture al giorno, per questo non si legge più spesso.
- **Movimenti in attesa**: come su Revolut, quelli che la banca mostra ma non
  ha ancora contabilizzato sono già scalati dal saldo e compaiono tra i
  movimenti con la clessidra e la scritta "In attesa". Quando la banca li
  contabilizza diventano definitivi (categoria ed etichette restano); se il
  pagamento non va a buon fine spariscono e i soldi rientrano.
- **Avvisi** (Profilo → Avvisi): riepilogo dei movimenti nuovi, spese sopra
  una soglia, spese sul conto cointestato inserite dall'altra persona o arrivate
  dalla banca, possibili addebiti doppi, budget all'80% e superati.

## Problemi comuni

- **"Il server non è ancora pronto"**: la funzione non è pubblicata (passo 4) o
  mancano i secret (passo 3).
- **"La chiave ENABLE_BANKING_PRIVATE_KEY non è leggibile"**: incolla di nuovo
  tutto il file `.pem`.
- **Errore della banca durante il consenso**: in modalità gratuita il conto deve
  essere collegato prima nel Control Panel di Enable Banking (passo 1).
- **"Consenso scaduto"**: premi **Ricollega**.
