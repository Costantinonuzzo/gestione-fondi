import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto, formattaImportoSemplice;
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/investimenti.dart';
import '../dati/servizi.dart';

const _cifre = [FontFeature.tabularFigures()];

String _percento(double v, {int decimali = 1, bool segno = false}) =>
    '${segno && v > 0 ? '+' : ''}${v.toStringAsFixed(decimali).replaceAll('.', ',')}%';

String _conSegno(int cent) => '${cent > 0 ? '+' : ''}${euro(cent)}';

/// Quantita' senza zeri inutili: 50, 12,5, 0,02.
String _testoQuantita(double q) {
  var s = q.toStringAsFixed(6);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  return s.replaceAll('.', ',');
}

int? _cent(String testo) {
  try {
    return centesimiDaTesto(testo);
  } on FormatException {
    return null;
  }
}

/// Un numero scritto all'italiana (12,5) o con il punto (0.02).
double? _numero(String testo) {
  var s = testo.trim().replaceAll(' ', '');
  if (s.contains(',')) s = s.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(s);
}

/// Apre la pagina degli investimenti del conto [contoId] (un conto "investimenti").
Future<void> apriInvestimenti(BuildContext context, String contoId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaInvestimenti(contoId: contoId)));

/// Il valore di oggi, quanto si e' investito e guadagnato, le imposte se si
/// vendesse, le posizioni una per una e com'e' composto il portafoglio.
class PaginaInvestimenti extends StatefulWidget {
  const PaginaInvestimenti({super.key, required this.contoId});
  final String contoId;

  @override
  State<PaginaInvestimenti> createState() => _PaginaInvestimentiState();
}

class _PaginaInvestimentiState extends State<PaginaInvestimenti> {
  Stream<QuadroInvestimenti?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.investimenti.osservaQuadro(widget.contoId);
  }

  ArchivioInvestimenti get _archivio => Servizi.of(context).archivio.investimenti;

  Future<void> _aggiungi(QuadroInvestimenti q) async {
    final archivio = _archivio;
    final p = await apriPosizione(context, oggi: q.oggi);
    if (p != null) await archivio.salvaPosizione(q.contoId, p);
  }

  Future<void> _aggiornaPrezzi(QuadroInvestimenti q, [List<Posizione>? quali]) async {
    final archivio = _archivio;
    final prezzi = await showDialog<Map<String, int>>(
      context: context,
      builder: (_) => _DialogoPrezzi(posizioni: quali ?? q.portafoglio.posizioni),
    );
    if (prezzi != null && prezzi.isNotEmpty) await archivio.aggiornaPrezzi(q.contoId, prezzi);
  }

  Future<void> _azioni(QuadroInvestimenti q, Posizione p) async {
    final scelta = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(p.nome, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text('${_testoQuantita(p.quantita)} × ${euro(p.prezzoCent)} = ${euro(p.valoreCent)}'),
            ),
            ListTile(
              leading: const Icon(Icons.price_change_outlined),
              title: const Text('Aggiorna il prezzo'),
              onTap: () => Navigator.pop(context, 'prezzo'),
            ),
            ListTile(
              leading: const Icon(Icons.add_shopping_cart_outlined),
              title: const Text('Ho comprato altre unità'),
              onTap: () => Navigator.pop(context, 'acquisto'),
            ),
            ListTile(
              leading: const Icon(Icons.sell_outlined),
              title: const Text('Ho venduto'),
              onTap: () => Navigator.pop(context, 'vendita'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Modifica'),
              onTap: () => Navigator.pop(context, 'modifica'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Elimina'),
              onTap: () => Navigator.pop(context, 'elimina'),
            ),
          ],
        ),
      ),
    );
    if (scelta == null || !mounted) return;
    final archivio = _archivio;
    switch (scelta) {
      case 'prezzo':
        await _aggiornaPrezzi(q, [p]);
      case 'acquisto':
        final esito = await showDialog<(double, int)>(
          context: context,
          builder: (_) => _DialogoAcquisto(posizione: p),
        );
        if (esito != null) {
          await archivio.salvaPosizione(
            q.contoId,
            p.dopoAcquisto(esito.$1, esito.$2, giorno: _giorno(q.oggi)),
          );
        }
      case 'vendita':
        final esito = await showDialog<(double, int)>(
          context: context,
          builder: (_) => _DialogoVendita(posizione: p),
        );
        if (esito != null) {
          final v = p.vendita(esito.$1, esito.$2, giorno: _giorno(q.oggi));
          if (v.residua == null) {
            await archivio.eliminaPosizione(q.contoId, p.id);
          } else {
            await archivio.salvaPosizione(q.contoId, v.residua!);
          }
        }
      case 'modifica':
        final nuova = await apriPosizione(context, attuale: p, oggi: q.oggi);
        if (nuova != null) await archivio.salvaPosizione(q.contoId, nuova);
      case 'elimina':
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Eliminare ${p.nome}?'),
            content: const Text(
              'La posizione sparisce dal portafoglio e il valore del conto viene ricalcolato.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
            ],
          ),
        );
        if (ok == true) await archivio.eliminaPosizione(q.contoId, p.id);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuadroInvestimenti?>(
    stream: _dati,
    builder: (context, s) {
      final q = s.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(q?.nome ?? 'Investimenti'),
          actions: [
            if (q != null)
              IconButton(
                tooltip: 'Aggiungi posizione',
                icon: const Icon(Icons.add),
                onPressed: () => _aggiungi(q),
              ),
            if (q != null && !q.portafoglio.vuoto)
              IconButton(
                tooltip: 'Aggiorna i prezzi',
                icon: const Icon(Icons.price_change_outlined),
                onPressed: () => _aggiornaPrezzi(q),
              ),
            if (q != null && q.portafoglio.vuoto)
              IconButton(
                tooltip: 'Aggiorna valore',
                icon: const Icon(Icons.edit_note),
                onPressed: () =>
                    aggiornaValoreConto(context, accountId: q.contoId, nome: q.nome, saldoCent: q.saldoCent),
              ),
            if (q != null)
              IconButton(
                tooltip: 'Modifica conto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final archivio = Servizi.of(context).archivio;
                  final conto = (await archivio.conti().first).where((c) => c.id == q.contoId).firstOrNull;
                  if (conto != null && context.mounted) await apriConto(context, conto);
                },
              ),
          ],
        ),
        body: switch ((s.connectionState, q)) {
          (_, final q?) => Larghezza(
            massima: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: _contenuto(context, q),
            ),
          ),
          (ConnectionState.waiting, _) => const Center(child: CircularProgressIndicator()),
          _ => const Center(child: Text('Questo conto non c\'è più.')),
        },
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, QuadroInvestimenti q) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final p = q.portafoglio;
    final vecchi = p.prezziVecchi;
    return [
      Text('Quanto vale oggi', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
      Text(euro(q.valoreCent), style: testo.displaySmall?.copyWith(fontFeatures: _cifre)),
      if (p.vuoto) ...[
        Text('Valore scritto a mano sul conto. Lo aggiorni quando cambia.', style: testo.bodySmall),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.show_chart),
            title: const Text('Nessuna posizione'),
            subtitle: const Text(
              'Se questo è un conto titoli, aggiungi ETF, azioni, fondi, obbligazioni o cripto: l\'app '
              'calcola valore, guadagno, imposte se vendessi e com\'è composto il portafoglio, e tiene '
              'il conto allineato. Per casa, auto e altri beni basta "Aggiorna valore".',
            ),
            trailing: FilledButton(onPressed: () => _aggiungi(q), child: const Text('Aggiungi')),
          ),
        ),
      ] else ...[
        Text(
          p.prezziAggiornatiAl == null
              ? 'Prezzi scritti a mano.'
              : 'Prezzi scritti a mano, il meno recente del ${data(p.prezziAggiornatiAl!)}.',
          style: testo.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Dato(titolo: 'Investito', valore: euro(p.investitoCent), nota: 'al prezzo medio di carico'),
            _Dato(
              titolo: p.guadagnoTotaleCent < 0 ? 'Perdita' : 'Guadagno',
              valore: _conSegno(p.guadagnoTotaleCent),
              colore: p.guadagnoTotaleCent < 0
                  ? schema.error
                  : (p.guadagnoTotaleCent > 0 ? colori.positivo : null),
              nota: [
                if (p.rendimento case final r?) '${_percento(r, segno: true)} sull\'investito',
                if (p.cedoleCent != 0) 'con ${euro(p.cedoleCent)} di cedole e dividendi',
              ].join(', '),
            ),
            _Dato(
              titolo: 'Se vendessi oggi',
              valore: euro(p.nettoCent),
              nota: p.impostaStimataCent == 0
                  ? 'nessuna imposta: non ci sono plusvalenze'
                  : 'tolte ${euro(p.impostaStimataCent)} di imposte stimate',
            ),
            _Dato(
              titolo: 'Rendimento annuo',
              valore: p.rendimentoAnnuo == null ? '—' : _percento(p.rendimentoAnnuo!, segno: true),
              nota: p.rendimentoAnnuo == null
                  ? 'serve la data del primo acquisto'
                  : 'composto, dal primo acquisto (approssimato)',
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (q.scostamentoCent case final scarto? when scarto.abs() >= 100)
          Card(
            child: ListTile(
              leading: Icon(Icons.info_outline, color: schema.tertiary),
              title: Text('Il conto segna ${euro(q.saldoCent)}, le posizioni valgono ${euro(p.valoreCent)}'),
              subtitle: const Text(
                'Di solito l\'app allinea il conto da sola quando cambi una posizione. Puoi farlo ora.',
              ),
              trailing: TextButton(
                onPressed: () => _archivio.allineaConto(q.contoId, p.posizioni),
                child: const Text('Allinea'),
              ),
            ),
          ),
        if (vecchi.isNotEmpty)
          Card(
            child: ListTile(
              leading: Icon(Icons.schedule, color: colori.ambra),
              title: Text(
                vecchi.length == 1
                    ? 'Il prezzo di ${vecchi.single.nome} ha più di $giorniPrezzoVecchio giorni'
                    : '${vecchi.length} prezzi hanno più di $giorniPrezzoVecchio giorni',
              ),
              subtitle: const Text('Il valore e il guadagno sono fermi a quel giorno.'),
              trailing: TextButton(
                onPressed: () => _aggiornaPrezzi(q, vecchi),
                child: const Text('Aggiorna'),
              ),
            ),
          ),
        _Sezione(
          titolo: 'Le posizioni',
          nota: 'Tocca una posizione per aggiornare il prezzo, registrare un acquisto o una vendita.',
          child: Column(
            children: [
              for (final (i, pos) in p.posizioni.indexed)
                _RigaPosizione(posizione: pos, peso: p.pesi[i], onTap: () => _azioni(q, pos)),
            ],
          ),
        ),
        _Composizione(quadro: q),
        const SizedBox(height: 12),
        Text(
          'Prezzi scritti a mano: l\'app non è collegata ai mercati. Imposte stimate con le aliquote del 2026 '
          '(26%; 12,5% sui titoli di Stato; 33% sulle cripto), posizione per posizione e senza compensare le '
          'minusvalenze. Sono conti, non consigli di investimento.',
          style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
        ),
      ],
    ];
  }
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

class _RigaPosizione extends StatelessWidget {
  const _RigaPosizione({required this.posizione, required this.peso, required this.onTap});
  final Posizione posizione;
  final double peso;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = posizione;
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final guadagno = p.guadagnoTotaleCent;
    final coloreGuadagno = guadagno < 0
        ? schema.error
        : (guadagno > 0 ? colori.positivo : schema.onSurfaceVariant);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: _PallinoTipo(p.tipo),
      title: Text(p.nome),
      subtitle: Text(
        [
          '${_testoQuantita(p.quantita)} × ${euro(p.prezzoCent)}',
          'carico ${euro(p.prezzoCaricoCent)}',
          if (p.codice case final c? when c.isNotEmpty) c,
          '${_percento(peso, decimali: 0)} del portafoglio',
        ].join(' · '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(euro(p.valoreCent), style: testo.titleSmall?.copyWith(fontFeatures: _cifre)),
          Text(
            '${_conSegno(guadagno)}${p.rendimento == null ? '' : ' (${_percento(p.rendimento!, segno: true)})'}',
            style: testo.bodySmall?.copyWith(color: coloreGuadagno, fontFeatures: _cifre),
          ),
        ],
      ),
    );
  }
}

Color _coloreTipo(ColoriApp colori, TipoStrumento t) => colori.accenti[t.index % colori.accenti.length];

class _PallinoTipo extends StatelessWidget {
  const _PallinoTipo(this.tipo);
  final TipoStrumento tipo;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final testo = Theme.of(context).textTheme;
    return Tooltip(
      message: tipo.nome,
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _coloreTipo(colori, tipo).withValues(alpha: 0.25),
          shape: BoxShape.circle,
        ),
        child: Text(switch (tipo) {
          TipoStrumento.etf => 'ETF',
          TipoStrumento.azione => 'AZ',
          TipoStrumento.fondo => 'FND',
          TipoStrumento.obbligazione => 'OBB',
          TipoStrumento.titoloStato => 'BTP',
          TipoStrumento.cripto => '₿',
          TipoStrumento.altro => '…',
        }, style: testo.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// Barra con i tipi di strumento, il peso sul patrimonio e il bollo.
class _Composizione extends StatelessWidget {
  const _Composizione({required this.quadro});
  final QuadroInvestimenti quadro;

  @override
  Widget build(BuildContext context) {
    final p = quadro.portafoglio;
    final tipi = p.perTipo();
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final grande = p.piuGrande;
    final peso = quadro.pesoSulPatrimonio;
    return _Sezione(
      titolo: 'Com\'è composto',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (p.valoreCent > 0)
            Semantics(
              label:
                  'Composizione per tipo: ${tipi.map((t) => '${t.tipo.nome} ${_percento(t.quota)}').join(', ')}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 14,
                  child: Row(
                    children: [
                      for (final t in tipi)
                        if (t.valoreCent > 0)
                          Expanded(
                            flex: t.valoreCent,
                            child: Container(
                              color: _coloreTipo(colori, t.tipo),
                              margin: const EdgeInsets.only(right: 2),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final t in tipi)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: _coloreTipo(colori, t.tipo), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${t.tipo.nome} · ${_percento(t.quota)} · ${euro(t.valoreCent)}',
                      style: testo.bodySmall,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (p.concentrato && grande != null)
            _Nota(
              Icons.pie_chart_outline,
              'La posizione più grande, ${grande.$1.nome}, è il ${_percento(grande.$2, decimali: 0)} del portafoglio.',
            ),
          if (peso != null)
            _Nota(
              Icons.account_balance_wallet_outlined,
              'Il portafoglio è il ${_percento(peso)} del tuo patrimonio netto (${euro(quadro.patrimonioCent)}).',
            ),
          _Nota(
            Icons.receipt_outlined,
            'Imposta di bollo sul deposito titoli: circa ${euro(p.bolloAnnuoCent)} l\'anno (0,20% del valore).',
          ),
        ],
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.icona, this.testo);
  final IconData icona;
  final String testo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icona, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(child: Text(testo, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );
}

class _Sezione extends StatelessWidget {
  const _Sezione({required this.titolo, required this.child, this.nota});
  final String titolo;
  final Widget child;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(titolo, style: testo.titleMedium)),
            const SizedBox(height: 10),
            child,
            if (nota != null) ...[const SizedBox(height: 8), Text(nota!, style: testo.bodySmall)],
          ],
        ),
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.titolo, required this.valore, this.nota, this.colore});
  final String titolo;
  final String valore;
  final String? nota;
  final Color? colore;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titolo, style: testo.labelMedium?.copyWith(color: schema.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(
                valore,
                style: testo.titleMedium?.copyWith(fontFeatures: _cifre, color: colore),
              ),
              if (nota != null && nota!.isNotEmpty) Text(nota!, style: testo.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chiede i dati di una posizione nuova o da modificare; null se annullato.
Future<Posizione?> apriPosizione(BuildContext context, {Posizione? attuale, required DateTime oggi}) =>
    showDialog<Posizione>(
      context: context,
      builder: (_) => _DialogoPosizione(attuale: attuale, oggi: oggi),
    );

class _DialogoPosizione extends StatefulWidget {
  const _DialogoPosizione({this.attuale, required this.oggi});
  final Posizione? attuale;
  final DateTime oggi;

  @override
  State<_DialogoPosizione> createState() => _DialogoPosizioneState();
}

class _DialogoPosizioneState extends State<_DialogoPosizione> {
  late final _nome = TextEditingController(text: widget.attuale?.nome ?? '');
  late final _codice = TextEditingController(text: widget.attuale?.codice ?? '');
  late final _quantita = TextEditingController(
    text: widget.attuale == null ? '' : _testoQuantita(widget.attuale!.quantita),
  );
  late final _carico = TextEditingController(
    text: widget.attuale == null ? '' : formattaImportoSemplice(widget.attuale!.prezzoCaricoCent),
  );
  late final _prezzo = TextEditingController(
    text: widget.attuale == null ? '' : formattaImportoSemplice(widget.attuale!.prezzoCent),
  );
  late final _cedole = TextEditingController(
    text: widget.attuale == null || widget.attuale!.cedoleCent == 0
        ? ''
        : formattaImportoSemplice(widget.attuale!.cedoleCent),
  );
  late TipoStrumento _tipo = widget.attuale?.tipo ?? TipoStrumento.etf;
  late DateTime? _acquisto = widget.attuale?.dataAcquisto;
  String? _errore;

  @override
  void dispose() {
    for (final c in [_nome, _codice, _quantita, _carico, _prezzo, _cedole]) {
      c.dispose();
    }
    super.dispose();
  }

  void _salva() {
    final nome = _nome.text.trim();
    final quantita = _numero(_quantita.text);
    final carico = _cent(_carico.text);
    final prezzo = _prezzo.text.trim().isEmpty ? carico : _cent(_prezzo.text);
    final cedole = _cedole.text.trim().isEmpty ? 0 : _cent(_cedole.text);
    final errore = nome.isEmpty
        ? 'Scrivi il nome dello strumento.'
        : quantita == null || quantita <= 0
        ? 'La quantità deve essere un numero maggiore di zero.'
        : carico == null || carico < 0
        ? 'Scrivi il prezzo medio a cui hai comprato una unità.'
        : prezzo == null || prezzo < 0
        ? 'Il prezzo di oggi non è un importo valido.'
        : cedole == null
        ? 'Le cedole non sono un importo valido.'
        : null;
    if (errore != null) {
      setState(() => _errore = errore);
      return;
    }
    final a = widget.attuale;
    final oggi = _giorno(widget.oggi);
    Navigator.pop(
      context,
      Posizione(
        id: a?.id ?? ArchivioInvestimenti.nuovoId(),
        nome: nome,
        tipo: _tipo,
        codice: _codice.text.trim().isEmpty ? null : _codice.text.trim(),
        quantita: quantita!,
        prezzoCaricoCent: carico!,
        prezzoCent: prezzo!,
        dataPrezzo: a != null && a.prezzoCent == prezzo ? a.dataPrezzo : oggi,
        dataAcquisto: _acquisto,
        cedoleCent: cedole!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final quantita = _numero(_quantita.text);
    final carico = _cent(_carico.text);
    final prezzo = _prezzo.text.trim().isEmpty ? carico : _cent(_prezzo.text);
    final anteprima = quantita != null && quantita > 0 && carico != null && prezzo != null
        ? Posizione(
            id: '',
            nome: '',
            tipo: _tipo,
            quantita: quantita,
            prezzoCaricoCent: carico,
            prezzoCent: prezzo,
          )
        : null;
    return AlertDialog(
      title: Text(widget.attuale == null ? 'Nuova posizione' : 'Modifica ${widget.attuale!.nome}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nome,
                autofocus: widget.attuale == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'es. ETF azionario mondo'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TipoStrumento>(
                      initialValue: _tipo,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: [
                        for (final t in TipoStrumento.values) DropdownMenuItem(value: t, child: Text(t.nome)),
                      ],
                      onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _codice,
                      decoration: const InputDecoration(labelText: 'ISIN o ticker (facoltativo)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quantita,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Quantità',
                        helperText: 'quote, azioni, unità',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _carico,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Prezzo medio di carico (€)',
                        helperText: 'a quanto hai comprato una unità',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _prezzo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Prezzo di oggi (€)',
                        helperText: 'vuoto = come il carico',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _cedole,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Cedole incassate (€)',
                        helperText: 'dividendi e cedole netti, facoltativo',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _acquisto == null
                          ? 'Data del primo acquisto: non indicata (serve per il rendimento annuo)'
                          : 'Primo acquisto: ${data(_acquisto!)}',
                      style: testo.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _acquisto ?? widget.oggi,
                        firstDate: DateTime(1990),
                        lastDate: widget.oggi,
                      );
                      if (d != null) setState(() => _acquisto = d);
                    },
                    child: Text(_acquisto == null ? 'Scegli' : 'Cambia'),
                  ),
                ],
              ),
              if (anteprima != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Vale ${euro(anteprima.valoreCent)}, investiti ${euro(anteprima.investitoCent)}: '
                  '${_conSegno(anteprima.guadagnoCent)}'
                  '${anteprima.impostaStimataCent > 0 ? ', imposta se vendessi ${euro(anteprima.impostaStimataCent)}' : ''}',
                  style: testo.bodyMedium,
                ),
              ],
              if (_errore != null) ...[
                const SizedBox(height: 8),
                Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}

/// Nuovi prezzi per le posizioni date; torna id -> centesimi solo per quelle cambiate.
class _DialogoPrezzi extends StatefulWidget {
  const _DialogoPrezzi({required this.posizioni});
  final List<Posizione> posizioni;

  @override
  State<_DialogoPrezzi> createState() => _DialogoPrezziState();
}

class _DialogoPrezziState extends State<_DialogoPrezzi> {
  late final Map<String, TextEditingController> _campi = {
    for (final p in widget.posizioni)
      p.id: TextEditingController(text: formattaImportoSemplice(p.prezzoCent)),
  };
  String? _errore;

  @override
  void dispose() {
    for (final c in _campi.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _salva() {
    final nuovi = <String, int>{};
    for (final p in widget.posizioni) {
      final v = _cent(_campi[p.id]!.text);
      if (v == null || v < 0) {
        setState(() => _errore = 'Il prezzo di ${p.nome} non è un importo valido.');
        return;
      }
      if (v != p.prezzoCent) nuovi[p.id] = v;
    }
    Navigator.pop(context, nuovi);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(
        widget.posizioni.length == 1 ? 'Prezzo di ${widget.posizioni.single.nome}' : 'Aggiorna i prezzi',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Il prezzo di una unità, come lo vedi oggi sulla tua banca o sul sito del fondo.',
                style: testo.bodySmall,
              ),
              for (final p in widget.posizioni)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    controller: _campi[p.id],
                    autofocus: p == widget.posizioni.first,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: '${p.nome} (€)',
                      helperText: p.dataPrezzo == null ? null : 'prezzo del ${data(p.dataPrezzo!)}',
                    ),
                  ),
                ),
              if (_errore != null) ...[
                const SizedBox(height: 8),
                Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}

/// Un acquisto in piu' sulla stessa posizione: quantita' e prezzo pagato.
class _DialogoAcquisto extends StatefulWidget {
  const _DialogoAcquisto({required this.posizione});
  final Posizione posizione;

  @override
  State<_DialogoAcquisto> createState() => _DialogoAcquistoState();
}

class _DialogoAcquistoState extends State<_DialogoAcquisto> {
  final _quantita = TextEditingController();
  late final _prezzo = TextEditingController(text: formattaImportoSemplice(widget.posizione.prezzoCent));
  String? _errore;

  @override
  void dispose() {
    _quantita.dispose();
    _prezzo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.posizione;
    final testo = Theme.of(context).textTheme;
    final q = _numero(_quantita.text);
    final prezzo = _cent(_prezzo.text);
    final valido = q != null && q > 0 && prezzo != null && prezzo >= 0;
    return AlertDialog(
      title: Text('Ho comprato altre ${p.nome}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _quantita,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantità comprata',
                helperText: 'ne hai già ${_testoQuantita(p.quantita)}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prezzo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Prezzo pagato per unità (€)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            if (valido)
              Text(
                'Spesi ${euro((q * prezzo).round())}. Nuovo prezzo medio di carico: '
                '${euro(prezzoMedioDopoAcquisto(p.quantita, p.prezzoCaricoCent, q, prezzo))} '
                'su ${_testoQuantita(p.quantita + q)} unità.',
                style: testo.bodyMedium,
              )
            else
              Text(
                'Il prezzo medio di carico si aggiorna da solo. Ricorda di segnare l\'uscita sul conto da cui hai pagato.',
                style: testo.bodySmall,
              ),
            if (_errore != null) ...[
              const SizedBox(height: 8),
              Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () => valido
              ? Navigator.pop(context, (q, prezzo))
              : setState(() => _errore = 'Scrivi quantità e prezzo.'),
          child: const Text('Registra'),
        ),
      ],
    );
  }
}

/// Una vendita: quante unita' e a che prezzo; mostra plusvalenza e imposta.
class _DialogoVendita extends StatefulWidget {
  const _DialogoVendita({required this.posizione});
  final Posizione posizione;

  @override
  State<_DialogoVendita> createState() => _DialogoVenditaState();
}

class _DialogoVenditaState extends State<_DialogoVendita> {
  late final _quantita = TextEditingController(text: _testoQuantita(widget.posizione.quantita));
  late final _prezzo = TextEditingController(text: formattaImportoSemplice(widget.posizione.prezzoCent));
  String? _errore;

  @override
  void dispose() {
    _quantita.dispose();
    _prezzo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.posizione;
    final testo = Theme.of(context).textTheme;
    final q = _numero(_quantita.text);
    final prezzo = _cent(_prezzo.text);
    final valido = q != null && q > 0 && q <= p.quantita + 1e-9 && prezzo != null && prezzo >= 0;
    final v = valido ? p.vendita(q, prezzo) : null;
    return AlertDialog(
      title: Text('Ho venduto ${p.nome}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _quantita,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantità venduta',
                helperText: 'al massimo ${_testoQuantita(p.quantita)}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prezzo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Prezzo di vendita per unità (€)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            if (v != null) ...[
              _RigaVendita('Incassi', euro(v.ricavoCent)),
              _RigaVendita(
                v.plusvalenzaCent < 0 ? 'Minusvalenza' : 'Plusvalenza',
                _conSegno(v.plusvalenzaCent),
              ),
              _RigaVendita(
                'Imposta (${_percento(p.tipo.aliquota * 100, decimali: (p.tipo.aliquota * 1000).round() % 10 == 0 ? 0 : 1)})',
                euro(v.impostaCent),
              ),
              _RigaVendita('Netto', euro(v.nettoCent), forte: true),
              const SizedBox(height: 6),
              Text(
                v.residua == null
                    ? 'La posizione viene chiusa. L\'entrata sul conto che riceve i soldi la registri tu.'
                    : 'Restano ${_testoQuantita(v.residua!.quantita)} unità. L\'entrata sul conto che riceve i soldi la registri tu.',
                style: testo.bodySmall,
              ),
              if (v.plusvalenzaCent < 0)
                Text(
                  'Una minusvalenza si può usare per compensare plusvalenze future entro quattro anni: chiedi alla tua banca.',
                  style: testo.bodySmall,
                ),
            ],
            if (_errore != null) ...[
              const SizedBox(height: 8),
              Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () => valido
              ? Navigator.pop(context, (q, prezzo))
              : setState(() => _errore = 'Controlla quantità (al massimo quella che hai) e prezzo.'),
          child: const Text('Registra'),
        ),
      ],
    );
  }
}

class _RigaVendita extends StatelessWidget {
  const _RigaVendita(this.nome, this.valore, {this.forte = false});
  final String nome;
  final String valore;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: _cifre);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(nome, style: forte ? testo.titleSmall : null)),
          Text(valore, style: forte ? cifre?.copyWith(fontWeight: FontWeight.w600) : cifre),
        ],
      ),
    );
  }
}
