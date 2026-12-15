from p1 import INDEX, FUNZIONI, SCARICA
from p2 import COME_INIZIARE, BANCA
from p3 import ASSISTENZA, PRIVACY, TERMINI, CANCELLAZIONE, NON_TROVATA
from p4 import CALCOLI

PAGINE = [
    ('index.html', 'Gestione Fondi', "Conti, spese, scadenze, risparmi e investimenti in un'app sola, da soli o in coppia. Gratuita, su Android e Windows, funziona anche offline.", INDEX, True),
    ('funzioni.html', 'Tutte le funzioni', "Tutte le funzioni di Gestione Fondi, area per area: Cruscotto, Movimenti, Scadenze, Pianifica, Analisi, coppia, conti, calcoli finanziari, banca, sicurezza.", FUNZIONI),
    ('scarica.html', 'Scarica e installa', "Scarica Gestione Fondi per Android (APK) e Windows (installer o versione portatile), con le istruzioni per installare e aggiornare e le novità di ogni versione.", SCARICA),
    ('come-iniziare.html', 'Guida', "La guida di Gestione Fondi: i primi quattro passi, conti, movimenti, scadenze, pianificazione, analisi, coppia, sicurezza e uso senza connessione.", COME_INIZIARE),
    ('collegamento-banca.html', 'Collegare la banca', "Come collegare la banca a Gestione Fondi in sola lettura (PSD2) con la tua applicazione Enable Banking: i tre indirizzi da copiare, i passi, il consenso e i problemi comuni.", BANCA),
    ('calcoli.html', 'Prova i calcoli', "Calcolatori gratuiti con le stesse formule dell'app Gestione Fondi: regola 50/30/20, fondo di emergenza su misura, proiezione dei risparmi al netto di ritenuta e inflazione, rata del mutuo alla francese.", CALCOLI),
    ('assistenza.html', 'Aiuto', "Domande frequenti su Gestione Fondi e come chiedere aiuto: segnalare un problema dall'app, cosa viene inviato, account e dati.", ASSISTENZA),
    ('privacy.html', 'Informativa sulla privacy', "Quali dati tratta Gestione Fondi, perché, dove stanno e quali sono i tuoi diritti (GDPR).", PRIVACY),
    ('termini.html', 'Termini di servizio', "Le condizioni d'uso di Gestione Fondi, scritte in modo semplice.", TERMINI),
    ('cancellazione-account.html', "Cancellazione dell'account", "Come cancellare l'account di Gestione Fondi e tutti i dati, dall'app o senza l'app.", CANCELLAZIONE),
    ('404.html', 'Pagina non trovata', "Pagina non trovata.", NON_TROVATA),
]

# Vecchi indirizzi che restano come rimandi automatici alla nuova posizione
# (l'ancora dell'indirizzo vecchio, se c'e', viene portata dietro).
RIMANDI = [
    ('domande.html', 'Domande frequenti', 'assistenza.html', '#domande'),
    ('novita.html', 'Novità', 'scarica.html', '#novita'),
]
