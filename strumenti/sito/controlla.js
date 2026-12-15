// Fotografa le pagine del sito a misura di telefono e di PC (PNG in $TMP/sito-resa), segnala
// scorrimenti orizzontali, errori di script e richieste fallite, e prova le interazioni di
// sito.js (tema, ricerca, galleria, filtri, indice a lato, calcolatori, menu del telefono).
const { chromium } = require('playwright');
const path = require('path');
const fs = require('fs');
const os = require('os');
const cartella = path.join(os.tmpdir(), 'sito-resa');
fs.mkdirSync(cartella, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const base = 'file://' + path.resolve(__dirname, '..', '..', 'docs') + '/';
  const pagine = ['index.html', 'funzioni.html', 'come-iniziare.html', 'collegamento-banca.html', 'calcoli.html',
    'scarica.html', 'assistenza.html', 'privacy.html', 'termini.html', 'cancellazione-account.html'];
  let problemi = 0;
  for (const [nome, larghezza] of [['telefono', 390], ['pc', 1280]]) {
    const ctx = await browser.newContext({ viewport: { width: larghezza, height: 900 }, deviceScaleFactor: 1, reducedMotion: 'reduce' });
    const page = await ctx.newPage();
    const errori = [];
    page.on('pageerror', (e) => errori.push('errore: ' + e));
    page.on('console', (m) => { if (m.type() === 'error' && !(m.location()?.url || '').includes('api.github.com')) errori.push('console: ' + m.text()); });
    // le release vengono da api.github.com: senza rete la pagina resta com'e', non e' un errore
    page.on('requestfailed', (r) => { if (!r.url().includes('api.github.com')) errori.push('richiesta fallita: ' + r.url()); });
    for (const p of pagine) {
      await page.goto(base + p);
      await page.screenshot({ path: path.join(cartella, `${nome}-${p.replace('.html', '')}.png`), fullPage: true });
      const w = await page.evaluate(() => document.documentElement.scrollWidth);
      if (w > larghezza) errori.push(`${p} @${larghezza}: larghezza ${w}`);
    }
    if (nome === 'pc') {
      const prova = async (cosa, fn) => {
        try { if (!(await fn())) errori.push('prova fallita: ' + cosa); } catch (e) { errori.push(`prova ${cosa}: ${e.message.split('\n')[0]}`); }
      };
      await page.goto(base + 'index.html');
      await prova('colori (light-dark)', async () => (await page.evaluate(() => getComputedStyle(document.body).color)) === 'rgb(27, 27, 31)');
      await prova('tema', async () => {
        await page.click('#tema');
        const chiaro = await page.evaluate(() => document.documentElement.dataset.tema);
        await page.click('#tema');
        const scuro = await page.evaluate(() => document.documentElement.dataset.tema);
        const sfondo = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
        await page.click('#tema');
        return chiaro === 'chiaro' && scuro === 'scuro' && sfondo === 'rgb(15, 17, 23)';
      });
      await prova('vetrina del telefono', async () => {
        await page.click('[data-eroe] button:nth-child(3)');
        return (await page.getAttribute('#eroe-img', 'src')).includes('scadenze');
      });
      await prova('ricerca', async () => {
        await page.click('[data-apri-ricerca]');
        await page.fill('#ricerca input', 'mutuo');
        await page.waitForFunction(() => document.querySelectorAll('#ricerca .risultati a').length > 0, null, { timeout: 4000 });
        const n = await page.locator('#ricerca .risultati a').count();
        await page.keyboard.press('Escape');
        return n > 0 && !(await page.evaluate(() => document.getElementById('ricerca').open));
      });
      await prova('galleria ingrandita', async () => {
        await page.locator('.galleria img').first().click();
        const aperto = await page.evaluate(() => document.getElementById('luce').open);
        await page.keyboard.press('Escape');
        return aperto;
      });
      await page.goto(base + 'funzioni.html');
      await prova('filtro delle funzioni', async () => {
        const tutte = await page.locator('#elenco-funzioni li:not(.nascosto)').count();
        await page.fill('input[data-filtro]', 'mutuo');
        const poche = await page.locator('#elenco-funzioni li:not(.nascosto)').count();
        return poche > 0 && poche < tutte && (await page.textContent('.conteggio')).includes('voci');
      });
      await prova('indice a lato che segue', async () => {
        await page.fill('input[data-filtro]', '');
        await page.evaluate(() => document.getElementById('analisi').scrollIntoView());
        await page.waitForTimeout(150);
        return (await page.getAttribute('.laterale a[href="#analisi"]', 'aria-current')) === 'true';
      });
      await page.goto(base + 'domande.html');
      await prova('rimando delle vecchie domande', async () => {
        await page.waitForURL(/assistenza\.html#domande$/, { timeout: 4000 });
        return true;
      });
      await page.goto(base + 'novita.html#qualcosa');
      await prova('rimando delle novita (con ancora)', async () => {
        await page.waitForURL(/scarica\.html#qualcosa$/, { timeout: 4000 });
        return true;
      });
      await page.goto(base + 'assistenza.html');
      await prova('domande: apri tutte', async () => {
        await page.click('[data-apri-tutte]');
        const tot = await page.locator('details').count();
        return tot > 10 && (await page.locator('details[open]').count()) === tot;
      });
      await prova('filtro delle domande', async () => {
        await page.fill('input[data-filtro]', 'password');
        return (await page.locator('details:not(.nascosto)').count()) >= 1 && (await page.locator('details.nascosto').count()) > 5;
      });
      await page.goto(base + 'collegamento-banca.html');
      await prova('tre indirizzi per Enable Banking', async () => {
        const n = await page.locator('.indirizzi [data-copia]').count();
        await page.locator('.indirizzi [data-copia]').first().click();
        await page.waitForTimeout(100);
        const testo = await page.locator('.indirizzi [data-copia]').first().textContent();
        return n === 3 && /Copiato|Selezionalo/.test(testo);
      });
      await prova('menu con sei voci e Banca attiva', async () => (await page.locator('nav.principale a').count()) === 6
        && (await page.getAttribute('nav.principale a[href="collegamento-banca.html"]', 'aria-current')) === 'page');
      await page.goto(base + 'calcoli.html');
      await prova('rata del mutuo', async () => {
        await page.fill('#c-mutuo [name=importo]', '100000');
        await page.fill('#c-mutuo [name=tasso]', '3');
        await page.fill('#c-mutuo [name=anni]', '20');
        return (await page.textContent('#c-mutuo [data-rata]')).includes('554,60');
      });
      await prova('proiezione', async () => (await page.locator('#c-proiezione tbody tr').count()) === 4 && (await page.locator('#c-proiezione svg path.linea').count()) === 2);
      await prova('fondo di emergenza', async () => {
        await page.click('#c-fondo label:has(input[name=stabile][value=no])');
        return (await page.textContent('#c-fondo [data-mesi]')).startsWith('7');
      });
      await page.screenshot({ path: path.join(cartella, 'pc-calcoli-compilato.png'), fullPage: true });
      await page.setViewportSize({ width: 390, height: 800 });
      await page.goto(base + 'index.html');
      await prova('menu del telefono', async () => {
        await page.click('#menu');
        return page.evaluate(() => document.querySelector('header.sito').classList.contains('aperto') && getComputedStyle(document.querySelector('nav.principale')).display !== 'none');
      });
      await page.screenshot({ path: path.join(cartella, 'telefono-menu.png') });
      await page.emulateMedia({ colorScheme: 'dark' });
      await page.setViewportSize({ width: 1280, height: 900 });
      await page.goto(base + 'index.html');
      await page.screenshot({ path: path.join(cartella, 'pc-index-scuro.png'), fullPage: true });
    }
    console.log(nome, errori.length ? errori : 'ok');
    problemi += errori.length;
    await ctx.close();
  }
  await browser.close();
  process.exitCode = problemi ? 1 : 0;
})();
