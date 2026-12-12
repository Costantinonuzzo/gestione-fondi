# -*- coding: utf-8 -*-
# Pagina "Prova i calcoli": quattro calcolatori con le stesse formule dell'app
# (pacchetti/fondi_core: fondo_emergenza.dart, proiezione.dart, mutui.dart). I conti li fa
# docs/sito.js; senza script restano le spiegazioni e il rimando all'app.
CALCOLI = '''
<h1>Prova i calcoli</h1>
<p class="data">Quattro strumenti dell'app, con le stesse formule, da provare qui senza installare niente. I numeri restano nel tuo browser: non vengono inviati a nessuno.</p>

<form class="calcolo" id="c-503020">
  <h2>Regola 50/30/20</h2>
  <p>Una ripartizione semplice del reddito netto mensile: metà per le spese necessarie (casa, bollette, spesa, trasporti), il 30% per i desideri, il 20% da mettere da parte. L'app la usa come punto di partenza per il piano di risparmio.</p>
  <div class="campi">
    <label class="campo">Reddito netto mensile (€)<input name="reddito" type="number" inputmode="decimal" min="0" step="50" value="1800"></label>
  </div>
  <div class="barra" aria-hidden="true"><span style="background:var(--blu)"></span><span style="background:var(--viola)"></span><span style="background:var(--menta)"></span></div>
  <ul class="legenda"><li style="--c:var(--blu)">Necessario 50%</li><li style="--c:var(--viola)">Desideri 30%</li><li style="--c:var(--menta)">Risparmio 20%</li></ul>
  <div class="risultati-c" aria-live="polite">
    <div class="risultato"><b data-quota>—</b><span>necessario, al mese</span></div>
    <div class="risultato"><b data-quota>—</b><span>desideri, al mese</span></div>
    <div class="risultato menta"><b data-quota>—</b><span>da mettere da parte</span></div>
    <div class="risultato"><b data-giorno>—</b><span>desideri, al giorno</span></div>
  </div>
</form>

<form class="calcolo" id="c-fondo">
  <h2>Fondo di emergenza su misura</h2>
  <p>Quanti mesi di spese tenere da parte dipende da quanto sono sicure le entrate. L'app parte da 3 mesi e ne aggiunge in base a quattro domande, fino a 9.</p>
  <div class="campi">
    <label class="campo">Spese essenziali al mese (€)<input name="spese" type="number" inputmode="decimal" min="0" step="50" value="1200"></label>
    <label class="campo">Già messo da parte (€)<input name="messo" type="number" inputmode="decimal" min="0" step="100" value="2000"></label>
    <label class="campo">Quanto riesci a mettere via al mese (€)<input name="mensile" type="number" inputmode="decimal" min="0" step="50" value="200"></label>
  </div>
  <div class="campi">
    <div class="campo">Le entrate sono garantite (contratto stabile, pensione)?<div class="pillole"><label><input type="radio" name="stabile" value="si" checked>Sì</label><label><input type="radio" name="stabile" value="no">No</label></div></div>
    <div class="campo">In casa entrano due redditi?<div class="pillole"><label><input type="radio" name="redditi" value="si">Sì</label><label><input type="radio" name="redditi" value="no" checked>No</label></div></div>
    <div class="campo">Ci sono persone a carico?<div class="pillole"><label><input type="radio" name="carico" value="si">Sì</label><label><input type="radio" name="carico" value="no" checked>No</label></div></div>
    <div class="campo">Le spese fisse pesano molto (mutuo, affitto alto)?<div class="pillole"><label><input type="radio" name="fisse" value="si">Sì</label><label><input type="radio" name="fisse" value="no" checked>No</label></div></div>
  </div>
  <div class="risultati-c" aria-live="polite">
    <div class="risultato"><b data-mesi>—</b><span>di spese da tenere da parte</span></div>
    <div class="risultato"><b data-obiettivo>—</b><span>obiettivo del fondo</span></div>
    <div class="risultato ambra"><b data-manca>—</b><span>ancora da accumulare</span></div>
    <div class="risultato menta"><b data-tempo>—</b><span>per arrivarci, al ritmo indicato</span></div>
  </div>
  <div class="barra" aria-hidden="true"><span data-copertura style="background:var(--menta);width:0"></span></div>
  <p class="piccolo-testo" data-motivi></p>
</form>

<form class="calcolo" id="c-proiezione">
  <h2>Proiezione dei risparmi</h2>
  <p>Dove arrivano i tuoi soldi fra 1, 3, 5 e 10 anni con un versamento mensile e un tasso lordo: interessi composti ogni mese al netto della ritenuta del 26%, e il <strong>valore reale</strong> a prezzi di oggi, tolta l'inflazione. Nell'app lo trovi nel conto deposito e in Pianifica.</p>
  <div class="campi">
    <label class="campo">Capitale di partenza (€)<input name="capitale" type="number" inputmode="decimal" min="0" step="100" value="5000"></label>
    <label class="campo">Versamento mensile (€)<input name="mensile" type="number" inputmode="decimal" min="0" step="50" value="200"></label>
    <label class="campo">Tasso lordo annuo (%)<input name="tasso" type="number" inputmode="decimal" min="0" max="30" step="0.1" value="3"></label>
    <label class="campo">Inflazione<select name="inflazione"><option value="2.0" selected>Obiettivo BCE (2,0%)</option><option value="1.8">Di fondo ISTAT, novembre 2026 (1,8%)</option><option value="5.5">Ultimo dato ISTAT, novembre 2026 (5,5%)</option><option value="mia">La indico io</option></select></label>
    <label class="campo nascosto">Inflazione annua (%)<input name="inflazione_mia" type="number" inputmode="decimal" min="-5" max="30" step="0.1" value="2"></label>
  </div>
  <div class="risultati-c" aria-live="polite">
    <div class="risultato"><b data-dieci>—</b><span>fra 10 anni</span></div>
    <div class="risultato"><b data-interessi>—</b><span>di interessi netti in 10 anni</span></div>
    <div class="risultato ambra"><b data-dieci-reale>—</b><span>fra 10 anni, a prezzi di oggi</span></div>
    <div class="risultato menta"><b data-reale>—</b><span>rendimento reale annuo</span></div>
  </div>
  <div class="grafico">
    <svg viewBox="0 0 640 300" role="img" aria-label="Andamento del capitale nei 10 anni: nominale e a prezzi di oggi"></svg>
    <div class="suggerimento" aria-hidden="true"></div>
  </div>
  <ul class="legenda"><li style="--c:var(--blu)">Capitale nominale</li><li style="--c:var(--ambra)">Valore reale (prezzi di oggi)</li></ul>
  <table>
    <thead><tr><th>Fra</th><th>Versato</th><th>Interessi netti</th><th>Capitale</th><th>A prezzi di oggi</th></tr></thead>
    <tbody></tbody>
  </table>
</form>

<form class="calcolo" id="c-mutuo">
  <h2>Rata del mutuo</h2>
  <p>La rata mensile di un mutuo o prestito a rata costante (piano alla francese), quanti interessi paghi in tutto e quanto pesa la rata sulle entrate. Nell'app il conto di tipo mutuo costruisce il piano completo, il TAEG e la simulazione dell'estinzione anticipata.</p>
  <div class="campi">
    <label class="campo">Importo (€)<input name="importo" type="number" inputmode="decimal" min="0" step="1000" value="150000"></label>
    <label class="campo">Tasso annuo (TAN, %)<input name="tasso" type="number" inputmode="decimal" min="0" max="30" step="0.05" value="3.2"></label>
    <label class="campo">Durata (anni)<input name="anni" type="number" inputmode="numeric" min="1" max="40" step="1" value="25"></label>
    <label class="campo">Reddito netto mensile di chi paga (€, facoltativo)<input name="reddito" type="number" inputmode="decimal" min="0" step="50" value="2400"></label>
  </div>
  <div class="risultati-c" aria-live="polite">
    <div class="risultato"><b data-rata>—</b><span>rata mensile</span></div>
    <div class="risultato ambra"><b data-interessi>—</b><span>interessi in tutto</span></div>
    <div class="risultato"><b data-totale>—</b><span>pagato in tutto</span></div>
    <div class="risultato"><b data-quota>—</b><span>della rata sul reddito: <span data-quota-nota></span></span></div>
  </div>
  <table>
    <thead><tr><th>Quando</th><th>Debito residuo</th><th>Capitale rimborsato</th><th>Interessi pagati</th></tr></thead>
    <tbody></tbody>
  </table>
</form>

<div class="nota attenzione"><p>Sono calcoli di carattere generale con regole pubbliche e semplificate: aiutano a orientarsi, <strong>non sono consulenza finanziaria o fiscale</strong>. Nell'app gli stessi strumenti lavorano sui tuoi dati veri: <a href="scarica.html">scarica Gestione Fondi</a>.</p></div>
'''
