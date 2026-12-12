// Fotografa le pagine del sito a misura di telefono e di PC, per un controllo visivo.
const { chromium } = require('playwright');
const path = require('path');
const fs = require('fs');
fs.mkdirSync(path.join(require('os').tmpdir(), 'sito-resa'), { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const base = 'file://' + path.resolve(__dirname, '..', '..', 'docs') + '/';
  const pagine = ['index.html', 'funzioni.html', 'scarica.html', 'come-iniziare.html', 'domande.html', 'collegamento-banca.html', 'novita.html', 'assistenza.html', 'privacy.html'];
  for (const [nome, larghezza] of [['telefono', 390], ['pc', 1280]]) {
    const ctx = await browser.newContext({ viewport: { width: larghezza, height: 900 }, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    const errori = [];
    page.on('pageerror', e => errori.push(String(e)));
    page.on('requestfailed', r => errori.push('richiesta fallita: ' + r.url()));
    for (const p of pagine) {
      await page.goto(base + p);
      await page.screenshot({ path: path.join(require('os').tmpdir(), 'sito-resa', `${nome}-${p.replace('.html', '')}.png`), fullPage: true });
      // larghezza del documento: se supera la finestra c'e' uno scorrimento orizzontale
      const w = await page.evaluate(() => document.documentElement.scrollWidth);
      if (w > larghezza) errori.push(`${p} @${larghezza}: larghezza ${w}`);
    }
    console.log(nome, errori.length ? errori : 'ok');
    await ctx.close();
  }
  await browser.close();
})();
