# -*- coding: utf-8 -*-
from p3 import NOVITA
REL = 'https://github.com/Costantinonuzzo/gestione-fondi/releases'
APK = REL + '/latest/download/GestioneFondi-Android.apk'
EXE = REL + '/latest/download/GestioneFondi-Setup.exe'
ZIP = REL + '/latest/download/GestioneFondi-Windows.zip'

INDEX = f'''
<section class="eroe">
  <div>
    <h1>I tuoi soldi, chiari.</h1>
    <p class="sotto">Conti, spese, scadenze, risparmi e investimenti in un'app sola, da soli o in coppia. Su Android e Windows, anche senza connessione.</p>
    <div class="bottoni">
      <a class="bottone chiaro" href="{APK}">Scarica per Android</a>
      <a class="bottone chiaro" href="{EXE}">Scarica per Windows</a>
      <a class="bottone contorno" style="color:#fff;border-color:#fff" href="come-iniziare.html">Guida</a>
    </div>
    <p class="piccolo">Gratuita, senza abbonamenti; su Android un piccolo banner pubblicitario. È una versione di prova: le registrazioni possono essere momentaneamente chiuse. <a href="scarica.html" style="color:#fff">Istruzioni per installare</a>.</p>
  </div>
  <div class="vetrina">
    <div class="telefono"><img id="eroe-img" src="img/schermate/cruscotto.png" alt="Il Cruscotto dell'app sul telefono: saldo disponibile, quanto posso spendere, scadenze in arrivo" width="360" height="780"></div>
    <div class="schede" data-eroe role="tablist" aria-label="Schermate dell'app">
      <button type="button" role="tab" aria-selected="true" data-img="img/schermate/cruscotto.png" data-alt="Il Cruscotto dell'app sul telefono: saldo disponibile, quanto posso spendere, scadenze in arrivo">Cruscotto</button>
      <button type="button" role="tab" aria-selected="false" data-img="img/schermate/movimenti.png" data-alt="Elenco dei movimenti con categorie e filtri">Movimenti</button>
      <button type="button" role="tab" aria-selected="false" data-img="img/schermate/scadenze.png" data-alt="Scadenze raggruppate per settore">Scadenze</button>
      <button type="button" role="tab" aria-selected="false" data-img="img/schermate/analisi.png" data-alt="Analisi del mese con le spese per categoria">Analisi</button>
      <button type="button" role="tab" aria-selected="false" data-img="img/schermate/salute.png" data-alt="Salute finanziaria con i sette indicatori">Salute</button>
    </div>
  </div>
</section>

<div class="numeri" aria-label="In numeri">
  <div class="numero"><b>250</b><span>sottocategorie assegnate da sole</span></div>
  <div class="numero"><b>25</b><span>settori di scadenze riconosciute, 128 voci</span></div>
  <div class="numero"><b>12</b><span>strumenti di calcolo finanziario</span></div>
  <div class="numero"><b>0 €</b><span>gratuita, senza abbonamenti</span></div>
</div>

<h2 id="cosa-fa">Cosa fa</h2>
<div class="griglia">
  <div class="carta"><span class="icona">🏠</span><h3>Cruscotto</h3><p>Quanto puoi spendere oggi senza intaccare le scadenze e il piano di risparmio, la previsione del saldo a fine mese con la sua fascia di incertezza, i punti di attenzione del momento.</p></div>
  <div class="carta"><span class="icona">🧾</span><h3>Movimenti</h3><p>Importi l'estratto conto della banca, scatti la foto dello scontrino o scrivi a mano. Le categorie si assegnano da sole (250 sottocategorie) e l'app impara dalle tue correzioni.</p></div>
  <div class="carta"><span class="icona">📅</span><h3>Scadenze e abbonamenti</h3><p>Bollette, affitto, canoni, bollo, assicurazioni e rate riconosciuti dai movimenti ripetuti, in 25 settori. Avvisi quando un importo aumenta e controllo dei doppioni.</p></div>
  <div class="carta"><span class="icona">🎯</span><h3>Pianifica</h3><p>Budget per categoria con il riporto, obiettivi di risparmio, fondo di emergenza su misura, acquisti a rate, viaggi con la valuta e il cambio della BCE.</p></div>
  <div class="carta"><span class="icona">📈</span><h3>Analisi</h3><p>Il mese, l'anno, il confronto con l'anno scorso, com'è fatto il tuo anno (i mesi cari e quelli leggeri), il patrimonio netto nel tempo e il resoconto annuale.</p></div>
  <div class="carta"><span class="icona">💑</span><h3>In coppia</h3><p>Uno spazio in comune per il conto cointestato: ogni spesa dice chi ha pagato e a fine mese l'app calcola chi deve a chi, a metà o in proporzione al reddito. Più "Amici e rimborsi".</p></div>
  <div class="carta"><span class="icona">🏦</span><h3>Risparmi, investimenti, mutui</h3><p>Interessi del conto deposito calcolati come fa la banca, proiezioni a 1, 3, 5 e 10 anni al netto dell'inflazione, portafoglio titoli con imposte stimate, piano del mutuo e estinzione anticipata.</p></div>
  <div class="carta"><span class="icona">🔒</span><h3>Sicurezza e controllo</h3><p>PIN o impronta, backup completo, dati su un server in Europa e sul tuo dispositivo, cancellazione dell'account in un tocco. I tuoi dati finanziari non vengono mai usati per la pubblicità.</p></div>
</div>
<p><a href="funzioni.html">Tutte le funzioni, area per area →</a></p>

<h2 id="schermate">Schermate</h2>
<div class="galleria">
  <figure><img src="img/schermate/movimenti.png" alt="Elenco dei movimenti con categorie e filtri" width="360" height="780"><figcaption>Movimenti</figcaption></figure>
  <figure><img src="img/schermate/scadenze.png" alt="Scadenze raggruppate per settore" width="360" height="780"><figcaption>Scadenze</figcaption></figure>
  <figure><img src="img/schermate/analisi.png" alt="Analisi del mese con le spese per categoria" width="360" height="780"><figcaption>Analisi</figcaption></figure>
  <figure><img src="img/schermate/salute.png" alt="Salute finanziaria con i sette indicatori" width="360" height="780"><figcaption>Salute finanziaria</figcaption></figure>
</div>
<div class="galleria pc">
  <figure><img src="img/schermate/pc.png" alt="L'app su Windows: il Cruscotto a due colonne con la barra laterale" width="1280" height="820"><figcaption>Su Windows la stessa app, con lo spazio del PC</figcaption></figure>
</div>
<p class="data">I dati nelle immagini sono inventati.</p>

<h2 id="come-funziona">Come funziona</h2>
<ol class="passi">
  <li><strong>Ti registri con email e password</strong> e scegli se usare l'app da solo o in coppia. In coppia una persona crea lo spazio comune e invita l'altra con un codice.</li>
  <li><strong>Aggiungi i conti e porti dentro i movimenti</strong>: estratto conto, foto dello scontrino o inserimento a mano. L'app li mette in ordine da sola.</li>
  <li><strong>Guardi il Cruscotto</strong>: quanto puoi spendere, cosa scade, come va il mese. Il resto lo scopri area per area, quando ti serve.</li>
</ol>
<div class="doppia">
  <div class="nota"><p><strong>Funziona anche offline.</strong> Tutto si salva prima sul dispositivo e si sincronizza con gli altri tuoi dispositivi appena c'è la rete. Telefono e PC vedono le stesse cose.</p></div>
  <div class="nota ok"><p><strong>I dati sono tuoi.</strong> Stanno sul tuo dispositivo e su un server nell'Unione Europea, visibili solo a te e alla persona con cui condividi lo spazio di coppia. Li esporti quando vuoi e li cancelli in un tocco. <a href="privacy.html">Informativa sulla privacy</a>.</p></div>
</div>

<h2 id="per-cominciare">Per cominciare</h2>
<div class="griglia">
  <div class="carta azione"><span class="icona">🧭</span><h3>Leggi la guida</h3><p>I primi quattro passi e come si usa ogni area, dal primo conto alla coppia. La stessa guida è dentro l'app.</p><div class="bottoni"><a class="bottone chiaro" href="come-iniziare.html">Apri la guida</a></div></div>
  <div class="carta azione"><span class="icona">🏦</span><h3>Collega la banca, se vuoi</h3><p>In sola lettura, con la tua applicazione Enable Banking gratuita: passi e indirizzi da copiare in una pagina.</p><div class="bottoni"><a class="bottone chiaro" href="collegamento-banca.html">Collegare la banca</a></div></div>
  <div class="carta azione"><span class="icona">🧮</span><h3>Prova i calcoli qui sul sito</h3><p>Regola 50/30/20, fondo di emergenza su misura, proiezione dei risparmi, rata del mutuo: stesse formule dell'app.</p><div class="bottoni"><a class="bottone chiaro" href="calcoli.html">Apri i calcolatori</a></div></div>
</div>
<p class="data">Hai una domanda o qualcosa non va? Trovi le risposte e come segnalare un problema nella pagina <a href="assistenza.html">Aiuto</a>.</p>
'''

FUNZIONI = '''
<h1>Tutte le funzioni</h1>
<p class="data">Cosa fa l'app, area per area, come la trovi nelle cinque aree: Cruscotto, Movimenti, Pianifica, Analisi e Profilo. Come si usa ogni cosa è nella <a href="come-iniziare.html">Guida</a>.</p>
<form class="filtro" role="search"><input type="search" data-filtro="elenco-funzioni" placeholder="Filtra le funzioni: mutuo, scontrino, coppia…" aria-label="Filtra le funzioni"><span class="conteggio" aria-live="polite"></span></form>
<p class="vuoto vuoto-filtro nascosto">Nessuna funzione con queste parole. Prova con un termine più generico, o <a href="assistenza.html#domande">cerca tra le domande</a>.</p>

<div class="indice"><strong>In questa pagina</strong>
<ol>
  <li><a href="#cruscotto">Cruscotto</a></li><li><a href="#movimenti">Movimenti</a></li><li><a href="#scadenze">Scadenze e abbonamenti</a></li>
  <li><a href="#pianifica">Pianifica</a></li><li><a href="#analisi">Analisi</a></li><li><a href="#coppia">In coppia e con gli amici</a></li>
  <li><a href="#conti">Conti e patrimonio</a></li><li><a href="#calcoli">Calcoli finanziari</a></li><li><a href="#banca">Banca e importazione</a></li>
  <li><a href="#sicurezza">Sicurezza e dati</a></li><li><a href="#ovunque">Telefono, PC e accessibilità</a></li>
</ol></div>

<div id="elenco-funzioni">
<h2 id="cruscotto">Cruscotto</h2>
<ul class="pulita">
  <li><strong>Saldo disponibile</strong>: i soldi davvero spendibili, senza il deposito, i salvadanai e i soldi già promessi agli obiettivi.</li>
  <li><strong>Quanto posso spendere</strong>: oggi e al giorno fino al prossimo stipendio, tolte le scadenze in arrivo e la quota del piano di risparmio. Dice se sei "in rosso" rispetto al solito.</li>
  <li><strong>Previsione di fine mese</strong> con la fascia di incertezza, corretta con la stagionalità del tuo anno, e la card "Com'è andata" che confronta la previsione del mese scorso con la realtà.</li>
  <li><strong>Punti di attenzione</strong>: scadenze vicine, budget all'80% o superati, rincari, possibili addebiti doppi, consigli del momento.</li>
  <li><strong>Cruscotto su misura</strong>: scegli quali moduli vedere e in che ordine (saldo, avvisi, strumenti, prossime scadenze, conti, il mese, budget, obiettivi, patrimonio). La scelta resta sul dispositivo: telefono e PC possono essere diversi.</li>
  <li><strong>Strumenti preferiti</strong>: nel Cruscotto i 4 che usi di più; gli altri in "Tutti gli strumenti", divisi in gruppi (Patrimonio, Salute, Consigli, Viaggi, Coppia, Amici, Spese per il 730, ISEE e bollo, Garanzie, Esporta, Simulatore, Previsione).</li>
  <li><strong>Bottone +</strong>: spesa, entrata, trasferimento, scontrino da fotografare o scadenza, da un foglio unico. Nella nuova spesa le categorie che usi di più sono già lì da toccare.</li>
  <li><strong>Sezioni</strong> Tutto · Personale · Coppia, nella pastiglia in alto a destra (anche in Movimenti e Analisi), per guardare tutti i conti, solo i tuoi o solo quelli in comune.</li>
  <li>Sul telefono, il <strong>widget</strong> "Saldo e spese" per la schermata iniziale: un tocco e scrivi un nuovo movimento.</li>
</ul>

<h2 id="movimenti">Movimenti</h2>
<ul class="pulita">
  <li><strong>Importazione dell'estratto conto</strong> (Excel o CSV): Revolut riconosciuto subito, altre banche scegliendo le colonne una volta sola; niente doppioni, saldo di partenza allineato.</li>
  <li><strong>Foto dello scontrino</strong>: il testo si legge sul dispositivo, l'importo si compila da solo e la foto resta allegata al movimento.</li>
  <li><strong>Categorie automatiche</strong> da 250 sottocategorie e dai fornitori italiani più comuni; quelle "da smistare" le confermi una volta e l'app impara.</li>
  <li><strong>Spese in valuta</strong>: scrivi l'importo in dollari, sterline o un'altra valuta e l'app lo converte in euro al cambio BCE del giorno, tenendo l'originale nelle note.</li>
  <li><strong>Trasferimenti</strong> tra conti, prelievi verso i Contanti, correzioni del saldo, movimenti in attesa dalla banca già scalati dal saldo come su Revolut, che rientrano se il pagamento non va a buon fine.</li>
  <li><strong>Ricerca e filtri</strong> in una riga sola: i filtri (periodo, conto, categoria, importo, etichetta) stanno dentro la casella di ricerca, quelli attivi compaiono come pastiglie da togliere e le ricerche si salvano con il segnalibro. I movimenti da categorizzare si annunciano con una striscia solo quando ci sono. Esportazione in CSV, Excel e PDF per 1, 3, 6 o 12 mesi.</li>
  <li><strong>Spese detraibili</strong>: farmacia, visite, scuola e le altre voci utili per il 730, pronte da esportare.</li>
  <li><strong>Elenco a giorni</strong>: righe basse, la data resta ferma in alto mentre scorri e accanto c'è il totale del giorno.</li>
</ul>

<h2 id="scadenze">Scadenze e abbonamenti</h2>
<ul class="pulita">
  <li><strong>Riconoscimento automatico</strong> dei pagamenti ripetuti in 25 settori e 128 voci (bollette, affitto, canoni, bollo, assicurazioni, palestra, streaming, scuola…), con la frequenza giusta: mensile, bimestrale, annuale.</li>
  <li><strong>Rincari</strong>: avviso quando un abbonamento o una bolletta aumenta, confronto con lo stesso periodo dell'anno scorso, "Aggiorna" per allineare l'importo con un tocco.</li>
  <li><strong>Acquisti a rate</strong>: Klarna, Scalapay, PayPal in 3 rate, Revolut Pay later e gli altri riconosciuti dai movimenti; le rate che restano entrano nella previsione e nei debiti.</li>
  <li><strong>Doppioni</strong> di abbonamenti e addebiti ripetuti segnalati.</li>
  <li><strong>Promemoria</strong> prima della scadenza: sul telefono anche ad app chiusa, sul PC quando l'app è aperta.</li>
</ul>

<h2 id="pianifica">Pianifica</h2>
<ul class="pulita">
  <li><strong>Quattro schede</strong>: Scadenze (in elenco o nel calendario con il saldo previsto), Budget, Risparmi (piano del mese, obiettivi e quanto mettere da parte) e Viaggi.</li>
  <li><strong>Budget</strong> per categoria con il riporto da un mese all'altro e la vista "Dove vanno le entrate di un mese normale": assegnato, non assegnato, in eccesso.</li>
  <li><strong>Obiettivi</strong> di risparmio con il conto che li ospita e il versamento mensile necessario.</li>
  <li><strong>Da mettere da parte</strong>: il piano di risparmio mensile con tre intensità (Leggero, Equilibrato, Forte), i soldi "al giorno per i desideri" e il simulatore "cosa succede se".</li>
  <li><strong>Fondo di emergenza su misura</strong>: quattro domande (entrate garantite, un reddito solo, persone a carico, spese fisse pesanti) e l'app dice quanti mesi servono a te.</li>
  <li><strong>Viaggi</strong>: budget del viaggio, spese in valuta con il cambio BCE precompilato, totale a casa.</li>
  <li><strong>Garanzie</strong> dei tuoi acquisti con la scadenza e lo scontrino allegato.</li>
</ul>

<h2 id="analisi">Analisi</h2>
<ul class="pulita">
  <li><strong>Il mese</strong>: spese per categoria, confronto con la media e con lo stesso mese dell'anno scorso, "a oggi" per i mesi in corso.</li>
  <li><strong>L'anno</strong>: colonne di entrate e uscite, "Com'è fatto il tuo anno" con i mesi cari e le loro categorie, i mesi leggeri.</li>
  <li><strong>Il tuo anno</strong>: il resoconto annuale da leggere e condividere.</li>
  <li><strong>Patrimonio netto</strong> nel tempo, con conti, depositi, investimenti, mutui e prestiti.</li>
  <li><strong>Salute finanziaria</strong> in sette indicatori (risparmio, fondo di emergenza, spese fisse, giorni in rosso, debiti, regolarità, copertura delle scadenze), con lo storico mese per mese e i consigli collegati.</li>
</ul>

<h2 id="coppia">In coppia e con gli amici</h2>
<ul class="pulita">
  <li><strong>Spazio di coppia</strong> per il conto cointestato e le spese comuni: lo crea una persona, l'altra entra con un codice d'invito.</li>
  <li><strong>Chi ha pagato</strong> su ogni spesa comune; a fine mese l'app calcola chi deve a chi, a metà o <strong>in proporzione al reddito</strong>, con il pareggio in un tocco.</li>
  <li><strong>Resoconto di coppia</strong> il primo del mese, da copiare e mandare.</li>
  <li><strong>Amici e rimborsi</strong>: cene anticipate, prestiti dati e ricevuti, anche in contanti, con il promemoria.</li>
  <li>I <strong>conti personali</strong> restano personali: non arrivano mai sul dispositivo dell'altra persona.</li>
</ul>

<h2 id="conti">Conti e patrimonio</h2>
<ul class="pulita">
  <li><strong>Tipi di conto</strong>: corrente, carta, contanti, deposito, salvadanaio, investimenti, mutuo o prestito; sottoconti legati al conto principale.</li>
  <li><strong>Conto deposito</strong>: interessi calcolati come fa la banca (piani Revolut compresi), "Aggiorna saldo" per il controllo del tasso vero, confronto "quale piano mi conviene" e saldo di pareggio.</li>
  <li><strong>Contanti</strong>: saldo del portafoglio, prelievi, entrate e uscite in contanti, prestiti dati e resi, "Ho contato i contanti".</li>
  <li><strong>Investimenti</strong>: posizioni con prezzo di carico e prezzo attuale, guadagno, rendimento annuo, imposte stimate per tipo di strumento, vendite, composizione del portafoglio e peso sul patrimonio.</li>
  <li><strong>Mutui e prestiti</strong>: piano di ammortamento alla francese, TAEG, quota della rata sulle entrate, estinzione anticipata (conviene o no, rispetto a un deposito), simulatore della rata.</li>
</ul>

<h2 id="calcoli">Calcoli finanziari</h2>
<table>
  <tr><th>Strumento</th><th>Cosa calcola</th></tr>
  <tr><td>Quanto posso spendere</td><td>Saldo spendibile meno le scadenze fino al prossimo stipendio e la quota del piano; al giorno; confronto col solito.</td></tr>
  <tr><td>Previsione</td><td>Saldo a fine mese con la fascia alto/basso dalla variabilità delle tue spese, corretta per la stagionalità.</td></tr>
  <tr><td>Salute</td><td>Punteggio su 100 da sette indicatori, con lo storico di 24 mesi.</td></tr>
  <tr><td>Proiezione</td><td>Dove arrivano i soldi fra 1, 3, 5 e 10 anni con interessi composti al netto della ritenuta e dell'inflazione (obiettivo BCE, di fondo o ultimo dato ISTAT).</td></tr>
  <tr><td>Dal lordo al netto</td><td>Stipendio netto dalla RAL con le regole IRPEF 2026: scaglioni, detrazioni da lavoro dipendente, taglio del cuneo, 13 o 14 mensilità, addizionali.</td></tr>
  <tr><td>Fondo di emergenza</td><td>Mesi di spese da tenere da parte in base alla tua situazione, da 3 a 9.</td></tr>
  <tr><td>Mutuo</td><td>Rata alla francese, piano, TAEG dai flussi, estinzione anticipata con la penale, capitale sostenibile.</td></tr>
  <tr><td>Investimenti</td><td>Rendimento, CAGR, plusvalenze e imposte stimate (26%, 12,5% per i titoli di Stato), bollo annuo.</td></tr>
  <tr><td>Deposito</td><td>Interessi giornalieri come la banca, piani a confronto, rendimento reale.</td></tr>
  <tr><td>Stagionalità</td><td>Indice di ogni mese dell'anno sulle tue spese, usato dalla previsione e dai consigli.</td></tr>
  <tr><td>Valute</td><td>Cambi della Banca Centrale Europea, aggiornati ogni giorno, con lo storico di 90 giorni.</td></tr>
  <tr><td>ISEE, bollo, 50/30/20</td><td>Stime del patrimonio mobiliare per l'ISEE, bollo sui conti, regola 50/30/20 e autonomia senza entrate.</td></tr>
</table>
<div class="nota attenzione"><p>Sono calcoli di carattere generale, fatti con regole pubbliche e semplificate sui dati che inserisci: aiutano a orientarsi, <strong>non sono consulenza finanziaria o fiscale</strong>.</p></div>

<h2 id="banca">Banca e importazione</h2>
<ul class="pulita">
  <li><strong>Estratto conto</strong> di qualunque banca in Excel o CSV, con il formato ricordato per la volta dopo.</li>
  <li><strong>Collegamento diretto</strong> (PSD2, in sola lettura) tramite un intermediario autorizzato: movimenti automatici a ogni apertura e, sul telefono, anche ad app chiusa. Gratuito con la tua applicazione Enable Banking, oppure su richiesta. <a href="collegamento-banca.html">Come si collega</a>.</li>
  <li><strong>Avvisi</strong>: movimenti nuovi, spese sopra una soglia, spese sul cointestato dell'altra persona, addebiti doppi, budget all'80% e superati, riepilogo del mese il primo del mese.</li>
</ul>

<h2 id="sicurezza">Sicurezza e dati</h2>
<ul class="pulita">
  <li><strong>Blocco</strong> con PIN o impronta all'apertura.</li>
  <li><strong>Backup</strong> completo in un file quando vuoi, e sul PC anche automatico ogni settimana; esportazioni in CSV, Excel e PDF.</li>
  <li><strong>Dati in Europa</strong>: database su server nell'Unione Europea con regole di accesso applicate dal database stesso; copia completa sul dispositivo, cifrata con una chiave custodita dal sistema (Keystore, Keychain, Windows).</li>
  <li><strong>Senza connessione</strong>: tutto funziona offline e si sincronizza dopo; una riga di stato dice se ci sono modifiche in attesa.</li>
  <li><strong>Cancellazione dell'account</strong> dall'app, immediata; lo spazio di coppia passa all'altra persona.</li>
  <li><strong>Segnala un problema</strong>: dal Profilo, con il registro degli errori se vuoi allegarlo; funziona anche offline.</li>
  <li>Su Android un banner pubblicitario di Google, solo in Cruscotto e Movimenti e con il tuo consenso per quelli personalizzati; su Windows nessuna pubblicità. I dati finanziari non vengono mai usati per gli annunci. Codice pubblico.</li>
</ul>

<h2 id="ovunque">Telefono, PC e accessibilità</h2>
<ul class="pulita">
  <li>Stessa app su <strong>Android</strong> e <strong>Windows</strong>, con lo stesso account; sul PC il Cruscotto si allarga su due colonne e in Movimenti il dettaglio del movimento scelto si apre a destra dell'elenco.</li>
  <li><strong>Testo più grande</strong> (fino al 130%) e <strong>contrasto alto</strong>, anche seguendo le impostazioni del sistema.</li>
  <li>Nomi per lo <strong>screen reader</strong> su ogni cosa toccabile, bersagli da 48 punti, tastiera e <kbd>Esc</kbd> per chiudere sul PC.</li>
  <li>Tema chiaro e scuro.</li>
  <li><strong>Aggiornamenti</strong>: quando esce una versione nuova il Profilo lo dice e la scarichi da lì.</li>
</ul>
</div>
'''

SCARICA = f'''
<h1>Scarica e installa</h1>
<p class="data">L'app è gratuita. Si scarica da GitHub, dove viene pubblicata ogni versione.</p>
<p class="nota ok" id="dispositivo" hidden></p>
<p class="piccolo-testo" id="release-info" hidden></p>

<div class="griglia">
  <div class="carta" data-so="android"><span class="icona">🤖</span><h3>Android</h3><p>Android 7.0 o più recente.</p><div class="bottoni"><a class="bottone" href="{APK}">Scarica l'APK</a></div></div>
  <div class="carta" data-so="windows"><span class="icona">🪟</span><h3>Windows</h3><p>Windows 10 o 11 a 64 bit.</p><div class="bottoni"><a class="bottone" href="{EXE}">Scarica l'installer</a> <a class="bottone contorno" href="{ZIP}">Versione portatile (zip)</a></div></div>
</div>
<p>Tutte le versioni, con le note: <a href="{REL}">pagina delle release</a>.</p>

<h2 id="android">Installare su Android</h2>
<ol class="passi">
  <li>Scarica il file <code>GestioneFondi-Android.apk</code> dal telefono.</li>
  <li>Aprilo dalle notifiche o dalla cartella Download. Alla prima volta Android chiede di permettere al browser (o al gestore dei file) di installare app sconosciute: concedi il permesso e torna indietro.</li>
  <li>Tocca <strong>Installa</strong>. Se Play Protect mostra un avviso, è perché l'app non arriva dal Play Store: scegli "Installa comunque".</li>
  <li>Apri l'app, registrati con email e password (o entra, se hai già un account) e segui la guida in quattro passi.</li>
</ol>
<div class="nota"><p>Se un aggiornamento non si installa sopra la versione precedente ("app non installata" o "pacchetto in conflitto"), disinstalla la vecchia e installa la nuova: i dati stanno sul server e tornano al primo accesso. Succede quando cambia la firma del pacchetto, per esempio nel passaggio alla versione dello store.</p></div>

<h2 id="windows">Installare su Windows</h2>
<ol class="passi">
  <li>Scarica <code>GestioneFondi-Setup.exe</code> e aprilo.</li>
  <li>Windows SmartScreen può avvisare che l'app non è riconosciuta, perché l'installer non ha ancora una firma digitale: clicca <strong>Ulteriori informazioni</strong> e poi <strong>Esegui comunque</strong>.</li>
  <li>Segui l'installazione: l'app finisce nel menu Start. Al primo avvio registrati o entra con il tuo account.</li>
</ol>
<p>Preferisci non installare niente? La <a href="{ZIP}">versione portatile</a> è una cartella zip: estraila dove vuoi e avvia il programma dentro la cartella.</p>

<h2 id="aggiornamenti">Aggiornamenti</h2>
<p>Quando esce una versione nuova, nel <strong>Profilo</strong> compare un avviso con il link per scaricarla. Basta installarla sopra quella che hai: le impostazioni e i dati restano. Le novità di ogni versione sono <a href="#novita">qui sotto</a>.</p>

<h2 id="requisiti">Requisiti e note</h2>
<table>
  <tr><th>Android</th><td>Versione 7.0 o successiva. Serve la connessione per registrarsi e sincronizzare; per il resto l'app funziona anche offline.</td></tr>
  <tr><th>Windows</th><td>Windows 10 o 11 a 64 bit. L'installer non richiede permessi di amministratore.</td></tr>
  <tr><th>iPhone e Mac</th><td>Non ancora disponibili.</td></tr>
  <tr><th>Account</th><td>Email e password. Un account funziona su tutti i tuoi dispositivi. In questa fase di prova le registrazioni possono essere momentaneamente chiuse: se vedi il messaggio, riprova più avanti o chiedi un invito.</td></tr>
  <tr><th>Dove stanno i dati</th><td>Sul dispositivo e su un server nell'Unione Europea. <a href="privacy.html">Informativa sulla privacy</a>.</td></tr>
</table>
<p>Il codice dell'app è pubblico: ogni versione viene compilata e pubblicata automaticamente da <a href="https://github.com/Costantinonuzzo/gestione-fondi/actions">GitHub Actions</a>, così puoi verificare che il file che scarichi corrisponda al codice.</p>

<h2 id="novita">Novità</h2>
<p>Cosa è cambiato, versione dopo versione. Il numero della versione è in Profilo › App; l'elenco completo dei file è nella <a href="{REL}">pagina delle release</a>.</p>
<div class="nota" id="ultime-release" hidden><p><strong>Ultime versioni pubblicate</strong> (da GitHub, in tempo reale)</p><ul></ul></div>
''' + NOVITA
