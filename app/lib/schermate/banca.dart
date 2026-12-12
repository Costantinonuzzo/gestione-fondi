import 'dart:async';

import 'package:fondi_core/fondi_core.dart' show giorniTra;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/banca.dart';
import '../dati/saldi_banca.dart';
import '../dati/servizi.dart';
import 'banca_chiave.dart' show apriChiavePropria, etichettaChiavePropria;
import 'segnalazione.dart' show apriSegnalazione;

/// Apre un indirizzo nel browser; restituisce false se non ci riesce.
typedef ApriIndirizzo = Future<bool> Function(Uri indirizzo);

Future<bool> _apriNelBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

Future<void> apriBanca(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CollegamentoBancaPagina()));

/// Nella modalita' ristretta il collegamento vale solo per i conti abilitati nel pannello di
/// Enable Banking: l'avviso sparisce da solo quando il server dice che la modalita' e' aperta.
const avvisoBancaSuRichiesta =
    'Il collegamento diretto alla banca è su richiesta: per ora si leggono solo i conti abilitati '
    'da chi gestisce l\'app. Chiedi l\'abilitazione da qui oppure importa l\'estratto conto da '
    'Movimenti: funziona con qualsiasi banca.';

const etichettaAllineaSaldo = 'Allinea il saldo';
const etichettaTogliMovimentiBanca = 'Togli anche i movimenti arrivati dalla banca';
const etichettaChiediAbilitazione = 'Chiedi l\'abilitazione del tuo conto';

/// Collegamento automatico dei conti con la banca (PSD2, tramite Enable Banking).
class CollegamentoBancaPagina extends StatefulWidget {
  const CollegamentoBancaPagina({super.key, this.apriIndirizzo = _apriNelBrowser});
  final ApriIndirizzo apriIndirizzo;

  @override
  State<CollegamentoBancaPagina> createState() => _CollegamentoBancaPaginaState();
}

class _CollegamentoBancaPaginaState extends State<CollegamentoBancaPagina> {
  Stream<List<Conto>>? _conti;
  Stream<Map<String, ({int tutti, int recenti})>>? _daEstratto;
  Stream<Map<String, SaldoBancaConto>>? _saldiBanca;
  SincronizzatoreBanca? _banca;
  ErroreBanca? _errore;
  bool _caricato = false;
  final _occupati = <String>{};
  late final AppLifecycleListener _vita;

  @override
  void initState() {
    super.initState();
    // tornando dal browser della banca: il collegamento è pronto, si leggono i movimenti
    _vita = AppLifecycleListener(onResume: () => unawaited(_ricarica(aggiornaNuovi: true)));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = Servizi.of(context);
    _conti ??= s.archivio.conti();
    _saldiBanca ??= s.archivio.saldiBanca.tutti();
    if (_banca == null) {
      _banca = s.banca;
      if (_banca case final banca?) _daEstratto = s.archivio.movimentiDaEstratto(dal: banca.inizioStorico);
      unawaited(_ricarica());
    }
  }

  @override
  void dispose() {
    _vita.dispose();
    super.dispose();
  }

  Future<void> _ricarica({bool aggiornaNuovi = false}) async {
    final banca = _banca;
    if (banca == null) return;
    final prima = {for (final c in banca.collegamenti.value ?? const <CollegamentoBanca>[]) c.id: c.stato};
    final stato = banca.caricaStato(); // in parallelo: non blocca l'elenco
    try {
      final elenco = await banca.ricarica();
      _errore = null;
      if (aggiornaNuovi) {
        for (final c in elenco.where((c) => c.attivo && prima[c.id] == 'in_attesa')) {
          await _aggiorna(c);
        }
      }
    } on ErroreBanca catch (e) {
      _errore = e;
    }
    await stato;
    if (mounted) setState(() => _caricato = true);
  }

  Future<void> _occupato(String id, Future<void> Function() lavoro) async {
    setState(() => _occupati.add(id));
    try {
      await lavoro();
    } finally {
      if (mounted) setState(() => _occupati.remove(id));
    }
  }

  Future<void> _aggiorna(CollegamentoBanca c, {String? contoBanca}) => _occupato(c.id, () async {
    final banca = _banca!;
    final esito = await banca.aggiorna(c, contoBanca: contoBanca);
    try {
      await banca.ricarica();
    } on ErroreBanca catch (_) {
      // l'esito resta visibile; l'elenco si ricarica alla prossima apertura
    }
    if (!mounted) return;
    final testo = esito.errore?.messaggio ?? descriviAggiornamento(esito);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
  });

  /// Porta il saldo del conto a quello della banca con una correzione di oggi.
  Future<void> _allinea(Conto conto) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    try {
      final d = await archivio.saldiBanca.allinea(conto.id);
      messaggi.showSnackBar(
        SnackBar(
          content: Text(
            d == null
                ? 'Il saldo di ${conto.nome} era già quello della banca'
                : 'Saldo di ${conto.nome} allineato alla banca: correzione di ${d > 0 ? '+' : ''}${euro(d)}',
          ),
        ),
      );
    } on ArgumentError catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('${e.message}')));
    }
  }

  Future<void> _collega(Conto conto) async {
    final banca = _banca!;
    final messaggi = ScaffoldMessenger.of(context);
    final scelta = await showDialog<BancaDisponibile>(
      context: context,
      builder: (_) => _SceltaBanca(ponte: banca.ponte),
    );
    if (scelta == null || !mounted) return;
    await _occupato(conto.id, () async {
      try {
        final r = await banca.ponte.collega(accountId: conto.id, banca: scelta.nome, paese: scelta.paese);
        await banca.ricarica();
        final aperto = await widget.apriIndirizzo(Uri.parse(r.url));
        if (!aperto) {
          messaggi.showSnackBar(SnackBar(content: Text('Apri questo indirizzo nel browser: ${r.url}')));
        }
      } on ErroreBanca catch (e) {
        messaggi.showSnackBar(SnackBar(content: Text(e.messaggio)));
      }
    });
  }

  Future<void> _sostituisci(CollegamentoBanca c, ({int tutti, int recenti}) estratto) async {
    final banca = _banca!;
    final tutto = await showDialog<bool>(
      context: context,
      builder: (_) => _SceltaSostituzione(estratto: estratto, dal: banca.inizioStorico),
    );
    if (tutto == null || !mounted) return;
    final messaggi = ScaffoldMessenger.of(context);
    await _occupato(c.id, () async {
      try {
        final esito = await banca.sostituisciEstratto(c, tutto: tutto);
        messaggi.showSnackBar(SnackBar(content: Text(descriviSostituzione(esito))));
      } on ErroreBanca catch (e) {
        messaggi.showSnackBar(SnackBar(content: Text(e.messaggio)));
      }
    });
  }

  /// La pagina della propria applicazione Enable Banking; al ritorno si rilegge tutto.
  Future<void> _apriChiavePropria() async {
    await apriChiavePropria(context, _banca!);
    if (mounted) await _ricarica();
  }

  /// Apre "Segnala un problema" con la richiesta gia' scritta: banca e paese, mai l'IBAN.
  Future<void> _chiediAbilitazione({Conto? conto, CollegamentoBanca? c}) => apriSegnalazione(
    context,
    testo: [
      'Vorrei collegare la mia banca all\'app.',
      'Banca: ${c?.banca ?? '(scrivi il nome della banca)'}',
      'Paese della banca: ${c?.paese ?? '(scrivi il paese)'}',
      if (conto != null)
        'Conto nell\'app: ${conto.nome} (${conto.spazioCondiviso ? 'condiviso' : 'personale'})',
    ].join('\n'),
    atteso: 'Poter collegare il conto da Movimenti > Banca.',
  );

  Future<void> _scollega(CollegamentoBanca c) async {
    // null: annullato; altrimenti se togliere anche i movimenti arrivati dalla banca
    final togli = await showDialog<bool>(context: context, builder: (context) => _ConfermaScollega(c));
    if (togli == null || !mounted) return;
    final messaggi = ScaffoldMessenger.of(context);
    final archivio = Servizi.of(context).archivio;
    await _occupato(c.id, () async {
      try {
        await _banca!.ponte.scollega(c.id);
        await archivio.saldiBanca.dimentica(c.accountId);
        if (togli) {
          final n = await archivio.togliMovimentiBanca(c.accountId);
          messaggi.showSnackBar(
            SnackBar(
              content: Text(
                n == 1 ? 'Tolto 1 movimento arrivato dalla banca' : 'Tolti $n movimenti arrivati dalla banca',
              ),
            ),
          );
        } else {
          await archivio.confermaInAttesa(c.accountId);
        }
        await _banca!.ricarica();
      } on ErroreBanca catch (e) {
        messaggi.showSnackBar(SnackBar(content: Text(e.messaggio)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final banca = _banca;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Collegamento con la banca'),
        actions: [
          IconButton(
            tooltip: 'Ricarica',
            onPressed: banca == null ? null : () => _ricarica(aggiornaNuovi: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: banca == null
          ? const Center(child: Text('Collegamento con la banca non disponibile qui.'))
          : ValueListenableBuilder<List<CollegamentoBanca>?>(
              valueListenable: banca.collegamenti,
              builder: (context, collegamenti, _) => ValueListenableBuilder<Map<String, AggiornamentoBanca>>(
                valueListenable: banca.esiti,
                builder: (context, esiti, _) => StreamBuilder<Map<String, ({int tutti, int recenti})>>(
                  stream: _daEstratto,
                  builder: (context, estratto) => StreamBuilder<List<Conto>>(
                    stream: _conti,
                    builder: (context, s) => StreamBuilder<Map<String, SaldoBancaConto>>(
                      stream: _saldiBanca,
                      builder: (context, saldi) => ValueListenableBuilder<StatoBanca?>(
                        valueListenable: banca.stato,
                        builder: (context, stato, _) => _elenco(
                          context,
                          s.data,
                          collegamenti,
                          esiti,
                          estratto.data ?? const {},
                          saldi.data ?? const {},
                          stato,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _elenco(
    BuildContext context,
    List<Conto>? conti,
    List<CollegamentoBanca>? collegamenti,
    Map<String, AggiornamentoBanca> esiti,
    Map<String, ({int tutti, int recenti})> daEstratto,
    Map<String, SaldoBancaConto> saldiBanca,
    StatoBanca? stato,
  ) {
    final testo = Theme.of(context).textTheme;
    final errore = _errore;
    final suRichiesta = stato?.suRichiesta ?? false;
    final propria = stato?.chiavePropria;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // nell'uso gratuito di Enable Banking si leggono solo i conti abilitati da chi gestisce l'app;
        // con il contratto di produzione il server risponde "aperta" e l'avviso sparisce
        if (suRichiesta)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 20, color: testo.bodySmall?.color),
                    const SizedBox(width: 8),
                    Expanded(child: Text(avvisoBancaSuRichiesta, style: testo.bodySmall)),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _apriChiavePropria,
                      icon: const Icon(Icons.vpn_key_outlined),
                      label: const Text(etichettaChiavePropria),
                    ),
                    TextButton.icon(
                      onPressed: () => _chiediAbilitazione(),
                      icon: const Icon(Icons.outgoing_mail),
                      label: const Text(etichettaChiediAbilitazione),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (propria != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.vpn_key_outlined),
              title: const Text('Colleghi con la tua applicazione Enable Banking'),
              subtitle: Text('ID ${propria.appId}'),
              trailing: TextButton(onPressed: _apriChiavePropria, child: const Text('Gestisci')),
            ),
          ),
        Text(
          'Con il collegamento i movimenti arrivano da soli a ogni apertura dell\'app, senza scaricare '
          'l\'estratto conto. È in sola lettura: l\'app non può fare pagamenti. Il consenso dura fino a '
          '180 giorni, poi si rinnova da qui.',
          style: testo.bodyMedium,
        ),
        const SizedBox(height: 16),
        if (errore != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: Text(
                errore.nonConfigurato
                    ? 'Il server non è ancora pronto'
                    : errore.stato == 0
                    ? 'Nessuna connessione con il server'
                    : 'Il server ha risposto con un errore',
              ),
              subtitle: Text(errore.messaggio),
            ),
          ),
        if (conti == null || (!_caricato && errore == null))
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (conti.isEmpty)
          const Text('Non ci sono ancora conti: creali dal Cruscotto.')
        else
          for (final conto in conti)
            _SchedaConto(
              conto: conto,
              collegamento: collegamenti?.where((c) => c.accountId == conto.id).firstOrNull,
              esito: esiti.values.where((e) => e.collegamento.accountId == conto.id).lastOrNull,
              occupato:
                  _occupati.contains(conto.id) ||
                  (collegamenti?.any((c) => c.accountId == conto.id && _occupati.contains(c.id)) ?? false),
              abilitato: errore == null,
              onCollega: () => _collega(conto),
              onAggiorna: (c, {contoBanca}) => _aggiorna(c, contoBanca: contoBanca),
              onScollega: _scollega,
              estratto: daEstratto[conto.id],
              onSostituisci: (c) => _sostituisci(c, daEstratto[conto.id]!),
              suRichiesta: suRichiesta,
              onChiediAbilitazione: (c) => _chiediAbilitazione(conto: conto, c: c),
              saldoBanca: saldiBanca[conto.id],
              onAllinea: () => _allinea(conto),
            ),
      ],
    );
  }
}

/// Riassunto dell'esito di un salvataggio, per l'utente.
String descriviSalvataggio(EsitoSalvataggio e) => [
  switch (e.importati) {
    0 => 'Nessun movimento nuovo',
    1 => '1 movimento nuovo',
    final n => '$n movimenti nuovi',
  },
  if (e.inAttesa > 0) e.inAttesa == 1 ? '1 in attesa (già scalato)' : '${e.inAttesa} in attesa (già scalati)',
  if (e.confermati > 0)
    e.confermati == 1 ? '1 in attesa contabilizzato' : '${e.confermati} in attesa contabilizzati',
  if (e.rientrati > 0)
    e.rientrati == 1
        ? '1 in attesa non andato a buon fine: soldi rientrati'
        : '${e.rientrati} in attesa non andati a buon fine: soldi rientrati',
  if (e.categorizzati > 0) '${e.categorizzati} già categorizzati',
  if (e.collegatiScadenze > 0) '${e.collegatiScadenze} pagamenti di scadenze riconosciuti',
  if (e.saldiImpostati > 0) 'saldo allineato alla banca',
].join(' · ');

/// Riassunto di un aggiornamento riuscito, con la correzione del saldo se c'e' stata.
String descriviAggiornamento(AggiornamentoBanca a) {
  final allineato = a.saldo?.allineatoCent;
  return [
    descriviSalvataggio(a.salvataggio!),
    if (allineato != null) 'saldo allineato alla banca (${allineato > 0 ? '+' : ''}${euro(allineato)})',
  ].join(' · ');
}

/// Riassunto della sostituzione dell'estratto con i dati della banca.
String descriviSostituzione(EsitoSostituzione e) => [
  e.tolti == 1 ? '1 movimento dell\'estratto tolto' : '${e.tolti} movimenti dell\'estratto tolti',
  switch (e.salvataggio.importati) {
    0 => 'nessun movimento nuovo dalla banca',
    1 => '1 movimento nuovo dalla banca',
    final n => '$n movimenti nuovi dalla banca',
  },
  if (e.abbinati > 0) '${e.abbinati} con categorie ed etichette riportate',
  if (e.saldoAllineato) 'saldo allineato alla banca',
].join(' · ');

String _quando(DateTime d) {
  final oggi = DateTime.now();
  final ora = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (d.year == oggi.year && d.month == oggi.month && d.day == oggi.day) return 'oggi alle $ora';
  return '${data(d)} alle $ora';
}

class _SchedaConto extends StatelessWidget {
  const _SchedaConto({
    required this.conto,
    required this.collegamento,
    required this.esito,
    required this.occupato,
    required this.abilitato,
    required this.onCollega,
    required this.onAggiorna,
    required this.onScollega,
    this.estratto,
    this.onSostituisci,
    this.suRichiesta = false,
    this.onChiediAbilitazione,
    this.saldoBanca,
    this.onAllinea,
  });

  final Conto conto;
  final CollegamentoBanca? collegamento;
  final AggiornamentoBanca? esito;
  final bool occupato;
  final bool abilitato;
  final VoidCallback onCollega;
  final Future<void> Function(CollegamentoBanca c, {String? contoBanca}) onAggiorna;
  final ValueChanged<CollegamentoBanca> onScollega;

  /// Movimenti del conto arrivati dall'estratto conto (tutti e quelli che la banca puo' sostituire).
  final ({int tutti, int recenti})? estratto;
  final ValueChanged<CollegamentoBanca>? onSostituisci;

  /// Modalita' ristretta: un collegamento fallito di solito vuol dire conto non ancora abilitato.
  final bool suRichiesta;
  final ValueChanged<CollegamentoBanca?>? onChiediAbilitazione;

  /// L'ultimo saldo letto dalla banca, a confronto con quello dell'app.
  final SaldoBancaConto? saldoBanca;
  final VoidCallback? onAllinea;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final c = collegamento;
    final sb = saldoBanca;
    final giorniAllaScadenza = c?.validoFino == null ? null : giorniTra(DateTime.now(), c!.validoFino!);

    final (IconData icona, Color colore, String stato) = switch (c?.stato) {
      null => (Icons.link_off, schema.onSurfaceVariant, 'Non collegato'),
      'in_attesa' => (
        Icons.hourglass_top,
        schema.tertiary,
        'In attesa del consenso nella pagina della banca',
      ),
      'attivo' => (
        Icons.link,
        schema.primary,
        [
          'Collegato a ${c!.banca}',
          if (c.ultimoAggiornamento != null) 'aggiornato ${_quando(c.ultimoAggiornamento!)}',
          if (c.validoFino != null) 'consenso fino al ${data(c.validoFino!)}',
        ].join(' · '),
      ),
      'scaduto' => (Icons.link_off, schema.error, 'Consenso scaduto: ricollega ${c!.banca}'),
      _ => (
        Icons.error_outline,
        schema.error,
        'Collegamento non riuscito${c!.errore != null ? ': ${c.errore}' : ''}',
      ),
    };
    final daAbilitare = suRichiesta && c?.stato == 'errore' && onChiediAbilitazione != null;
    final descrizione = daAbilitare
        ? '$stato\nPer ora il conto va prima abilitato da chi gestisce l\'app: chiedilo da qui.'
        : stato;

    final azioni = <Widget>[
      if (c == null || c.stato == 'scaduto' || c.stato == 'errore')
        FilledButton.icon(
          onPressed: abilitato && !occupato ? onCollega : null,
          icon: const Icon(Icons.add_link),
          label: Text(c == null ? 'Collega' : 'Ricollega'),
        ),
      if (daAbilitare)
        OutlinedButton.icon(
          onPressed: occupato ? null : () => onChiediAbilitazione!(c),
          icon: const Icon(Icons.outgoing_mail),
          label: const Text('Chiedi l\'abilitazione'),
        ),
      if (c != null && c.attivo)
        FilledButton.icon(
          onPressed: occupato ? null : () => onAggiorna(c),
          icon: const Icon(Icons.sync),
          label: const Text('Aggiorna ora'),
        ),
      if (c != null && c.attivo && giorniAllaScadenza != null && giorniAllaScadenza <= 14)
        OutlinedButton.icon(
          onPressed: abilitato && !occupato ? onCollega : null,
          icon: const Icon(Icons.autorenew),
          label: const Text('Rinnova consenso'),
        ),
      if (c != null && c.attivo && saldoBanca != null && !saldoBanca!.corrisponde && onAllinea != null)
        OutlinedButton.icon(
          onPressed: occupato ? null : onAllinea,
          icon: const Icon(Icons.balance),
          label: const Text(etichettaAllineaSaldo),
        ),
      if (c != null && c.attivo && (estratto?.tutti ?? 0) > 0 && onSostituisci != null)
        OutlinedButton.icon(
          onPressed: occupato ? null : () => onSostituisci!(c),
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Sostituisci l\'estratto'),
        ),
      if (c != null && c.stato != 'scaduto')
        TextButton(
          onPressed: occupato ? null : () => onScollega(c),
          child: Text(c.stato == 'in_attesa' ? 'Annulla' : 'Scollega'),
        ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icona, color: colore),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${conto.nome} · ${conto.spazioCondiviso ? 'condiviso' : 'personale'}',
                        style: testo.titleMedium,
                      ),
                      Text(descrizione, style: testo.bodyMedium),
                    ],
                  ),
                ),
                if (occupato) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator()),
              ],
            ),
            if (c != null && c.attivo && giorniAllaScadenza != null && giorniAllaScadenza <= 14) ...[
              const SizedBox(height: 8),
              Text(
                giorniAllaScadenza <= 0
                    ? 'Il consenso scade oggi.'
                    : 'Il consenso scade tra $giorniAllaScadenza ${giorniAllaScadenza == 1 ? 'giorno' : 'giorni'}.',
                style: testo.bodyMedium?.copyWith(color: schema.error),
              ),
            ],
            if (c != null && c.attivo && c.conti.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: c.conti.any((x) => x.uid == c.contoBanca) ? c.contoBanca : null,
                decoration: const InputDecoration(labelText: 'Conto della banca da leggere'),
                items: [for (final x in c.conti) DropdownMenuItem(value: x.uid, child: Text(x.etichetta))],
                onChanged: occupato
                    ? null
                    : (uid) {
                        if (uid != null && uid != c.contoBanca) onAggiorna(c, contoBanca: uid);
                      },
              ),
            ],
            if (c != null && c.attivo && (estratto?.tutti ?? 0) > 0) ...[
              const SizedBox(height: 8),
              Text(
                estratto!.tutti == 1
                    ? '1 movimento di questo conto viene dall\'estratto conto importato: '
                          'puoi sostituirlo con quello della banca.'
                    : '${estratto!.tutti} movimenti di questo conto vengono dall\'estratto conto importato: '
                          'puoi sostituirli con quelli della banca.',
                style: testo.bodyMedium,
              ),
            ],
            if (c != null && c.attivo && sb != null) ...[
              const SizedBox(height: 8),
              Text(
                [
                  'Saldo della banca: ${euro(sb.attesoCent)}',
                  if (sb.inAttesaCent != 0) 'in attesa ${euro(sb.inAttesaCent)} già contati',
                  if (sb.corrisponde) 'uguale nell\'app',
                ].join(' · '),
                style: testo.bodyMedium,
              ),
              if (!sb.corrisponde)
                Text(
                  'Nell\'app ${euro(sb.appCent)}: ${sb.differenzaCent > 0 ? 'mancano' : 'ci sono in più'} '
                  '${euro(sb.differenzaCent.abs())} rispetto alla banca. '
                  'Controlla i movimenti del conto, oppure allinea il saldo con una correzione di oggi.',
                  style: testo.bodyMedium?.copyWith(color: schema.error),
                ),
            ],
            if (esito != null) ...[
              const SizedBox(height: 8),
              Text(
                esito!.errore != null
                    ? 'Ultimo aggiornamento non riuscito: ${esito!.errore!.messaggio}'
                    : 'Ultimo aggiornamento: ${descriviAggiornamento(esito!)}',
                style: testo.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 8, children: azioni),
          ],
        ),
      ),
    );
  }
}

/// Conferma dello scollegamento: restituisce true se vanno tolti anche i
/// movimenti arrivati dalla banca, false se restano, null se si annulla.
class _ConfermaScollega extends StatefulWidget {
  const _ConfermaScollega(this.c);
  final CollegamentoBanca c;

  @override
  State<_ConfermaScollega> createState() => _ConfermaScollegaState();
}

class _ConfermaScollegaState extends State<_ConfermaScollega> {
  var _togli = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Scollegare ${widget.c.banca}?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _togli
              ? 'I movimenti arrivati da questo collegamento vengono tolti dal conto; restano quelli scritti '
                    'a mano o importati da un estratto. Ricollegando la banca arrivano quelli giusti.'
              : 'I movimenti già salvati restano. Quelli nuovi non arriveranno più da soli finché non ricolleghi '
                    'la banca.',
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _togli,
          onChanged: (v) => setState(() => _togli = v ?? false),
          title: const Text(etichettaTogliMovimentiBanca),
          subtitle: const Text('Per esempio se la banca ha letto il conto sbagliato'),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      FilledButton(onPressed: () => Navigator.pop(context, _togli), child: const Text('Scollega')),
    ],
  );
}

/// Chiede cosa togliere dell'estratto conto: restituisce true per tutto,
/// false per il solo periodo che la banca fornisce.
class _SceltaSostituzione extends StatefulWidget {
  const _SceltaSostituzione({required this.estratto, required this.dal});
  final ({int tutti, int recenti}) estratto;
  final DateTime dal;

  @override
  State<_SceltaSostituzione> createState() => _SceltaSostituzioneState();
}

class _SceltaSostituzioneState extends State<_SceltaSostituzione> {
  late bool _tutto = widget.estratto.recenti == 0;

  @override
  Widget build(BuildContext context) {
    final n = widget.estratto;
    final dal = data(widget.dal);
    final testo = Theme.of(context).textTheme;
    Widget scelta({required Key key, required bool tutto, required String titolo, required String spiega}) =>
        ListTile(
          key: key,
          contentPadding: EdgeInsets.zero,
          leading: Icon(_tutto == tutto ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          title: Text(titolo),
          subtitle: Text(spiega),
          enabled: tutto || n.recenti > 0,
          onTap: () => setState(() => _tutto = tutto),
        );
    return AlertDialog(
      title: const Text('Sostituire l\'estratto con i dati della banca?'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'La banca fornisce i movimenti dal $dal in poi. Quelli dell\'estratto conto vengono tolti '
                'e al loro posto arrivano quelli della banca.',
              ),
              const SizedBox(height: 8),
              scelta(
                key: const Key('sostituisci_recenti'),
                tutto: false,
                titolo: 'Solo dal $dal (${n.recenti})',
                spiega:
                    'Consigliato: i movimenti più vecchi dell\'estratto restano, '
                    'così grafici e confronti non perdono lo storico.',
              ),
              scelta(
                key: const Key('sostituisci_tutto'),
                tutto: true,
                titolo: 'Tutto l\'estratto (${n.tutti})',
                spiega: 'Restano solo i movimenti della banca: quelli prima del $dal non ci saranno più.',
              ),
              const SizedBox(height: 8),
              Text(
                'Categorie, etichette e scontrini passano al movimento della banca uguale '
                '(stesso importo, data vicina). Il saldo viene allineato a quello della banca.',
                style: testo.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, _tutto), child: const Text('Sostituisci')),
      ],
    );
  }
}

/// Paesi coperti da Enable Banking: l'Italia prima, poi la Lituania (Revolut con IBAN LT), poi gli altri.
const _paesi = {
  'IT': 'Italia',
  'LT': 'Lituania (Revolut con IBAN LT)',
  'AT': 'Austria',
  'BE': 'Belgio',
  'BG': 'Bulgaria',
  'CY': 'Cipro',
  'HR': 'Croazia',
  'DK': 'Danimarca',
  'EE': 'Estonia',
  'FI': 'Finlandia',
  'FR': 'Francia',
  'DE': 'Germania',
  'GR': 'Grecia',
  'IE': 'Irlanda',
  'IS': 'Islanda',
  'LV': 'Lettonia',
  'LI': 'Liechtenstein',
  'LU': 'Lussemburgo',
  'MT': 'Malta',
  'NO': 'Norvegia',
  'NL': 'Paesi Bassi',
  'PL': 'Polonia',
  'PT': 'Portogallo',
  'GB': 'Regno Unito',
  'CZ': 'Repubblica Ceca',
  'RO': 'Romania',
  'SK': 'Slovacchia',
  'SI': 'Slovenia',
  'ES': 'Spagna',
  'SE': 'Svezia',
  'HU': 'Ungheria',
};

/// Elenco delle banche, con ricerca. Revolut in cima.
class _SceltaBanca extends StatefulWidget {
  const _SceltaBanca({required this.ponte});
  final PonteBanca ponte;

  @override
  State<_SceltaBanca> createState() => _SceltaBancaState();
}

class _SceltaBancaState extends State<_SceltaBanca> {
  String _paese = 'IT';
  late Future<List<BancaDisponibile>> _banche = _carica();
  String _cerca = '';

  Future<List<BancaDisponibile>> _carica() => widget.ponte
      .banche(_paese)
      .then(
        (b) => [...b]
          ..sort((x, y) {
            final rx = x.nome.toLowerCase().contains('revolut') ? 0 : 1;
            final ry = y.nome.toLowerCase().contains('revolut') ? 0 : 1;
            return rx != ry ? rx - ry : x.nome.toLowerCase().compareTo(y.nome.toLowerCase());
          }),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Scegli la banca'),
      content: SizedBox(
        width: 420,
        height: 460,
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _paese,
              decoration: const InputDecoration(labelText: 'Paese della banca'),
              items: [for (final e in _paesi.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() {
                _paese = v ?? 'IT';
                _banche = _carica();
              }),
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Cerca la banca'),
              onChanged: (v) => setState(() => _cerca = v.trim().toLowerCase()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<BancaDisponibile>>(
                future: _banche,
                builder: (context, s) {
                  if (s.hasError) return Text('${s.error}');
                  final banche = s.data;
                  if (banche == null) return const Center(child: CircularProgressIndicator());
                  final visibili = banche.where((b) => b.nome.toLowerCase().contains(_cerca)).toList();
                  if (visibili.isEmpty) return const Center(child: Text('Nessuna banca trovata'));
                  return ListView(
                    children: [
                      for (final b in visibili)
                        ListTile(
                          leading: const Icon(Icons.account_balance_outlined),
                          title: Text(b.nome),
                          onTap: () => Navigator.pop(context, b),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla'))],
    );
  }
}
