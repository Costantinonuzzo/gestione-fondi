/* Gestione Fondi: interazioni del sito. Niente librerie: tema, menu, ricerca,
   galleria, indice che segue la lettura, filtri, release da GitHub, calcolatori.
   Senza script il sito resta leggibile e completo. */
(() => {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const html = document.documentElement;
  const ridotto = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const REPO = 'https://api.github.com/repos/Costantinonuzzo/gestione-fondi';
  const dataLunga = new Intl.DateTimeFormat('it-IT', { dateStyle: 'long' });
  const euro = new Intl.NumberFormat('it-IT', { style: 'currency', currency: 'EUR', maximumFractionDigits: 0 });
  const euro2 = new Intl.NumberFormat('it-IT', { style: 'currency', currency: 'EUR' });
  const norm = (t) => (t || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
  const esc = (t) => t.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

  // ---------------------------------------------------------------- tema
  const temaB = $('#tema');
  const nomiTema = { auto: 'Tema: come il sistema', chiaro: 'Tema: chiaro', scuro: 'Tema: scuro' };
  const applicaTema = (t) => {
    if (t === 'auto') delete html.dataset.tema; else html.dataset.tema = t;
    if (temaB) { temaB.setAttribute('aria-label', nomiTema[t] + '. Cambia tema'); temaB.title = nomiTema[t]; }
  };
  let tema = html.dataset.tema || 'auto';
  applicaTema(tema);
  temaB?.addEventListener('click', () => {
    tema = { auto: 'chiaro', chiaro: 'scuro', scuro: 'auto' }[tema];
    applicaTema(tema);
    try { tema === 'auto' ? localStorage.removeItem('tema') : localStorage.setItem('tema', tema); } catch (e) { /* privato */ }
  });

  // ---------------------------------------------------------------- menu (telefono)
  const testata = $('header.sito'), menuB = $('#menu');
  const chiudiMenu = () => { testata?.classList.remove('aperto'); menuB?.setAttribute('aria-expanded', 'false'); };
  menuB?.addEventListener('click', () => {
    const aperto = testata.classList.toggle('aperto');
    menuB.setAttribute('aria-expanded', String(aperto));
  });
  document.addEventListener('click', (e) => { if (testata?.classList.contains('aperto') && !testata.contains(e.target)) chiudiMenu(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') chiudiMenu(); });

  // ---------------------------------------------------------------- ricerca
  const ricerca = $('#ricerca');
  if (ricerca) {
    const campo = $('input', ricerca), lista = $('.risultati', ricerca);
    let indice = null, caricamento = null;
    const carica = () => caricamento ||= new Promise((ok) => {
      if (window.RICERCA) return ok(indice = window.RICERCA);
      const s = document.createElement('script');
      s.src = 'ricerca.js';
      s.onload = () => ok(indice = window.RICERCA || []);
      s.onerror = () => ok(indice = []);
      document.head.appendChild(s);
    });
    const estratto = (testo, termini) => {
      const t = norm(testo);
      let i = -1;
      for (const k of termini) { i = t.indexOf(k); if (i >= 0) break; }
      const da = Math.max(0, i - 60), a = Math.min(testo.length, (i < 0 ? 0 : i) + 110);
      let pezzo = (da > 0 ? '…' : '') + testo.slice(da, a) + (a < testo.length ? '…' : '');
      pezzo = esc(pezzo);
      for (const k of termini) {
        if (k.length < 2) continue;
        pezzo = pezzo.replace(new RegExp('(' + k.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ')', 'ig'), '<mark>$1</mark>');
      }
      return pezzo;
    };
    const mostra = (voci, termini) => {
      if (!voci.length) {
        lista.innerHTML = '<li class="vuoto" style="padding:.8rem 1rem">' +
          (termini.length ? 'Nessun risultato. Prova con una parola diversa, o guarda le <a href="domande.html">domande frequenti</a>.' :
            'Scrivi una parola: una funzione, una schermata, una domanda.') + '</li>';
        return;
      }
      lista.innerHTML = voci.map((v) =>
        `<li><a href="${esc(v.u)}"><span class="dove">${esc(v.p)}</span><strong>${esc(v.t)}</strong><small>${estratto(v.s, termini)}</small></a></li>`).join('');
    };
    const cerca = () => {
      const termini = norm(campo.value).split(/\s+/).filter(Boolean);
      if (!indice) return;
      if (!termini.length) return mostra([], termini);
      const punteggi = [];
      for (const v of indice) {
        const nt = norm(v.t), ns = norm(v.s), np = norm(v.p);
        let p = 0;
        for (const k of termini) {
          if (nt.includes(k)) p += nt.startsWith(k) ? 6 : 4;
          else if (ns.includes(k)) p += 1;
          else if (np.includes(k)) p += 1;
          else { p = 0; break; }
        }
        if (p > 0) punteggi.push([p + (v.g === 'd' ? .5 : 0), v]);
      }
      punteggi.sort((a, b) => b[0] - a[0]);
      mostra(punteggi.slice(0, 10).map((x) => x[1]), termini);
    };
    const apri = () => { if (ricerca.open) return; ricerca.showModal(); campo.select(); carica().then(cerca); };
    $$('[data-apri-ricerca]').forEach((b) => b.addEventListener('click', apri));
    $('.chiudi', ricerca)?.addEventListener('click', () => ricerca.close());
    campo.addEventListener('input', cerca);
    ricerca.addEventListener('click', (e) => { if (e.target === ricerca) ricerca.close(); });
    ricerca.addEventListener('keydown', (e) => {
      // Esc nel campo di ricerca lo svuoterebbe soltanto: qui chiude la finestra
      if (e.key === 'Escape') { e.preventDefault(); ricerca.close(); return; }
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
      const voci = $$('a', lista);
      if (!voci.length) return;
      e.preventDefault();
      const i = voci.indexOf(document.activeElement);
      if (e.key === 'ArrowDown') (voci[i + 1] || voci[0]).focus();
      else if (i <= 0) campo.focus(); else voci[i - 1].focus();
    });
    document.addEventListener('keydown', (e) => {
      const inCampo = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName || '');
      if ((e.key === 'k' && (e.ctrlKey || e.metaKey)) || (e.key === '/' && !inCampo)) { e.preventDefault(); apri(); }
    });
  }

  // ---------------------------------------------------------------- immagini ingrandite
  const luce = $('#luce');
  if (luce) {
    const img = $('img', luce), cap = $('figcaption', luce);
    $$('.galleria img').forEach((i) => {
      i.tabIndex = 0;
      i.setAttribute('role', 'button');
      const apri = () => {
        img.src = i.currentSrc || i.src; img.alt = i.alt;
        cap.textContent = i.closest('figure')?.querySelector('figcaption')?.textContent || i.alt;
        luce.showModal();
      };
      i.addEventListener('click', apri);
      i.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); apri(); } });
    });
    luce.addEventListener('click', () => luce.close());
  }

  // ---------------------------------------------------------------- vetrina del telefono (home)
  const vetrina = $('[data-eroe]');
  if (vetrina) {
    const img = $('#eroe-img'), bottoni = $$('button', vetrina);
    let giro = null;
    bottoni.forEach((b) => { const pre = new Image(); pre.src = b.dataset.img; });
    const mostra = (b) => {
      bottoni.forEach((x) => x.setAttribute('aria-selected', String(x === b)));
      if (img.getAttribute('src') === b.dataset.img) return;
      const cambia = () => { img.src = b.dataset.img; img.alt = b.dataset.alt; img.onload = () => img.classList.remove('cambio'); };
      if (ridotto) cambia(); else { img.classList.add('cambio'); setTimeout(cambia, 160); }
    };
    const ferma = () => { clearInterval(giro); giro = null; };
    bottoni.forEach((b) => b.addEventListener('click', () => { ferma(); mostra(b); }));
    if (!ridotto) giro = setInterval(() => {
      const i = bottoni.findIndex((b) => b.getAttribute('aria-selected') === 'true');
      mostra(bottoni[(i + 1) % bottoni.length]);
    }, 5000);
    vetrina.closest('.eroe')?.addEventListener('pointerenter', ferma);
    document.addEventListener('visibilitychange', () => { if (document.hidden) ferma(); });
  }

  // ---------------------------------------------------------------- indice che segue, progresso, torna su
  const laterale = $('.laterale .indice');
  const progresso = $('.progresso'), sopra = $('.sopra');
  const titoli = laterale ? $$('a[href^="#"]', laterale).map((a) => [a, document.getElementById(decodeURIComponent(a.hash.slice(1)))]).filter((x) => x[1]) : [];
  const aggiornaScorrimento = () => {
    const altezza = html.scrollHeight - innerHeight;
    if (progresso) progresso.style.width = (altezza > 300 ? Math.min(100, scrollY / altezza * 100) : 0) + '%';
    sopra?.classList.toggle('visibile', scrollY > 700);
    if (titoli.length) {
      let attuale = titoli[0][0];
      for (const [a, h] of titoli) if (h.getBoundingClientRect().top <= 110) attuale = a;
      if (scrollY + innerHeight >= html.scrollHeight - 2) attuale = titoli[titoli.length - 1][0];
      titoli.forEach(([a]) => a === attuale ? a.setAttribute('aria-current', 'true') : a.removeAttribute('aria-current'));
    }
  };
  addEventListener('scroll', aggiornaScorrimento, { passive: true });
  addEventListener('resize', aggiornaScorrimento);
  aggiornaScorrimento();
  sopra?.addEventListener('click', () => scrollTo({ top: 0, behavior: ridotto ? 'auto' : 'smooth' }));

  // ---------------------------------------------------------------- comparsa dolce
  if (!ridotto && 'IntersectionObserver' in window) {
    const osservatore = new IntersectionObserver((voci) => voci.forEach((v) => {
      if (v.isIntersecting) { v.target.classList.add('visibile'); osservatore.unobserve(v.target); }
    }), { rootMargin: '0px 0px -6% 0px' });
    $$('.griglia > .carta, .galleria figure, .numero, .passi > li').forEach((x, i) => {
      x.classList.add('riv'); x.style.transitionDelay = (i % 4) * 70 + 'ms'; osservatore.observe(x);
    });
  }

  // ---------------------------------------------------------------- filtri dal vivo (Funzioni, Domande)
  $$('input[data-filtro]').forEach((campo) => {
    const area = document.getElementById(campo.dataset.filtro);
    if (!area) return;
    const conteggio = $('.conteggio', campo.closest('.filtro') || area) || $(`[data-conteggio="${campo.dataset.filtro}"]`);
    const voci = $$('details, li, tr', area).filter((v) => !v.querySelector('details, li') && (v.tagName !== 'TR' || v.querySelector('td')));
    const gruppi = [];
    let corrente = null;
    for (const el of Array.from(area.children)) {
      if (/^H[23]$/.test(el.tagName)) { corrente = { titolo: el, blocchi: [] }; gruppi.push(corrente); }
      else if (corrente) corrente.blocchi.push(el);
    }
    const apertiDaMe = new Set();
    const testi = new Map(voci.map((v) => [v, norm(v.textContent)]));
    const filtra = () => {
      const termini = norm(campo.value).split(/\s+/).filter(Boolean);
      let visibili = 0;
      for (const v of voci) {
        const ok = termini.every((k) => testi.get(v).includes(k));
        v.classList.toggle('nascosto', !ok);
        if (ok) visibili++;
        if (v.tagName === 'DETAILS') {
          if (ok && termini.length && !v.open) { v.open = true; apertiDaMe.add(v); }
          if (!termini.length && apertiDaMe.has(v)) { v.open = false; apertiDaMe.delete(v); }
        }
      }
      for (const g of gruppi) {
        const conVoci = g.blocchi.some((b) => voci.some((v) => b.contains(v) || b === v));
        const qualcuna = !termini.length || !conVoci || g.blocchi.some((b) => (b.matches('details, li, tr') ? [b] : $$('details, li, tr', b)).some((v) => voci.includes(v) && !v.classList.contains('nascosto')));
        g.titolo.classList.toggle('nascosto', !qualcuna);
        g.blocchi.forEach((b) => b.classList.toggle('nascosto', !qualcuna));
      }
      if (conteggio) conteggio.textContent = termini.length ? (visibili === 0 ? 'Nessuna voce trovata' : visibili === 1 ? '1 voce' : `${visibili} voci su ${voci.length}`) : `${voci.length} voci`;
      $('.vuoto-filtro', area.parentElement)?.classList.toggle('nascosto', visibili > 0 || !termini.length);
    };
    campo.addEventListener('input', filtra);
    campo.form?.addEventListener('submit', (e) => e.preventDefault());
    filtra();
  });
  $$('[data-apri-tutte]').forEach((b) => b.addEventListener('click', () => $$('details').forEach((d) => { d.open = true; })));
  $$('[data-chiudi-tutte]').forEach((b) => b.addEventListener('click', () => $$('details').forEach((d) => { d.open = false; })));
  // domanda aperta dal link (#id) e indirizzo aggiornato quando se ne apre una
  const apriDalLink = () => {
    const d = location.hash && document.getElementById(decodeURIComponent(location.hash.slice(1)));
    if (d?.tagName === 'DETAILS') { d.open = true; d.scrollIntoView({ block: 'start' }); }
  };
  apriDalLink();
  addEventListener('hashchange', apriDalLink);
  $$('details[id]').forEach((d) => d.addEventListener('toggle', () => { if (d.open && d.matches(':hover, :focus-within')) history.replaceState(null, '', '#' + d.id); }));

  // ---------------------------------------------------------------- release da GitHub (Scarica, Novità)
  const api = async (percorso, chiave) => {
    try {
      const c = sessionStorage.getItem(chiave);
      if (c) { const o = JSON.parse(c); if (Date.now() - o.t < 600000) return o.d; }
    } catch (e) { /* senza cache */ }
    const r = await fetch(REPO + percorso, { headers: { Accept: 'application/vnd.github+json' } });
    if (!r.ok) throw new Error(String(r.status));
    const d = await r.json();
    try { sessionStorage.setItem(chiave, JSON.stringify({ t: Date.now(), d })); } catch (e) { /* senza cache */ }
    return d;
  };
  const mb = (b) => (b / 1048576).toFixed(b < 10485760 ? 1 : 0).replace('.', ',') + ' MB';
  const versione = (tag) => (tag || '').replace(/^build-/, 'versione ');
  const dispositivo = $('#dispositivo');
  if (dispositivo) {
    const ua = navigator.userAgent;
    const so = /Android/i.test(ua) ? 'android' : /Windows/i.test(ua) ? 'windows' : /iPhone|iPad|iPod/i.test(ua) ? 'ios' : /Macintosh/i.test(ua) ? 'mac' : /Linux/i.test(ua) ? 'linux' : null;
    const testi = {
      android: 'Sembra che tu sia su Android: il file giusto è l\'APK, qui sotto.',
      windows: 'Sembra che tu sia su Windows: scarica l\'installer, oppure la versione portatile se preferisci non installare niente.',
      ios: 'Sembra che tu sia su iPhone o iPad: l\'app non è ancora disponibile per iOS. Puoi usarla su Android o Windows.',
      mac: 'Sembra che tu sia su Mac: l\'app non è ancora disponibile per macOS. Puoi usarla su Android o Windows.',
      linux: 'Sembra che tu sia su Linux: l\'app non è ancora disponibile per Linux. Puoi usarla su Android o Windows.',
    };
    if (so) {
      dispositivo.textContent = testi[so];
      dispositivo.hidden = false;
      const carta = $(`[data-so="${so}"]`);
      if (carta) { carta.classList.add('consigliato'); carta.insertAdjacentHTML('afterbegin', '<span class="bollo">Per il tuo dispositivo</span>'); }
    }
  }
  const releaseInfo = $('#release-info');
  if (releaseInfo) api('/releases/latest', 'gf-release').then((d) => {
    const quando = d.published_at ? dataLunga.format(new Date(d.published_at)) : '';
    releaseInfo.innerHTML = `<strong>Ultima versione: ${esc(versione(d.tag_name))}</strong>${quando ? ` · pubblicata il ${esc(quando)}` : ''} · <a href="${esc(d.html_url)}">note e file</a>`;
    releaseInfo.hidden = false;
    for (const a of d.assets || []) {
      const link = $(`a[href$="/${a.name}"]`);
      if (link && !$('small', link)) link.insertAdjacentHTML('beforeend', ` <small>(${mb(a.size)})</small>`);
    }
  }).catch(() => { /* senza rete o limite di GitHub: la pagina resta com'e' */ });
  const ultime = $('#ultime-release');
  if (ultime) api('/releases?per_page=8', 'gf-releases').then((d) => {
    const voci = (Array.isArray(d) ? d : []).filter((r) => !r.draft).map((r) =>
      `<li><a href="${esc(r.html_url)}"><strong>${esc(versione(r.tag_name))}</strong></a>${r.published_at ? ' · ' + esc(dataLunga.format(new Date(r.published_at))) : ''}${r.assets?.length ? ` · ${r.assets.length} file` : ''}</li>`);
    if (!voci.length) return;
    $('ul', ultime).innerHTML = voci.join('');
    ultime.hidden = false;
  }).catch(() => { /* senza rete: niente elenco */ });

  // ---------------------------------------------------------------- copia (indirizzi per Enable Banking)
  $$('[data-copia]').forEach((b) => b.addEventListener('click', async () => {
    const testo = b.dataset.copia;
    let ok = false;
    try { await navigator.clipboard.writeText(testo); ok = true; } catch (e) {
      // senza permesso per gli appunti: copia con una casella nascosta
      const t = document.createElement('textarea');
      t.value = testo; t.setAttribute('readonly', ''); t.style.position = 'fixed'; t.style.opacity = '0';
      document.body.appendChild(t); t.select();
      try { ok = document.execCommand('copy'); } catch (e2) { ok = false; }
      t.remove();
    }
    clearTimeout(b._timer);
    b.dataset.testo = b.dataset.testo || b.textContent;
    b.textContent = ok ? 'Copiato' : 'Selezionalo e copialo';
    b.classList.toggle('fatto', ok);
    b._timer = setTimeout(() => { b.textContent = b.dataset.testo; b.classList.remove('fatto'); }, 2000);
  }));

  // ---------------------------------------------------------------- calcolatori
  const num = (el) => { const v = parseFloat(String(el.value).replace(/\./g, '').replace(',', '.')); return Number.isFinite(v) ? v : 0; };
  const pct = (v) => v.toLocaleString('it-IT', { maximumFractionDigits: 1 }) + ' %';
  const vivo = (modulo, calcola) => { modulo.addEventListener('input', calcola); modulo.addEventListener('submit', (e) => { e.preventDefault(); calcola(); }); calcola(); };

  const m503020 = $('#c-503020');
  if (m503020) vivo(m503020, () => {
    const r = num($('[name=reddito]', m503020));
    const quote = [.5, .3, .2];
    $$('[data-quota]', m503020).forEach((el, i) => { el.textContent = euro.format(r * quote[i]); });
    $$('.barra span', m503020).forEach((s, i) => { s.style.width = quote[i] * 100 + '%'; });
    $('[data-giorno]', m503020).textContent = euro2.format(r * .3 / 30);
  });

  const mFondo = $('#c-fondo');
  if (mFondo) vivo(mFondo, () => {
    const spese = num($('[name=spese]', mFondo)), messo = num($('[name=messo]', mFondo)), mensile = num($('[name=mensile]', mFondo));
    const si = (n) => $(`[name=${n}]:checked`, mFondo)?.value === 'si';
    // stessa regola dell'app: 3 mesi di base, piu' 3 se le entrate non sono garantite,
    // piu' 1 per ciascuno fra reddito unico, persone a carico e spese fisse pesanti (da 3 a 9)
    const motivi = [];
    let mesi = 3;
    if (!si('stabile')) { mesi += 3; motivi.push('entrate non garantite: +3'); }
    if (!si('redditi')) { mesi += 1; motivi.push('un reddito solo: +1'); }
    if (si('carico')) { mesi += 1; motivi.push('persone a carico: +1'); }
    if (si('fisse')) { mesi += 1; motivi.push('spese fisse pesanti: +1'); }
    mesi = Math.max(3, Math.min(9, mesi));
    const obiettivo = spese * mesi, manca = Math.max(0, obiettivo - messo);
    $('[data-mesi]', mFondo).textContent = mesi + (mesi === 1 ? ' mese' : ' mesi');
    $('[data-obiettivo]', mFondo).textContent = euro.format(obiettivo);
    $('[data-manca]', mFondo).textContent = manca > 0 ? euro.format(manca) : 'Niente: ci sei';
    const tempo = $('[data-tempo]', mFondo);
    if (manca <= 0) tempo.textContent = 'Fondo completo';
    else if (mensile <= 0) tempo.textContent = 'Indica quanto metti da parte al mese';
    else { const n = Math.ceil(manca / mensile); tempo.textContent = n === 1 ? '1 mese' : n < 24 ? `${n} mesi` : `${(n / 12).toLocaleString('it-IT', { maximumFractionDigits: 1 })} anni`; }
    $('[data-motivi]', mFondo).textContent = 'Base di 3 mesi' + (motivi.length ? ', ' + motivi.join(', ') : ', nessuna aggiunta') + '.';
    $('[data-copertura]', mFondo).style.width = Math.min(100, obiettivo > 0 ? messo / obiettivo * 100 : 0) + '%';
  });

  const mProiezione = $('#c-proiezione');
  if (mProiezione) {
    const svg = $('svg', mProiezione), sugg = $('.suggerimento', mProiezione);
    const W = 640, H = 300, P = { s: 56, d: 16, a: 16, b: 34 };
    const calcola = () => {
      const capitale0 = num($('[name=capitale]', mProiezione)), mensile = num($('[name=mensile]', mProiezione));
      const tasso = num($('[name=tasso]', mProiezione));
      const selInfl = $('[name=inflazione]', mProiezione), personal = $('[name=inflazione_mia]', mProiezione);
      personal.closest('.campo').classList.toggle('nascosto', selInfl.value !== 'mia');
      const inflazione = selInfl.value === 'mia' ? num(personal) : parseFloat(selInfl.value);
      // come nell'app: interessi composti ogni mese al netto della ritenuta del 26 %, versamento a fine mese,
      // valore reale a prezzi di oggi tolta l'inflazione
      const tm = tasso / 100 * (1 - .26) / 12;
      const anni = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
      let capitale = capitale0, versato = capitale0;
      const serie = [{ anno: 0, nominale: capitale0, reale: capitale0, versato: capitale0 }];
      for (let mese = 1; mese <= 120; mese++) {
        capitale = capitale * (1 + tm) + mensile; versato += mensile;
        if (mese % 12 === 0) serie.push({ anno: mese / 12, nominale: capitale, reale: capitale / Math.pow(1 + inflazione / 100, mese / 12), versato });
      }
      const righe = [1, 3, 5, 10].map((a) => serie[a]);
      $('tbody', mProiezione).innerHTML = righe.map((r) =>
        `<tr><th>${r.anno} ${r.anno === 1 ? 'anno' : 'anni'}</th><td>${euro.format(r.versato)}</td><td>${euro.format(r.nominale - r.versato)}</td><td>${euro.format(r.nominale)}</td><td>${euro.format(r.reale)}</td></tr>`).join('');
      const netto = tasso / 100 * (1 - .26), reale = ((1 + netto) / (1 + inflazione / 100) - 1) * 100;
      $('[data-reale]', mProiezione).textContent = pct(reale);
      $('[data-reale]', mProiezione).closest('.risultato').className = 'risultato ' + (reale >= 0 ? 'menta' : 'ambra');
      $('[data-dieci]', mProiezione).textContent = euro.format(serie[10].nominale);
      $('[data-dieci-reale]', mProiezione).textContent = euro.format(serie[10].reale);
      $('[data-interessi]', mProiezione).textContent = euro.format(serie[10].nominale - serie[10].versato);
      // grafico: una scala sola, due linee con il nome in fondo, griglia leggera
      const max = Math.max(1, ...serie.map((s) => s.nominale)), min = Math.min(0, ...serie.map((s) => s.reale));
      const x = (a) => P.s + (W - P.s - P.d) * a / 10, y = (v) => P.a + (H - P.a - P.b) * (1 - (v - min) / (max - min || 1));
      const passo = Math.pow(10, Math.floor(Math.log10(max - min || 1))) / 2;
      const griglia = [];
      for (let v = Math.ceil(min / passo) * passo; v <= max; v += passo) griglia.push(v);
      while (griglia.length > 6) griglia.splice(1, 1);
      const linea = (k) => serie.map((s, i) => (i ? 'L' : 'M') + x(s.anno).toFixed(1) + ' ' + y(s[k]).toFixed(1)).join(' ');
      const ultimo = serie[10];
      let yN = y(ultimo.nominale), yR = y(ultimo.reale);
      if (Math.abs(yN - yR) < 14) { yN -= 7; yR += 7; }
      svg.innerHTML = `
        ${griglia.map((v) => `<line class="asse" x1="${P.s}" x2="${W - P.d}" y1="${y(v).toFixed(1)}" y2="${y(v).toFixed(1)}"/><text x="${P.s - 8}" y="${(y(v) + 4).toFixed(1)}" text-anchor="end">${euro.format(v)}</text>`).join('')}
        ${anni.filter((a) => a % 2 === 0).map((a) => `<text x="${x(a).toFixed(1)}" y="${H - 10}" text-anchor="middle">${a === 0 ? 'oggi' : a + ' anni'}</text>`).join('')}
        <line class="asse" x1="${P.s}" x2="${W - P.d}" y1="${y(min).toFixed(1)}" y2="${y(min).toFixed(1)}"/>
        <line class="mira" x1="0" x2="0" y1="${P.a}" y2="${H - P.b}"/>
        <path class="linea" d="${linea('nominale')}" stroke="var(--blu)"/>
        <path class="linea" d="${linea('reale')}" stroke="var(--ambra)"/>
        ${serie.map((s) => `<circle class="punto" cx="${x(s.anno).toFixed(1)}" cy="${y(s.nominale).toFixed(1)}" fill="var(--blu)"/><circle class="punto" cx="${x(s.anno).toFixed(1)}" cy="${y(s.reale).toFixed(1)}" fill="var(--ambra)"/>`).join('')}
        <text class="fine" x="${(W - P.d - 4)}" y="${(yN - 8).toFixed(1)}" text-anchor="end">Nominale</text>
        <text class="fine" x="${(W - P.d - 4)}" y="${(yR + 16).toFixed(1)}" text-anchor="end">Reale</text>`;
      svg.onpointermove = (e) => {
        const r = svg.getBoundingClientRect();
        const anno = Math.max(0, Math.min(10, Math.round(((e.clientX - r.left) / r.width * W - P.s) / (W - P.s - P.d) * 10)));
        const s = serie[anno], mira = $('.mira', svg);
        mira.setAttribute('x1', x(anno)); mira.setAttribute('x2', x(anno)); mira.classList.add('on');
        sugg.innerHTML = `<b>${anno === 0 ? 'Oggi' : anno + (anno === 1 ? ' anno' : ' anni')}</b> · nominale <b>${euro.format(s.nominale)}</b> · reale <b>${euro.format(s.reale)}</b>`;
        sugg.style.left = (x(anno) / W * 100) + '%'; sugg.style.top = (y(s.nominale) / H * 100) + '%';
        sugg.classList.add('on');
      };
      svg.onpointerleave = () => { $('.mira', svg)?.classList.remove('on'); sugg.classList.remove('on'); };
    };
    vivo(mProiezione, calcola);
  }

  const mMutuo = $('#c-mutuo');
  if (mMutuo) vivo(mMutuo, () => {
    const C = num($('[name=importo]', mMutuo)), tasso = num($('[name=tasso]', mMutuo)), anni = Math.max(1, Math.round(num($('[name=anni]', mMutuo))));
    const reddito = num($('[name=reddito]', mMutuo));
    const n = anni * 12, i = tasso / 1200;
    // rata alla francese, come nell'app: C * i / (1 - (1 + i)^-n)
    const rata = i === 0 ? C / n : C * i / (1 - Math.pow(1 + i, -n));
    const totale = rata * n, interessi = totale - C;
    $('[data-rata]', mMutuo).textContent = euro2.format(rata);
    $('[data-interessi]', mMutuo).textContent = euro.format(interessi);
    $('[data-totale]', mMutuo).textContent = euro.format(totale);
    const quota = $('[data-quota]', mMutuo);
    if (reddito > 0) {
      const q = rata / reddito * 100;
      quota.textContent = pct(q);
      quota.closest('.risultato').className = 'risultato ' + (q <= 30 ? 'menta' : q <= 35 ? '' : 'ambra');
      $('[data-quota-nota]', mMutuo).textContent = q <= 30 ? 'sostenibile (entro il 30 %)' : q <= 35 ? 'al limite (30–35 %)' : 'pesante (oltre il 35 %)';
    } else { quota.textContent = '—'; $('[data-quota-nota]', mMutuo).textContent = 'indica il reddito netto mensile'; }
    // debito residuo negli anni: quanto resta dopo ogni blocco di 5 anni
    let residuo = C;
    const righe = [];
    for (let m = 1; m <= n; m++) {
      residuo = residuo * (1 + i) - rata;
      if (m % 60 === 0 || m === n) righe.push(`<tr><th>dopo ${m / 12} anni</th><td>${euro.format(Math.max(0, residuo))}</td><td>${euro.format(C - Math.max(0, residuo))}</td><td>${euro.format(rata * m - (C - Math.max(0, residuo)))}</td></tr>`);
    }
    $('tbody', mMutuo).innerHTML = righe.join('');
  });
})();
