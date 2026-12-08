import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/banca.dart';
import '../dati/servizi.dart';

/// Apre un indirizzo nel browser; restituisce false se non ci riesce.
typedef ApriIndirizzo = Future<bool> Function(Uri indirizzo);

Future<bool> _apriNelBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

Future<void> apriBanca(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CollegamentoBancaPagina()));

/// Collegamento automatico dei conti con la banca (PSD2, tramite Enable Banking).
class CollegamentoBancaPagina extends StatefulWidget {
  const CollegamentoBancaPagina({super.key, this.apriIndirizzo = _apriNelBrowser});
  final ApriIndirizzo apriIndirizzo;

  @override
  State<CollegamentoBancaPagina> createState() => _CollegamentoBancaPaginaState();
}

class _CollegamentoBancaPaginaState extends State<CollegamentoBancaPagina> {
  Stream<List<Conto>>? _conti;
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
    if (_banca == null) {
      _banca = s.banca;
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
    final testo = esito.errore?.messaggio ?? descriviSalvataggio(esito.salvataggio!);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
  });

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

  Future<void> _scollega(CollegamentoBanca c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Scollegare ${c.banca}?'),
        content: const Text(
          'I movimenti già salvati restano. Quelli nuovi non arriveranno più da soli finché non ricolleghi la banca.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Scollega')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messaggi = ScaffoldMessenger.of(context);
    await _occupato(c.id, () async {
      try {
        await _banca!.ponte.scollega(c.id);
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
                builder: (context, esiti, _) => StreamBuilder<List<Conto>>(
                  stream: _conti,
                  builder: (context, s) => _elenco(context, s.data, collegamenti, esiti),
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
  ) {
    final testo = Theme.of(context).textTheme;
    final errore = _errore;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
                    ? 'Server non raggiungibile'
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
  if (e.categorizzati > 0) '${e.categorizzati} già categorizzati',
  if (e.collegatiScadenze > 0) '${e.collegatiScadenze} pagamenti di scadenze riconosciuti',
  if (e.saldiImpostati > 0) 'saldo allineato alla banca',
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
  });

  final Conto conto;
  final CollegamentoBanca? collegamento;
  final AggiornamentoBanca? esito;
  final bool occupato;
  final bool abilitato;
  final VoidCallback onCollega;
  final Future<void> Function(CollegamentoBanca c, {String? contoBanca}) onAggiorna;
  final ValueChanged<CollegamentoBanca> onScollega;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final c = collegamento;
    final giorniAllaScadenza = c?.validoFino?.difference(DateTime.now()).inDays;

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

    final azioni = <Widget>[
      if (c == null || c.stato == 'scaduto' || c.stato == 'errore')
        FilledButton.icon(
          onPressed: abilitato && !occupato ? onCollega : null,
          icon: const Icon(Icons.add_link),
          label: Text(c == null ? 'Collega' : 'Ricollega'),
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
                      Text(stato, style: testo.bodyMedium),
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
            if (esito != null) ...[
              const SizedBox(height: 8),
              Text(
                esito!.errore != null
                    ? 'Ultimo aggiornamento non riuscito: ${esito!.errore!.messaggio}'
                    : 'Ultimo aggiornamento: ${descriviSalvataggio(esito!.salvataggio!)}',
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

/// Paesi delle banche: l'Italia, e la Lituania per i conti Revolut con IBAN LT.
const _paesi = {
  'IT': 'Italia',
  'LT': 'Lituania (IBAN LT)',
  'IE': 'Irlanda',
  'DE': 'Germania',
  'FR': 'Francia',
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
