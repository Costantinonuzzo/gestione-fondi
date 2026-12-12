# Genera le pagine del sito pubblico (cartella docs/, servita da GitHub Pages) da
# un'intestazione e un pie' di pagina comuni. I testi stanno in p1.py, p2.py, p3.py;
# l'elenco delle pagine in pagine.py. Uso:  python3 strumenti/sito/build.py
# Le pagine .html in docs/ sono generate: non modificarle a mano.
# Controllo della resa (serve Playwright): node strumenti/sito/controlla.js
import os, html
from pagine import PAGINE

SITO = 'https://costantinonuzzo.github.io/gestione-fondi/'
NAV = [('funzioni.html', 'Funzioni'), ('scarica.html', 'Scarica'), ('come-iniziare.html', 'Come iniziare'),
       ('domande.html', 'Domande'), ('novita.html', 'Novità'), ('assistenza.html', 'Assistenza')]

def pagina(nome, titolo, descrizione, corpo, largo=False):
    nav = ''.join(
        f'<a href="{h}"{" aria-current=\"page\"" if h == nome else ""}>{t}</a>' for h, t in NAV)
    titolo_tab = 'Gestione Fondi' if nome == 'index.html' else f'{titolo} · Gestione Fondi'
    classe = 'contenitore' if largo else 'contenitore stretto'
    return f'''<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(titolo_tab)}</title>
<meta name="description" content="{html.escape(descrizione)}">
<link rel="canonical" href="{SITO}{'' if nome == 'index.html' else nome}">
<link rel="icon" href="img/icona.png" type="image/png">
<link rel="apple-touch-icon" href="img/icona.png">
<meta name="theme-color" content="#3d63c9">
<meta property="og:type" content="website">
<meta property="og:title" content="{html.escape(titolo_tab)}">
<meta property="og:description" content="{html.escape(descrizione)}">
<meta property="og:image" content="{SITO}img/og.png">
<meta property="og:url" content="{SITO}{'' if nome == 'index.html' else nome}">
<meta property="og:locale" content="it_IT">
<meta name="twitter:card" content="summary_large_image">
<link rel="stylesheet" href="stile.css">
</head>
<body>
<a class="salta" href="#contenuto">Vai al contenuto</a>
<header class="sito">
  <div class="contenitore">
    <a class="marchio" href="index.html"><img src="img/icona.png" alt="" width="34" height="34">Gestione Fondi</a>
    <nav class="principale" aria-label="Pagine del sito">{nav}</nav>
  </div>
</header>
<main id="contenuto">
  <div class="{classe}">
{corpo}
  </div>
</main>
<footer class="sito">
  <div class="contenitore">
    <a href="privacy.html">Privacy</a>
    <a href="termini.html">Termini di servizio</a>
    <a href="cancellazione-account.html">Cancellazione dell'account</a>
    <a href="collegamento-banca.html">Collegamento con la banca</a>
    <a href="https://github.com/Costantinonuzzo/gestione-fondi">Codice su GitHub</a>
    <span class="riga">Gestione Fondi è un progetto personale, gratuito e senza pubblicità. Non è consulenza finanziaria.</span>
  </div>
</footer>
</body>
</html>
'''

if __name__ == '__main__':
    out = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'docs'))
    nomi = []
    for nome, titolo, descrizione, corpo, *resto in PAGINE:
        largo = resto[0] if resto else False
        with open(os.path.join(out, nome), 'w', encoding='utf-8') as f:
            f.write(pagina(nome, titolo, descrizione, corpo, largo))
        nomi.append(nome)
    with open(os.path.join(out, 'sitemap.xml'), 'w', encoding='utf-8') as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
        for n in nomi:
            if n == '404.html': continue
            f.write(f'  <url><loc>{SITO}{"" if n == "index.html" else n}</loc></url>\n')
        f.write('</urlset>\n')
    with open(os.path.join(out, 'robots.txt'), 'w', encoding='utf-8') as f:
        f.write(f'User-agent: *\nAllow: /\nSitemap: {SITO}sitemap.xml\n')
    print('pagine:', ', '.join(nomi))
