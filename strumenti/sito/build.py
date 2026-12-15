# Genera le pagine del sito pubblico (cartella docs/, servita da GitHub Pages) da
# un'intestazione e un pie' di pagina comuni. I testi stanno in p1.py, p2.py, p3.py,
# p4.py; l'elenco delle pagine in pagine.py. Uso:  python3 strumenti/sito/build.py
# Le pagine .html in docs/ sono generate: non modificarle a mano. Oltre alle pagine
# scrive sitemap.xml, robots.txt, manifest.webmanifest e ricerca.js (l'indice della
# ricerca interna, una voce per sezione e per domanda).
# Controllo della resa e delle interazioni (serve Playwright): node strumenti/sito/controlla.js
import os, re, html, json, unicodedata
from html.parser import HTMLParser
from pagine import PAGINE, RIMANDI

SITO = 'https://costantinonuzzo.github.io/gestione-fondi/'
NAV = [('funzioni.html', 'Funzioni'), ('come-iniziare.html', 'Guida'), ('collegamento-banca.html', 'Banca'),
       ('calcoli.html', 'Calcoli'), ('scarica.html', 'Scarica'), ('assistenza.html', 'Aiuto')]
# pagine lunghe: l'indice delle sezioni sta a lato (sul PC) e segue la lettura
CON_INDICE = {'funzioni.html', 'come-iniziare.html', 'collegamento-banca.html',
              'privacy.html', 'termini.html', 'assistenza.html', 'scarica.html', 'calcoli.html'}

ICONE = {
    'cerca': '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>',
    'auto': '<svg class="auto" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="8"/><path d="M12 4v16" /><path d="M12 4a8 8 0 0 1 0 16z" fill="currentColor" stroke="none"/></svg>',
    'sole': '<svg class="sole" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.9 4.9l1.4 1.4m11.4 11.4 1.4 1.4M2 12h2m16 0h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>',
    'luna': '<svg class="luna" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z"/></svg>',
    'menu': '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>',
    'su': '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 19V5m-7 7 7-7 7 7"/></svg>',
    'chiudi': '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>',
}

def slug(testo, usati):
    t = unicodedata.normalize('NFKD', testo).encode('ascii', 'ignore').decode()
    t = re.sub(r'[^a-z0-9]+', '-', t.lower()).strip('-')[:60].strip('-') or 'voce'
    base, n = t, 2
    while t in usati:
        t, n = f'{base}-{n}', n + 1
    usati.add(t)
    return t

class _Testo(HTMLParser):
    def __init__(self):
        super().__init__(); self.pezzi = []
    def handle_data(self, d): self.pezzi.append(d)
    def testo(self): return re.sub(r'\s+', ' ', ''.join(self.pezzi)).strip()

def solo_testo(frammento):
    p = _Testo(); p.feed(frammento); return p.testo()

def prepara(corpo):
    """Aggiunge gli id alle <h2> e alle <details> che non li hanno e avvolge le tabelle."""
    usati = set(re.findall(r'id="([^"]+)"', corpo))
    def h2(m):
        attr, testo = m.group(1), m.group(2)
        if 'id="' in attr: return m.group(0)
        return f'<h2{attr} id="{slug(solo_testo(testo), usati)}">{testo}</h2>'
    corpo = re.sub(r'<h2([^>]*)>(.*?)</h2>', h2, corpo, flags=re.S)
    def dettaglio(m):
        attr, sommario = m.group(1), m.group(2)
        if 'id="' in attr: return m.group(0)
        return f'<details{attr} id="{slug(solo_testo(sommario), usati)}"><summary>{sommario}</summary>'
    corpo = re.sub(r'<details([^>]*)><summary>(.*?)</summary>', dettaglio, corpo, flags=re.S)
    corpo = re.sub(r'(?<!<div class="tabella">\n)<table>', '<div class="tabella">\n<table>', corpo)
    corpo = corpo.replace('</table>', '</table>\n</div>')
    return corpo

def voci_ricerca(nome, titolo, corpo):
    """Una voce per ogni sezione (h2) e per ogni domanda (details) della pagina."""
    voci = []
    pagina = 'Home' if nome == 'index.html' else titolo
    sezioni = re.split(r'(?=<h2[^>]*>)', corpo)
    for s in sezioni:
        m = re.match(r'<h2[^>]*id="([^"]+)"[^>]*>(.*?)</h2>(.*)', s, flags=re.S)
        if m:
            anc, t, resto = m.group(1), solo_testo(m.group(2)), m.group(3)
        else:
            m1 = re.search(r'<h1[^>]*>(.*?)</h1>', s, flags=re.S)
            if not m1: continue
            anc, t, resto = None, solo_testo(m1.group(1)), s
        senza_domande = re.sub(r'<details.*?</details>', ' ', resto, flags=re.S)
        testo = solo_testo(senza_domande)
        if testo:
            voci.append({'p': pagina, 't': t, 's': testo[:600], 'u': nome + (f'#{anc}' if anc else ''), 'g': 's'})
        for d in re.finditer(r'<details[^>]*id="([^"]+)"[^>]*><summary>(.*?)</summary>(.*?)</details>', resto, flags=re.S):
            voci.append({'p': pagina, 't': solo_testo(d.group(2)), 's': solo_testo(d.group(3))[:600],
                         'u': f'{nome}#{d.group(1)}', 'g': 'd'})
    return voci

def impagina(nome, corpo):
    """Nelle pagine lunghe l'indice (scritto a mano o generato dalle h2) va a lato."""
    if nome not in CON_INDICE:
        return corpo
    m = re.search(r'<div class="indice">.*?</div>\s*', corpo, flags=re.S)
    if m:
        indice = m.group(0).replace('<div class="indice">', '<nav class="indice" aria-label="In questa pagina">', 1)
        indice = re.sub(r'</div>\s*$', '</nav>\n', indice)
        testa, testo = corpo[:m.start()], corpo[m.end():]
    else:
        titoli = re.findall(r'<h2[^>]*id="([^"]+)"[^>]*>(.*?)</h2>', corpo, flags=re.S)
        if len(titoli) < 3:
            return corpo
        voci = ''.join(f'<li><a href="#{a}">{html.escape(solo_testo(t))}</a></li>' for a, t in titoli)
        indice = f'<nav class="indice" aria-label="In questa pagina"><strong>In questa pagina</strong>\n<ol>{voci}</ol></nav>\n'
        i = corpo.index('<h2')
        # se la prima h2 sta dentro un contenitore ancora aperto (il modulo di un calcolo,
        # il riquadro delle domande da filtrare), si taglia prima del contenitore
        aperti = []
        for m in re.finditer(r'<(/?)(div|form|section)\b', corpo[:i]):
            if m.group(1):
                if aperti: aperti.pop()
            else:
                aperti.append(m.start())
        if aperti:
            i = aperti[0]
        testa, testo = corpo[:i], corpo[i:]
    return f'<div class="con-indice">\n<div class="testa">\n{testa}</div>\n<aside class="laterale">\n{indice}</aside>\n<div class="testo">\n{testo}</div>\n</div>'

def json_ld(nome, titolo, descrizione, corpo):
    dati = []
    if nome in ('index.html', 'scarica.html'):
        dati.append({
            '@context': 'https://schema.org', '@type': 'SoftwareApplication', 'name': 'Gestione Fondi',
            'operatingSystem': 'Android 7.0+, Windows 10/11', 'applicationCategory': 'FinanceApplication',
            'offers': {'@type': 'Offer', 'price': '0', 'priceCurrency': 'EUR'},
            'description': descrizione, 'url': SITO, 'inLanguage': 'it',
            'downloadUrl': 'https://github.com/Costantinonuzzo/gestione-fondi/releases/latest',
        })
    domande = re.findall(r'<details[^>]*><summary>(.*?)</summary>(.*?)</details>', corpo, flags=re.S)
    if nome == 'assistenza.html' and domande:
        dati.append({
            '@context': 'https://schema.org', '@type': 'FAQPage',
            'mainEntity': [{'@type': 'Question', 'name': solo_testo(q),
                            'acceptedAnswer': {'@type': 'Answer', 'text': solo_testo(r)}} for q, r in domande],
        })
    return ''.join(f'\n<script type="application/ld+json">{json.dumps(d, ensure_ascii=False)}</script>' for d in dati)

def pagina(nome, titolo, descrizione, corpo, largo=False):
    corpo = prepara(corpo)
    nav = ''.join(
        f'<a href="{h}"{" aria-current=\"page\"" if h == nome else ""}>{t}</a>' for h, t in NAV)
    titolo_tab = 'Gestione Fondi' if nome == 'index.html' else f'{titolo} · Gestione Fondi'
    largo = largo or nome in CON_INDICE
    classe = 'contenitore' if largo else 'contenitore stretto'
    url = SITO + ('' if nome == 'index.html' else nome)
    luce = ('<dialog id="luce" class="luce" aria-label="Immagine ingrandita"><figure><img src="" alt=""><figcaption></figcaption></figure>'
            f'<button class="chiudi" type="button" aria-label="Chiudi">{ICONE["chiudi"]}</button></dialog>') if 'class="galleria' in corpo else ''
    return f'''<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(titolo_tab)}</title>
<meta name="description" content="{html.escape(descrizione)}">
<link rel="canonical" href="{url}">
<link rel="icon" href="img/icona.png" type="image/png">
<link rel="apple-touch-icon" href="img/icona.png">
<link rel="manifest" href="manifest.webmanifest">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#3d63c9">
<meta property="og:type" content="website">
<meta property="og:title" content="{html.escape(titolo_tab)}">
<meta property="og:description" content="{html.escape(descrizione)}">
<meta property="og:image" content="{SITO}img/og.png">
<meta property="og:url" content="{url}">
<meta property="og:locale" content="it_IT">
<meta name="twitter:card" content="summary_large_image">
<link rel="stylesheet" href="stile.css">
<script>try{{var t=localStorage.getItem('tema');if(t==='chiaro'||t==='scuro')document.documentElement.dataset.tema=t}}catch(e){{}}</script>{json_ld(nome, titolo, descrizione, corpo)}
</head>
<body>
<a class="salta" href="#contenuto">Vai al contenuto</a>
<div class="progresso" aria-hidden="true"></div>
<header class="sito">
  <div class="contenitore">
    <a class="marchio" href="index.html"><img src="img/icona.png" alt="" width="34" height="34">Gestione Fondi</a>
    <nav class="principale" id="navigazione" aria-label="Pagine del sito">{nav}</nav>
    <div class="azioni">
      <button class="icona-b cerca-b" type="button" data-apri-ricerca aria-label="Cerca nel sito">{ICONE['cerca']}<span class="parola">Cerca</span><kbd>/</kbd></button>
      <button class="icona-b" type="button" id="tema" aria-label="Tema: come il sistema. Cambia tema">{ICONE['auto']}{ICONE['sole']}{ICONE['luna']}</button>
      <button class="icona-b" type="button" id="menu" aria-label="Menu" aria-expanded="false" aria-controls="navigazione">{ICONE['menu']}</button>
    </div>
  </div>
</header>
<main id="contenuto">
  <div class="{classe}">
{impagina(nome, corpo)}
  </div>
</main>
<footer class="sito">
  <div class="contenitore">
    <nav class="colonne-piede" aria-label="Altre pagine">
      <div><strong>App</strong><a href="funzioni.html">Funzioni</a><a href="come-iniziare.html">Guida</a><a href="scarica.html">Scarica</a><a href="scarica.html#novita">Novità</a><a href="calcoli.html">Calcoli</a></div>
      <div><strong>Aiuto</strong><a href="assistenza.html#domande">Domande frequenti</a><a href="assistenza.html#segnala">Segnala un problema</a><a href="collegamento-banca.html">Collegare la banca</a><a href="https://github.com/Costantinonuzzo/gestione-fondi">Codice su GitHub</a></div>
      <div><strong>Note legali</strong><a href="privacy.html">Privacy</a><a href="termini.html">Termini di servizio</a><a href="cancellazione-account.html">Cancellazione dell'account</a></div>
    </nav>
    <span class="riga">Gestione Fondi è un progetto personale, gratuito e senza pubblicità. Non è consulenza finanziaria.</span>
  </div>
</footer>
<button class="sopra" type="button" aria-label="Torna in alto">{ICONE['su']}</button>
<dialog id="ricerca" class="ricerca" aria-label="Cerca nel sito">
  <div class="ricerca-testa">{ICONE['cerca']}<input type="search" placeholder="Cerca nel sito…" aria-label="Cerca nel sito" autocomplete="off"><kbd>Esc</kbd><button class="chiudi" type="button" aria-label="Chiudi">{ICONE['chiudi']}</button></div>
  <ol class="risultati" aria-live="polite"></ol>
  <div class="ricerca-piede"><span><kbd>↑</kbd> <kbd>↓</kbd> per scorrere</span><span><kbd>Invio</kbd> per aprire</span><span>Cerca tra funzioni, guida, banca, domande e pagine.</span></div>
</dialog>
{luce}
<script src="sito.js" defer></script>
</body>
</html>
'''

def rimando(nome, titolo, dove, ancora):
    """Pagina spostata: rimanda alla nuova posizione, portando dietro l'ancora se c'e'."""
    return f'''<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(titolo)} · Gestione Fondi</title>
<meta name="robots" content="noindex">
<link rel="canonical" href="{SITO}{dove}">
<script>location.replace('{dove}' + (location.hash || '{ancora}'))</script>
<meta http-equiv="refresh" content="0; url={dove}{ancora}">
</head>
<body>
<p>Questa pagina si è spostata: <a href="{dove}{ancora}">continua qui</a>.</p>
</body>
</html>
'''

if __name__ == '__main__':
    out = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'docs'))
    nomi, ricerca = [], []
    for nome, titolo, descrizione, corpo, *resto in PAGINE:
        largo = resto[0] if resto else False
        with open(os.path.join(out, nome), 'w', encoding='utf-8') as f:
            f.write(pagina(nome, titolo, descrizione, corpo, largo))
        nomi.append(nome)
        if nome != '404.html':
            ricerca += voci_ricerca(nome, titolo, prepara(corpo))
    for nome, titolo, dove, ancora in RIMANDI:
        with open(os.path.join(out, nome), 'w', encoding='utf-8') as f:
            f.write(rimando(nome, titolo, dove, ancora))
    with open(os.path.join(out, 'ricerca.js'), 'w', encoding='utf-8') as f:
        f.write('// Indice della ricerca interna, generato da strumenti/sito/build.py\n')
        f.write('window.RICERCA=' + json.dumps(ricerca, ensure_ascii=False, separators=(',', ':')) + ';\n')
    with open(os.path.join(out, 'manifest.webmanifest'), 'w', encoding='utf-8') as f:
        json.dump({
            'name': 'Gestione Fondi', 'short_name': 'Gestione Fondi', 'start_url': './', 'display': 'browser',
            'background_color': '#ffffff', 'theme_color': '#3d63c9', 'lang': 'it',
            'description': PAGINE[0][2], 'icons': [{'src': 'img/icona.png', 'sizes': '192x192', 'type': 'image/png'}],
        }, f, ensure_ascii=False, indent=1)
    with open(os.path.join(out, 'sitemap.xml'), 'w', encoding='utf-8') as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
        for n in nomi:
            if n == '404.html': continue
            f.write(f'  <url><loc>{SITO}{"" if n == "index.html" else n}</loc></url>\n')
        f.write('</urlset>\n')
    with open(os.path.join(out, 'robots.txt'), 'w', encoding='utf-8') as f:
        f.write(f'User-agent: *\nAllow: /\nSitemap: {SITO}sitemap.xml\n')
    print('pagine:', ', '.join(nomi), '| rimandi:', ', '.join(r[0] for r in RIMANDI), '| voci di ricerca:', len(ricerca))
