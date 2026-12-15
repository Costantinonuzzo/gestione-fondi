import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';

/// Apre la guida "Come iniziare".
Future<void> apriComeIniziare(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaComeIniziare()));

/// Una sezione della guida: titolo, due righe di spiegazione e i punti.
class VoceGuida {
  const VoceGuida(this.titolo, this.icona, this.testo, this.punti);
  final String titolo;
  final IconData icona;
  final String testo;
  final List<String> punti;
}

/// Il contenuto della guida, usato anche dal sito (docs/come-iniziare.html).
const guidaComeIniziare = <VoceGuida>[
  VoceGuida(
    'Spazi e sezioni',
    Icons.workspaces_outlined,
    'Ogni dato sta in uno spazio. Lo spazio Personale lo vedi solo tu; lo spazio di coppia lo '
        'vedete in due e ci vanno i conti e le spese in comune.',
    [
      'In alto a destra nel Cruscotto, nei Movimenti e in Analisi scegli cosa guardare: Tutto, Personale '
          'o la coppia.',
      'Lo spazio di coppia lo crea una persona sola e invita l\'altra dal Profilo con un codice.',
      'I conti personali non arrivano mai sul dispositivo dell\'altra persona.',
    ],
  ),
  VoceGuida(
    'Conti',
    Icons.account_balance_wallet_outlined,
    'Un conto per ogni posto dove stanno i tuoi soldi: conto corrente, carta prepagata, contanti, '
        'conto deposito, salvadanaio, investimenti, mutui e prestiti.',
    [
      'Cruscotto > Conti > "Aggiungi conto". Il saldo di partenza è quello del giorno in cui lo crei.',
      'Il conto deposito e il salvadanaio si possono legare al conto da cui si riempiono: i '
          'trasferimenti si riconoscono da soli e gli interessi si calcolano come fa la banca.',
      'Toccando un conto si apre la sua pagina: Contanti, deposito, investimenti e mutuo hanno '
          'strumenti dedicati (prelievi e prestiti, interessi, posizioni, piano di ammortamento).',
    ],
  ),
  VoceGuida(
    'Movimenti',
    Icons.receipt_long_outlined,
    'Spese, entrate e trasferimenti. Arrivano in tre modi, anche insieme.',
    [
      'Estratto conto: dalla tua banca esporta i movimenti (Revolut: conto > Estratto conto > Excel o '
          'CSV), poi Movimenti > menu ⋮ > "Importa estratto conto". Quelli già presenti non si duplicano.',
      'A mano: il bottone + apre "Aggiungi" con spesa, entrata, trasferimento tra conti, scontrino e '
          'scadenza. Nella nuova spesa le categorie che usi di più sono già lì da toccare.',
      'Banca collegata: movimenti automatici in sola lettura. Se per il tuo conto non è ancora '
          'abilitato, da Movimenti > menu ⋮ > Banca puoi usare la tua applicazione Enable Banking (gratuita per '
          'i propri conti, con i passi guidati) oppure chiedere l\'abilitazione con un tocco.',
      'Le categorie si assegnano da sole dalle descrizioni; quelle "da smistare" le confermi tu una '
          'volta e l\'app impara.',
      'Un prelievo al bancomat è un trasferimento verso i Contanti, non una spesa.',
    ],
  ),
  VoceGuida(
    'Pianifica',
    Icons.event_note_outlined,
    'Quello che deve ancora succedere: scadenze, budget, obiettivi, soldi da mettere da parte, viaggi.',
    [
      'Scadenze: bollette, abbonamenti, affitto, rate. L\'app le propone dai movimenti ripetuti e '
          'avvisa quando un importo aumenta.',
      'Budget per categoria con il riporto da un mese all\'altro.',
      'Obiettivi e fondo d\'emergenza su misura, con il piano di risparmio mensile.',
      'Viaggi con la valuta e il cambio della BCE già pronto.',
    ],
  ),
  VoceGuida(
    'Analisi e Cruscotto',
    Icons.insights_outlined,
    'Il Cruscotto dice quanto puoi spendere oggi e come va il mese; l\'Analisi guarda indietro e avanti.',
    [
      'Il Cruscotto lo componi tu: menu ⋮ > "Personalizza il cruscotto" per accendere, spegnere e '
          'spostare i moduli. Gli strumenti nel Cruscotto sono 4: gli altri in "Tutti gli strumenti".',
      '"Quanto posso spendere": saldo disponibile meno le scadenze fino al prossimo stipendio e il piano.',
      'Previsione del saldo a fine mese con la fascia di incertezza e la stagionalità del tuo anno.',
      'Salute finanziaria in 7 indicatori, con lo storico mese per mese e i consigli.',
      'Patrimonio netto nel tempo, confronti con l\'anno scorso, resoconto dell\'anno.',
    ],
  ),
  VoceGuida(
    'In coppia',
    Icons.favorite_outline,
    'Le spese comuni si dividono con la regola che scegliete voi: a metà o in proporzione al reddito.',
    [
      'Ogni spesa del conto comune dice chi l\'ha pagata; a fine mese l\'app calcola chi deve a chi.',
      'Il resoconto di coppia arriva il primo del mese, se lo volete.',
      '"Amici e rimborsi" tiene i conti con gli altri: cene anticipate, prestiti, rimborsi attesi.',
    ],
  ),
  VoceGuida(
    'Sicurezza e dati',
    Icons.lock_outline,
    'I dati stanno sul tuo dispositivo e su un server in Europa, e si sincronizzano tra i tuoi dispositivi.',
    [
      'Profilo > Blocco: PIN o impronta all\'apertura.',
      'Profilo > Backup: esporta tutto in un file e, se vuoi, un backup automatico.',
      'Profilo > "Elimina account" cancella tutto per sempre; lo spazio di coppia passa all\'altra persona.',
      'Profilo > "Segnala un problema": racconti cosa è successo e arriva a chi sviluppa l\'app, con il '
          'registro degli errori se vuoi; funziona anche senza rete.',
    ],
  ),
  VoceGuida(
    'Senza connessione',
    Icons.cloud_off_outlined,
    'L\'app funziona anche senza internet: tutto si salva sul dispositivo e parte verso il server '
        'appena torna la rete.',
    [
      'Se resti offline con modifiche in attesa, una riga in basso (sul PC in alto) te lo dice e sparisce da sola.',
      'Profilo > Avanzate mostra lo stato della sincronizzazione e quante modifiche aspettano.',
      'Banca, inviti ed "Elimina account" hanno bisogno della rete: se manca, l\'app lo dice e basta riprovare.',
      'Se la sessione scade torni all\'accesso con l\'email già scritta: i dati sul dispositivo restano.',
    ],
  ),
  VoceGuida(
    'Sul telefono e per tutti',
    Icons.smartphone_outlined,
    'La stessa app su Windows e Android: sul telefono le cinque aree stanno nella barra in basso.',
    [
      'Profilo > App: testo più grande e contrasto alto, oppure segue le impostazioni del sistema.',
      'Un widget per la schermata iniziale mostra il saldo disponibile.',
      'Quando c\'è una versione nuova, il Profilo lo dice e la scarichi da lì.',
    ],
  ),
];

/// Guida all'app, una sezione per area.
class PaginaComeIniziare extends StatelessWidget {
  const PaginaComeIniziare({super.key});

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Come iniziare')),
      body: Larghezza(
        massima: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Text(
              'In quattro righe: crea i conti, porta dentro i movimenti (estratto conto o a mano), '
              'lascia che l\'app li metta in ordine e guarda il Cruscotto. Qui sotto, area per area, '
              'dove stanno le cose.',
              style: testo.bodyLarge,
            ),
            const SizedBox(height: 12),
            for (final v in guidaComeIniziare)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconaModulo(v.icona),
                          const SizedBox(width: 12),
                          Expanded(child: Text(v.titolo, style: testo.titleMedium)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(v.testo, style: testo.bodyMedium),
                      const SizedBox(height: 6),
                      for (final p in v.punti)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.circle, size: 6),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(p, style: testo.bodyMedium)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
