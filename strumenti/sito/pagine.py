from p1 import INDEX, FUNZIONI, SCARICA
from p2 import COME_INIZIARE, BANCA, DOMANDE
from p3 import NOVITA, ASSISTENZA, PRIVACY, TERMINI, CANCELLAZIONE, NON_TROVATA
from p4 import CALCOLI

PAGINE = [
    ('index.html', 'Gestione Fondi', "Conti, spese, scadenze, risparmi e investimenti in un'app sola, da soli o in coppia. Gratuita, su Android e Windows, funziona anche offline.", INDEX, True),
    ('funzioni.html', 'Tutte le funzioni', "Tutte le funzioni di Gestione Fondi, area per area: Cruscotto, Movimenti, Scadenze, Pianifica, Analisi, coppia, conti, calcoli finanziari, banca, sicurezza.", FUNZIONI),
    ('scarica.html', 'Scarica e installa', "Scarica Gestione Fondi per Android (APK) e Windows (installer o versione portatile), con le istruzioni per installare e aggiornare.", SCARICA),
    ('come-iniziare.html', 'Come iniziare', "La guida di Gestione Fondi: i primi quattro passi, conti, movimenti, scadenze, pianificazione, analisi, coppia, sicurezza e uso senza connessione.", COME_INIZIARE),
    ('collegamento-banca.html', 'Collegamento con la banca', "Come funziona il collegamento con la banca in Gestione Fondi (PSD2, sola lettura), il consenso, perché è su richiesta e l'alternativa dell'estratto conto.", BANCA),
    ('calcoli.html', 'Prova i calcoli', "Calcolatori gratuiti con le stesse formule dell'app Gestione Fondi: regola 50/30/20, fondo di emergenza su misura, proiezione dei risparmi al netto di ritenuta e inflazione, rata del mutuo alla francese.", CALCOLI),
    ('domande.html', 'Domande frequenti', "Le domande più comuni su Gestione Fondi: costi, dispositivi, dati, banca, coppia, calcoli.", DOMANDE),
    ('novita.html', 'Novità', "Le novità di Gestione Fondi versione per versione.", NOVITA),
    ('assistenza.html', 'Assistenza', "Come chiedere aiuto per Gestione Fondi: segnalare un problema dall'app, cosa viene inviato, account e dati.", ASSISTENZA),
    ('privacy.html', 'Informativa sulla privacy', "Quali dati tratta Gestione Fondi, perché, dove stanno e quali sono i tuoi diritti (GDPR).", PRIVACY),
    ('termini.html', 'Termini di servizio', "Le condizioni d'uso di Gestione Fondi, scritte in modo semplice.", TERMINI),
    ('cancellazione-account.html', "Cancellazione dell'account", "Come cancellare l'account di Gestione Fondi e tutti i dati, dall'app o senza l'app.", CANCELLAZIONE),
    ('404.html', 'Pagina non trovata', "Pagina non trovata.", NON_TROVATA),
]
