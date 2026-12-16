# -*- coding: utf-8 -*-
SITO = 'https://costantinonuzzo.github.io/gestione-fondi/'
# Indirizzo di ritorno della funzione banca (lo stesso che l'app mostra nella pagina della chiave propria)
RITORNO = 'https://nvnaxqrtyxozflxwqddr.supabase.co/functions/v1/banca/ritorno'
COME_INIZIARE = '''
<h1>Guida all'app</h1>
<p>Come si usa Gestione Fondi, area per area. In quattro righe: crea i conti, porta dentro i movimenti (estratto conto o a mano), lascia che l'app li metta in ordine e guarda il Cruscotto. Al primo avvio l'app ti accompagna con una guida in quattro passi; qui trovi la stessa guida per esteso. Cosa fa ogni area è in <a href="funzioni.html">Funzioni</a>.</p>

<div class="indice"><strong>In questa pagina</strong>
<ol>
  <li><a href="#passi">I primi quattro passi</a></li><li><a href="#spazi">Spazi e sezioni</a></li><li><a href="#conti">Conti</a></li>
  <li><a href="#movimenti">Movimenti</a></li><li><a href="#scadenze">Scadenze e abbonamenti</a></li><li><a href="#pianifica">Pianifica</a></li>
  <li><a href="#analisi">Analisi e Cruscotto</a></li><li><a href="#coppia">In coppia</a></li><li><a href="#risparmi">Risparmi, investimenti, mutui</a></li>
  <li><a href="#esporta">Esportare, 730, garanzie</a></li><li><a href="#sicurezza">Sicurezza e dati</a></li><li><a href="#offline">Senza connessione</a></li>
  <li><a href="#ovunque">Sul telefono e per tutti</a></li>
</ol></div>

<h2 id="passi">I primi quattro passi</h2>
<ol class="passi">
  <li><strong>Come userai l'app.</strong> Da solo, oppure in coppia: una persona crea lo spazio di coppia e invita l'altra con un codice dal Profilo. Si può cambiare idea anche dopo.</li>
  <li><strong>Il primo conto.</strong> Il conto che usi tutti i giorni, con il saldo di oggi come punto di partenza. Consigliato anche un conto Contanti per i soldi nel portafoglio.</li>
  <li><strong>I movimenti.</strong> Importa l'estratto conto della banca, inseriscili a mano, o entrambe le cose.</li>
  <li><strong>Dove trovi le cose.</strong> Cinque aree: Cruscotto, Movimenti, Pianifica, Analisi, Profilo.</li>
</ol>
<div class="nota"><p>Hai saltato la guida? La ritrovi in <strong>Profilo › App › Come iniziare</strong>, e il Cruscotto ti propone "Inizia la guida" finché non hai un conto.</p></div>

<h2 id="spazi">Spazi e sezioni</h2>
<p>Ogni dato sta in uno spazio. Lo spazio Personale lo vedi solo tu; lo spazio di coppia lo vedete in due e ci vanno i conti e le spese in comune.</p>
<ul>
  <li>In alto a destra nel Cruscotto, nei Movimenti e in Analisi scegli cosa guardare: Tutto, Personale o la coppia.</li>
  <li>Lo spazio di coppia lo crea una persona sola e invita l'altra dal Profilo con un codice. L'altra persona si registra, inserisce il codice nel Cruscotto ed entra.</li>
  <li>I conti personali non arrivano mai sul dispositivo dell'altra persona.</li>
</ul>

<h2 id="conti">Conti</h2>
<p>Un conto per ogni posto dove stanno i tuoi soldi: conto corrente, carta prepagata, contanti, conto deposito, salvadanaio, investimenti, mutui e prestiti.</p>
<ul>
  <li>Cruscotto › Conti › "Aggiungi conto". Il saldo di partenza è quello del giorno in cui lo crei: se poi importi un estratto conto, l'app lo allinea.</li>
  <li>Il conto deposito e il salvadanaio si possono legare al conto da cui si riempiono: i trasferimenti si riconoscono da soli e gli interessi si calcolano come fa la banca.</li>
  <li>Toccando un conto si apre la sua pagina: Contanti, deposito, investimenti e mutuo hanno strumenti dedicati (prelievi e prestiti, interessi, posizioni, piano di ammortamento).</li>
  <li>Il saldo non torna? "Aggiorna valore" scrive una correzione del saldo alla data che scegli, senza toccare i movimenti.</li>
</ul>

<h2 id="movimenti">Movimenti</h2>
<p>Spese, entrate e trasferimenti. Arrivano in tre modi, anche insieme.</p>
<ul>
  <li><strong>Estratto conto:</strong> dalla tua banca esporta i movimenti (Revolut: conto › Estratto conto › Excel o CSV), poi Movimenti › ⋮ › "Importa estratto conto". Con un'altra banca indichi una volta quali colonne sono data, descrizione e importo; l'app se lo ricorda. Quelli già presenti non si duplicano.</li>
  <li><strong>A mano:</strong> il bottone + apre il foglio "Aggiungi" con spesa, entrata, trasferimento tra conti, scontrino e scadenza. Nella scheda l'importo è in alto e sotto ci sono le categorie che usi di più; la foto dello scontrino compila importo, data e negozio da sola.</li>
  <li><strong>Banca collegata:</strong> movimenti automatici in sola lettura. Se per il tuo conto non è ancora abilitato, da Movimenti › ⋮ › Banca puoi usare la tua applicazione Enable Banking (gratuita, passi guidati) o chiedere l'abilitazione con un tocco. I passi e i tre indirizzi da copiare sono nella pagina <a href="collegamento-banca.html">Collegare la banca</a>.</li>
  <li>Le categorie si assegnano da sole dalle descrizioni; quelle "da smistare" le confermi tu una volta e l'app impara.</li>
  <li>Un prelievo al bancomat è un trasferimento verso i Contanti, non una spesa. Una spesa in valuta si scrive nella sua valuta: l'app la converte al cambio BCE del giorno.</li>
  <li>Toccando un movimento lo modifichi, lo dividi tra più categorie, gli alleghi uno scontrino, lo segni come acquisto a rate o come spesa condivisa.</li>
</ul>

<h2 id="scadenze">Scadenze e abbonamenti</h2>
<p>Pianifica › Scadenze raccoglie quello che paghi regolarmente, raggruppato per settore: casa, utenze, trasporti, salute, abbonamenti, assicurazioni e così via.</p>
<ul>
  <li>L'app <strong>propone</strong> le scadenze dai movimenti ripetuti: le confermi con un tocco, con la frequenza e l'importo già compilati. Quelle annuali (bollo, polizze) hanno bisogno di due pagamenti per essere riconosciute.</li>
  <li><strong>Rincari</strong>: quando un abbonamento o una bolletta sale, lo vedi tra i punti di attenzione e in Scadenze › Abbonamenti, con "Aggiorna" per allineare l'importo.</li>
  <li><strong>Acquisti a rate</strong>: i pagamenti Klarna, Scalapay, PayPal in 3 rate e simili vengono riconosciuti; da un movimento puoi anche dire "È un acquisto a rate" e indicare quante rate sono.</li>
  <li>In alto scegli <strong>Elenco</strong> o <strong>Calendario</strong>: il calendario mostra le scadenze giorno per giorno con il saldo previsto.</li>
  <li>Le scadenze entrano in "Quanto posso spendere", nella previsione e nel calendario dell'Analisi; i promemoria arrivano come notifiche (sul telefono anche ad app chiusa, sul PC con l'app aperta).</li>
</ul>

<h2 id="pianifica">Pianifica</h2>
<p>Quello che deve ancora succedere, in quattro schede: Scadenze, Budget, Risparmi e Viaggi. In Risparmi scegli in alto Piano, Obiettivi o Da parte.</p>
<ul>
  <li><strong>Budget</strong> per categoria con il riporto da un mese all'altro: quello che non spendi a novembre resta per dicembre. La card "Dove vanno le entrate di un mese normale" mostra assegnato e non assegnato.</li>
  <li><strong>Obiettivi</strong>: una cifra, una data, il conto dove accumuli; l'app dice il versamento mensile che serve e come procede.</li>
  <li><strong>Da mettere da parte</strong>: il piano di risparmio mensile con tre intensità; il simulatore "cosa succede se" prova uno stipendio nuovo (anche dal lordo) o una spesa fissa in più.</li>
  <li><strong>Fondo di emergenza</strong>: dalla Salute, "Quanti mesi servono a te?" fa quattro domande e tara l'obiettivo sulla tua situazione.</li>
  <li><strong>Viaggi</strong>: un budget per il viaggio, la valuta del posto con il cambio BCE già pronto, le spese raccolte in un punto solo.</li>
</ul>

<h2 id="analisi">Analisi e Cruscotto</h2>
<p>Il Cruscotto dice quanto puoi spendere oggi e come va il mese; l'Analisi guarda indietro e avanti.</p>
<ul>
  <li>Il Cruscotto lo componi tu: ⋮ › "Personalizza il cruscotto" (o il bottone in fondo) per accendere, spegnere e spostare i moduli, compresi Prossime scadenze, Budget del mese e Obiettivi di risparmio. "Ripristina" torna com'era all'inizio.</li>
  <li>Strumenti: nel Cruscotto ne restano 4, quelli con la stella in "Tutti gli strumenti".</li>
  <li>"Quanto posso spendere": saldo disponibile meno le scadenze fino al prossimo stipendio e la quota del piano. Toccandolo vedi il dettaglio e la cifra al giorno.</li>
  <li>Previsione del saldo a fine mese con la fascia di incertezza e la stagionalità del tuo anno; "Com'è andata" confronta la previsione del mese scorso con la realtà.</li>
  <li>Salute finanziaria in 7 indicatori, con lo storico mese per mese e i consigli collegati: ogni consiglio ha un'azione (crea la scadenza, aggiorna l'importo, imposta il budget).</li>
  <li>Analisi › Mese: categorie, confronto con la media e con l'anno scorso. Analisi › Anno: colonne, "Com'è fatto il tuo anno" con i mesi cari. Flusso dei soldi e Calendario completano il quadro.</li>
  <li>Patrimonio netto nel tempo, "Il tuo anno" come resoconto annuale.</li>
</ul>

<h2 id="coppia">In coppia</h2>
<p>Le spese comuni si dividono con la regola che scegliete voi: a metà o in proporzione al reddito.</p>
<ul>
  <li>Ogni spesa del conto comune dice chi l'ha pagata; a fine mese l'app calcola chi deve a chi e con "Pareggia" chiudete il conto.</li>
  <li>Per le quote in proporzione al reddito ognuno indica le proprie entrate: l'altra persona vede solo la quota che ne risulta.</li>
  <li>Il resoconto di coppia arriva il primo del mese, se lo volete, pronto da copiare in un messaggio.</li>
  <li>"Amici e rimborsi" tiene i conti con gli altri: cene anticipate, prestiti, rimborsi attesi, anche in contanti.</li>
</ul>

<h2 id="risparmi">Risparmi, investimenti, mutui</h2>
<ul>
  <li><strong>Conto deposito</strong>: dalla pagina del conto imposti il piano (per Revolut i canoni e i tassi sono già noti) e l'app scrive gli interessi ogni mese come fa la banca; "Aggiorna saldo" controlla che il tasso vero corrisponda. "Quale piano mi conviene?" confronta i canoni con gli interessi sul tuo saldo.</li>
  <li><strong>Proiezione</strong>: fra 1, 3, 5 e 10 anni, con il versamento mensile che scegli, al netto della ritenuta e dell'inflazione.</li>
  <li><strong>Investimenti</strong>: su un conto di tipo investimenti aggiungi le posizioni (ETF, azioni, fondi, obbligazioni, titoli di Stato, cripto) con quantità e prezzo di carico; aggiorni i prezzi quando vuoi e vedi guadagno, rendimento, imposte stimate e composizione.</li>
  <li><strong>Mutui e prestiti</strong>: su un conto di tipo prestito imposti importo, tasso, durata o rata e l'app costruisce il piano, il TAEG e la pagina "Estinzione anticipata: conviene?". Dal Simulatore puoi provare una rata prima di firmare.</li>
</ul>

<h2 id="esporta">Esportare, 730, garanzie</h2>
<ul>
  <li>Cruscotto › Tutti gli strumenti › Esporta: movimenti in CSV o Excel e il resoconto in PDF per 1, 3, 6 o 12 mesi, per spazio.</li>
  <li>Cruscotto › Tutti gli strumenti › Spese 730: farmacia, visite, scuola, sport dei figli e le altre voci detraibili dell'anno, con gli scontrini allegati, da esportare per il commercialista.</li>
  <li>Cruscotto › Tutti gli strumenti › Garanzie: ogni acquisto con la scadenza della garanzia e lo scontrino; l'app avvisa prima che scada.</li>
</ul>

<h2 id="sicurezza">Sicurezza e dati</h2>
<p>I dati stanno sul tuo dispositivo e su un server in Europa, e si sincronizzano tra i tuoi dispositivi.</p>
<ul>
  <li>Profilo › Sicurezza: PIN o impronta all'apertura, e dopo quanto tempo l'app si blocca.</li>
  <li>Profilo › Banca e dati: backup completo in un file, che si reimporta da un dispositivo nuovo; sul PC anche automatico, ogni settimana in una cartella a scelta.</li>
  <li>Profilo › riquadro con la tua email › Account › "Elimina account" (in fondo, in rosso) cancella tutto per sempre; lo spazio di coppia passa all'altra persona. Dettagli nella pagina <a href="cancellazione-account.html">Cancellazione dell'account</a>.</li>
  <li>Profilo › App › "Segnala un problema": racconti cosa è successo e arriva a chi sviluppa l'app, con il registro degli errori se vuoi; funziona anche senza rete.</li>
</ul>

<h2 id="offline">Senza connessione</h2>
<p>L'app funziona anche senza internet: tutto si salva sul dispositivo e parte verso il server appena torna la rete.</p>
<ul>
  <li>Se resti offline con modifiche in attesa, una riga in basso (sul PC in alto) te lo dice e sparisce da sola.</li>
  <li>Profilo › Avanzate mostra lo stato della sincronizzazione e quante modifiche aspettano.</li>
  <li>Banca, inviti ed "Elimina account" hanno bisogno della rete: se manca, l'app lo dice e basta riprovare.</li>
  <li>Se la sessione scade torni all'accesso con l'email già scritta: i dati sul dispositivo restano.</li>
</ul>

<h2 id="ovunque">Sul telefono e per tutti</h2>
<p>La stessa app su Windows e Android: sul telefono le cinque aree stanno nella barra in basso, sul PC nella barra laterale.</p>
<ul>
  <li>Profilo › App › Aspetto: tema chiaro o scuro, testo più grande e contrasto alto, oppure segue le impostazioni del sistema.</li>
  <li>Il widget "Saldo e spese" per la schermata iniziale di Android mostra saldo e spese del mese; toccandolo apri un nuovo movimento.</li>
  <li>Quando c'è una versione nuova, il Profilo lo dice e la scarichi da lì. <a href="scarica.html">Scarica e installa</a>.</li>
</ul>
'''

BANCA = f'''
<h1>Collegare la banca</h1>
<p class="data">Facoltativo, in sola lettura, con il tuo consenso. Si fa dall'app, in Movimenti › ⋮ › Banca: qui trovi come funziona, gli indirizzi da copiare e cosa fare se qualcosa non va.</p>

<section class="indirizzi" aria-labelledby="indirizzi">
<h2 id="indirizzi">I tre indirizzi per Enable Banking</h2>
<p>Quando crei la tua applicazione su Enable Banking, copia questi indirizzi nei campi con lo stesso nome. Sono gli stessi che l'app mostra al passo 2 di "Usa la tua applicazione Enable Banking".</p>
<dl>
  <div class="indirizzo"><dt>Redirect URL</dt><dd><code>{RITORNO}</code><button class="bottone contorno piccolo" type="button" data-copia="{RITORNO}" aria-label="Copia il Redirect URL">Copia</button></dd></div>
  <div class="indirizzo"><dt>Privacy policy URL</dt><dd><code>{SITO}privacy.html</code><button class="bottone contorno piccolo" type="button" data-copia="{SITO}privacy.html" aria-label="Copia il Privacy policy URL">Copia</button></dd></div>
  <div class="indirizzo"><dt>Terms of service URL</dt><dd><code>{SITO}termini.html</code><button class="bottone contorno piccolo" type="button" data-copia="{SITO}termini.html" aria-label="Copia il Terms of service URL">Copia</button></dd></div>
</dl>
<p class="piccolo-testo">Il Redirect URL è la pagina del server dell'app a cui la banca ti rimanda dopo il consenso. Nessuno di questi indirizzi dà accesso ai tuoi dati.</p>
</section>

<h2 id="come-funziona">Come funziona</h2>
<p>Con il collegamento l'app legge da sola saldo e movimenti del conto, senza scaricare l'estratto conto. Passa per <strong>Enable Banking</strong>, un intermediario autorizzato secondo la direttiva europea sui pagamenti (PSD2): sei tu a dare il consenso alla tua banca, nella pagina della banca, e l'app riceve solo il permesso di leggere.</p>
<ul class="pulita">
  <li>I movimenti arrivano a ogni apertura dell'app (al massimo ogni 4 ore, o subito con "Aggiorna ora") e passano dalle stesse regole dell'estratto conto: categorie automatiche, scadenze riconosciute, nessun doppione.</li>
  <li>Sul telefono, con "Controlla anche ad app chiusa" attivo, la lettura avviene circa ogni 6 ore anche se l'app è chiusa, e con lei gli avvisi. Sul PC la lettura avviene solo con l'app aperta.</li>
  <li>I pagamenti ancora in attesa vengono scalati subito dal saldo, come su Revolut, e compaiono tra i movimenti con la clessidra: quando la banca li contabilizza diventano definitivi, se non vanno a buon fine spariscono e i soldi rientrano.</li>
  <li>L'app <strong>non può</strong> fare pagamenti, bonifici o spostare soldi: il consenso è solo di lettura.</li>
</ul>

<h2 id="consenso">Il consenso</h2>
<ul>
  <li>Dura al massimo <strong>180 giorni</strong> (alcune banche meno). La pagina Banca dice quanti giorni mancano e, verso la fine, propone <strong>Rinnova consenso</strong>.</li>
  <li>Lo revochi quando vuoi da Movimenti › ⋮ › Banca › <strong>Scollega</strong>, o dalla tua banca. Scollegando, i movimenti già importati restano, a meno che tu non scelga di toglierli.</li>
  <li>In coppia, il conto cointestato collegato da una persona è collegato per entrambe: non va rifatto.</li>
</ul>

<h2 id="chiave-propria">Collegare con la tua applicazione Enable Banking</h2>
<p>È la strada consigliata ed è gratuita: Enable Banking permette a chiunque di leggere i propri conti con una propria applicazione ("restricted production"). Nell'app la trovi in Movimenti › ⋮ › Banca › <strong>Usa la tua applicazione Enable Banking</strong>, che ti accompagna in questi passi.</p>
<ol class="passi">
  <li>Vai su <a href="https://enablebanking.com/cp/applications">enablebanking.com</a> e registrati con la tua email: arriva un link di accesso, senza password.</li>
  <li>In <em>Applications</em> crea una nuova applicazione: ambiente <strong>Production</strong>, un nome a piacere e <a href="#indirizzi">i tre indirizzi in cima a questa pagina</a> (Redirect URL, Privacy policy URL, Terms of service URL).</li>
  <li>Fai generare la chiave al browser e scarica il file <code>.pem</code>: il suo nome è l'ID dell'applicazione. Conservalo, Enable Banking non lo mostra più.</li>
  <li>Nell'applicazione premi <em>Activate by linking accounts</em> e collega i tuoi conti autenticandoti con la tua banca: nell'uso gratuito si leggono solo questi.</li>
  <li>Nell'app incolla l'ID e il contenuto del file <code>.pem</code> (o scegli il file) e salva. Poi, in Banca, tocca <strong>Collega</strong> sul tuo conto e scegli la tua banca.</li>
</ol>
<div class="nota"><p><strong>Dove va la chiave.</strong> Viaggia cifrata verso il server dell'app, che la prova con Enable Banking e la salva cifrata; non compare più in chiaro e nessun altro utente può leggerla. Puoi rimuoverla quando vuoi da "Gestisci": i conti collegati con quella applicazione si scollegano, i movimenti già importati restano.</p></div>

<h2 id="su-richiesta">Perché il collegamento è "su richiesta"</h2>
<p>L'app usa Enable Banking nella modalità gratuita per uso personale, che legge soltanto i conti abilitati nel pannello di chi gestisce l'app. Per questo, se non usi la tua applicazione, la pagina Banca avvisa che il collegamento diretto è su richiesta e offre <strong>Chiedi l'abilitazione del tuo conto</strong>: la richiesta arriva a chi sviluppa l'app con il nome della banca e il paese, mai l'IBAN. L'abilitazione va fatta insieme, perché il consenso alla banca lo dai tu.</p>
<p>Quando il collegamento sarà aperto a tutti, l'avviso sparirà da solo, senza aggiornare l'app.</p>
<div class="nota ok"><p><strong>Senza collegamento</strong> l'importazione dell'estratto conto fa lo stesso lavoro con qualunque banca: Revolut è riconosciuto subito, per le altre indichi una volta quali colonne sono data, descrizione e importo. Revolut: conto › Estratto conto › Excel o CSV, poi Movimenti › ⋮ › Importa estratto conto.</p></div>

<h2 id="collegare-il-conto">Collegare il conto</h2>
<ol class="passi">
  <li>Movimenti › ⋮ › <strong>Banca</strong> (oppure Profilo › Banca e dati › Collegamento con la banca) e <strong>Collega</strong> sul conto dell'app.</li>
  <li>Scegli il paese e la banca (ci sono tutti i paesi europei; per Revolut con IBAN LT scegli "Lituania") e dai il consenso nella pagina che si apre.</li>
  <li>Torna all'app: arrivano i movimenti degli ultimi 90 giorni. Se la banca autorizza più conti insieme, scegli quale leggere in "Conto della banca da leggere".</li>
</ol>
<p>Se sul conto c'erano già movimenti importati dall'estratto, la prima lettura parte dal giorno dopo l'ultimo, così non si creano doppioni.</p>

<h2 id="saldo">Saldo e movimenti in attesa</h2>
<p>L'app segue il saldo <em>disponibile</em>, quello che vedi sulla carta. A ogni lettura la pagina Banca mostra "Saldo della banca" accanto a quello dell'app e, se non corrispondono, l'app scrive da sola una correzione "Allineamento al saldo della banca", visibile tra i movimenti. Se hai aggiunto a mano un movimento dopo l'ultima lettura, la differenza viene segnalata nel Cruscotto e la sistemi con <strong>Allinea il saldo</strong>.</p>

<h2 id="problemi">Problemi comuni</h2>
<details><summary>"Il server non è ancora pronto" o "Nessuna connessione con il server"</summary><p>La funzione che parla con la banca non risponde: riprova fra qualche minuto. Se continua, manda una segnalazione da Profilo › App › Segnala un problema.</p></details>
<details><summary>Errore della banca durante il consenso, o "Nessun conto autorizzato dalla banca"</summary><p>Il conto deve essere abilitato prima: con la tua applicazione Enable Banking oppure da chi gestisce l'app (sotto il conto compare <strong>Chiedi l'abilitazione</strong>). Se usi la tua applicazione, controlla che sia salvata nell'app e di aver fatto "Activate by linking accounts" proprio con quel conto. Intanto usa l'estratto conto.</p></details>
<details><summary>"Enable Banking non riconosce questa coppia ID e chiave"</summary><p>L'ID è il nome del file .pem senza ".pem", e la chiave è tutto il contenuto di quel file, comprese le righe BEGIN e END. Se hai creato più applicazioni, ID e chiave devono essere della stessa.</p></details>
<details><summary>Enable Banking rifiuta l'indirizzo di ritorno</summary><p>Copialo con il bottone <a href="#indirizzi">qui sopra</a> o dall'app, senza spazi prima o dopo: deve finire con <code>/functions/v1/banca/ritorno</code> e iniziare con <code>https://</code>.</p></details>
<details><summary>Nel conto compaiono i movimenti di un'altra persona</summary><p>Il collegamento ha letto i conti sbagliati. Succede se la banca è stata collegata prima di salvare la propria applicazione Enable Banking nell'app, se alla pagina della banca è entrato l'account di un'altra persona (per esempio facendo tutto dal suo telefono) o se nel proprio Control Panel di Enable Banking sono collegati conti non propri. Per rimediare: in Movimenti › ⋮ › Banca tocca <strong>Scollega</strong> e spunta <strong>Togli anche i movimenti arrivati dalla banca</strong>; controlla che la tua applicazione sia salvata; poi tocca <strong>Collega</strong> dal tuo telefono, entra con il tuo account della banca e scegli il tuo conto in "Conto della banca da leggere". Restano solo i movimenti scritti a mano o importati da un estratto.</p></details>
<details><summary>Il saldo nell'app è diverso da quello della banca</summary><p>Tocca <strong>Aggiorna ora</strong> in Movimenti › ⋮ › Banca per rileggere subito la banca: i pagamenti in attesa vengono scalati come su Revolut e, se resta una differenza, l'app si allinea da sola con una correzione visibile tra i movimenti. Se la differenza nasce da un movimento scritto a mano dopo la lettura, usa <strong>Allinea il saldo</strong>.</p></details>
<details><summary>"Consenso scaduto"</summary><p>Sono passati i giorni concessi dalla banca: premi <strong>Ricollega</strong> e dai di nuovo il consenso.</p></details>
<details><summary>Movimenti doppi dopo il collegamento</summary><p>Non dovrebbe succedere: l'app confronta data, importo e descrizione. Se vedi un doppione, segnalalo con i due movimenti coinvolti.</p></details>

<h2 id="per-chi-installa">Per chi installa l'app per conto proprio</h2>
<p>Il codice è pubblico. Chi vuole far girare la propria copia dell'app con il proprio progetto Supabase e la propria applicazione Enable Banking trova i passi (chiavi, secret, pubblicazione della funzione) nella guida tecnica <a href="https://github.com/Costantinonuzzo/gestione-fondi/blob/main/docs/collegamento-banca.md">collegamento-banca.md</a> su GitHub. In quel caso il Redirect URL è quello del proprio progetto Supabase.</p>
'''

# Le domande frequenti, dentro la pagina Aiuto (assistenza.html), con il filtro
DOMANDE_ELENCO = '''
<form class="filtro" role="search"><input type="search" data-filtro="elenco-domande" placeholder="Cerca una domanda: password, banca, coppia…" aria-label="Cerca tra le domande"><span class="conteggio" aria-live="polite"></span></form>
<div class="comandi"><button class="bottone contorno piccolo" type="button" data-apri-tutte>Apri tutte</button><button class="bottone contorno piccolo" type="button" data-chiudi-tutte>Chiudi tutte</button></div>
<p class="vuoto vuoto-filtro nascosto">Nessuna domanda con queste parole. Prova la <a href="come-iniziare.html">guida</a> o <a href="#segnala">segnalalo dall'app</a>.</p>

<div id="elenco-domande">
<h3>L'app</h3>
<details><summary>Quanto costa?</summary><p>Niente. È un progetto personale e gratuito, senza abbonamenti. L'app per Android si mantiene con un piccolo banner pubblicitario di Google in fondo al Cruscotto e ai Movimenti; quella per Windows non ha pubblicità. Le scelte sugli annunci si cambiano da Profilo › App › Scelte sulla pubblicità.</p></details>
<details><summary>Su quali dispositivi funziona?</summary><p>Android (7.0 o più recente) e Windows (10 o 11, 64 bit), con lo stesso account su tutti. iPhone e Mac non ancora. <a href="scarica.html">Scarica e installa</a>.</p></details>
<details><summary>Funziona senza connessione?</summary><p>Sì. Tutto si salva prima sul dispositivo; appena c'è la rete si sincronizza con il server e con gli altri tuoi dispositivi. Servono la rete solo per registrarsi, collegare la banca, invitare qualcuno e cancellare l'account.</p></details>
<details><summary>Non riesco a registrarmi: "le registrazioni sono chiuse".</summary><p>L'app è in fase di prova e le registrazioni vengono aperte a gruppi. Riprova più avanti, oppure chiedi un invito a chi ti ha parlato dell'app.</p></details>
<details><summary>Ho dimenticato la password.</summary><p>Nella pagina di accesso tocca "Password dimenticata": ricevi un codice via email e scegli una password nuova. I dati non si perdono.</p></details>
<details><summary>Come aggiorno l'app?</summary><p>Profilo › App › Controlla aggiornamenti: se c'è una versione nuova la scarichi da lì e la installi sopra quella che hai. <a href="scarica.html#novita">Le novità di ogni versione</a>.</p></details>
<details><summary>Android o Windows avvisano che l'app non è riconosciuta.</summary><p>È normale per un'app che non arriva ancora dagli store e non ha una firma digitale commerciale. Su Android scegli "Installa comunque", su Windows "Ulteriori informazioni › Esegui comunque". Il codice è pubblico e ogni versione è compilata automaticamente da GitHub.</p></details>

<h3>I dati</h3>
<details><summary>Dove stanno i miei dati?</summary><p>Sul tuo dispositivo e su un server nell'Unione Europea (Supabase), con regole di accesso applicate dal database stesso: ogni persona vede solo i propri spazi. Nessuno li vende, nessuno li analizza. <a href="privacy.html">Informativa sulla privacy</a>.</p></details>
<details><summary>Posso esportare tutto?</summary><p>Sì: Cruscotto › Tutti gli strumenti › Esporta per CSV, Excel e PDF; Profilo › Banca e dati › Crea un backup completo, che si reimporta su un dispositivo nuovo.</p></details>
<details><summary>Come cancello l'account?</summary><p>Profilo › riquadro con la tua email › Account › Elimina account: scrivi ELIMINA e confermi. È immediato e definitivo. <a href="cancellazione-account.html">Tutti i dettagli</a>.</p></details>
<details><summary>La foto dello scontrino va su internet?</summary><p>Il testo viene letto sul dispositivo. La foto viene poi salvata nel tuo spazio sul server, per vederla dagli altri tuoi dispositivi; nessun altro la riceve.</p></details>

<h3>Banca e movimenti</h3>
<details><summary>Devo collegare la banca?</summary><p>No. Puoi importare l'estratto conto, scrivere i movimenti a mano o fotografare gli scontrini. Il collegamento diretto è facoltativo e in questa fase disponibile su richiesta. <a href="collegamento-banca.html">Come funziona</a>.</p></details>
<details><summary>Quali banche posso importare?</summary><p>Tutte quelle che esportano l'estratto in Excel o CSV. Revolut è riconosciuto subito; per le altre indichi una volta quali colonne sono data, descrizione e importo, e l'app se lo ricorda.</p></details>
<details><summary>Le categorie sono sbagliate.</summary><p>Correggile una volta: l'app impara la regola e la applica ai movimenti successivi con la stessa descrizione. Le voci "da smistare" sono quelle su cui non è sicura.</p></details>
<details><summary>Un prelievo al bancomat conta come spesa?</summary><p>No: è un trasferimento verso il conto Contanti. Le spese vere le registri quando spendi i contanti, dalla pagina Contanti o con "Nuovo".</p></details>
<details><summary>Il saldo del conto collegato non corrisponde a quello della banca.</summary><p>Apri Movimenti › ⋮ › Banca e tocca <strong>Aggiorna ora</strong>: l'app rilegge la banca, scala i pagamenti in attesa come fa Revolut e, se resta una differenza, si allinea da sola con una correzione visibile tra i movimenti. Se la differenza nasce da un movimento che hai scritto a mano dopo la lettura, tocca <strong>Allinea il saldo</strong>. <a href="collegamento-banca.html">Come funziona</a>.</p></details>
<details><summary>Posso registrare spese in un'altra valuta?</summary><p>Sì: bottone + › Spesa, poi tocca "Pagato in un'altra valuta?". L'importo si converte in euro al cambio della Banca Centrale Europea del giorno e l'originale resta nelle note. Nei viaggi il cambio è già precompilato.</p></details>

<h3>In coppia</h3>
<details><summary>Cosa vede l'altra persona?</summary><p>Solo lo spazio di coppia: conto in comune, spese condivise, regole di divisione. I tuoi conti personali e i loro movimenti non arrivano mai sul suo dispositivo.</p></details>
<details><summary>Come si entra nello spazio di coppia?</summary><p>Chi lo ha creato va in Profilo › Coppia e spazi › Invita e manda il codice; l'altra persona si registra e inserisce il codice nel Cruscotto. Il codice vale sette giorni ed è legato all'indirizzo email invitato.</p></details>
<details><summary>Come si dividono le spese?</summary><p>A metà, oppure in proporzione al reddito: ognuno indica le proprie entrate e l'app calcola le quote. A fine mese dice chi deve a chi, e con "Pareggia" chiudete il conto.</p></details>
<details><summary>Se uno dei due cancella l'account?</summary><p>Lo spazio di coppia passa all'altra persona con tutti i suoi dati; i riferimenti a chi se n'è andato si azzerano.</p></details>

<h3>Calcoli</h3>
<details><summary>Quanto sono affidabili previsioni, consigli e calcoli?</summary><p>Sono calcolati dai tuoi dati con regole pubbliche e semplificate (per esempio le aliquote IRPEF 2026 o la formula della rata alla francese). Aiutano a orientarsi e vengono controllati con test automatici, ma possono sbagliare o non tenere conto della tua situazione: <strong>non sono consulenza finanziaria o fiscale</strong>.</p></details>
<details><summary>Perché "Quanto posso spendere" è più basso del saldo?</summary><p>Perché toglie le scadenze fino al prossimo stipendio, la quota del piano di risparmio e tiene fuori deposito, salvadanai e soldi promessi agli obiettivi. È quello che puoi spendere senza compromettere il resto.</p></details>
<details><summary>Da dove vengono i tassi dei depositi e i cambi?</summary><p>I canoni e i tassi dei piani Revolut sono quelli pubblicati da Revolut alla data indicata nell'app e li puoi cambiare a mano; i cambi arrivano ogni giorno dalla Banca Centrale Europea; l'inflazione da ISTAT e BCE, con la data accanto.</p></details>
</div>
'''
