import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import '../dati/viaggi.dart';
import 'dettaglio_movimento.dart';
import '../comune/fab.dart';

final _breve = DateFormat('d MMM', 'it_IT');
final _lungo = DateFormat('d MMM yyyy', 'it_IT');

DateTime _oggi() {
  final o = DateTime.now();
  return DateTime(o.year, o.month, o.day);
}

String periodoViaggio(Viaggio v) {
  final stessoAnno = v.dal.year == v.al.year;
  final dal = stessoAnno ? _breve.format(v.dal) : _lungo.format(v.dal);
  final giorni = v.giorni == 1 ? '1 giorno' : '${v.giorni} giorni';
  return v.dal == v.al ? '${_lungo.format(v.dal)} · $giorni' : '$dal – ${_lungo.format(v.al)} · $giorni';
}

(IconData, String) _stato(Viaggio v, DateTime oggi) {
  switch (v.stato(oggi)) {
    case StatoViaggio.futuro:
      final mancano = giorniTra(oggi, v.dal);
      return (Icons.flight_takeoff, mancano == 1 ? 'Domani' : 'Tra $mancano giorni');
    case StatoViaggio.inCorso:
      return (Icons.luggage_outlined, 'In corso');
    case StatoViaggio.finito:
      return (Icons.check_circle_outline, 'Finito');
  }
}

/// Elenco dei viaggi ed eventi (scheda di Pianifica).
class PaginaViaggi extends StatefulWidget {
  const PaginaViaggi({super.key});

  @override
  State<PaginaViaggi> createState() => _PaginaViaggiState();
}

class _PaginaViaggiState extends State<PaginaViaggi> {
  Stream<List<Viaggio>>? _viaggi;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _viaggi ??= Servizi.of(context).archivio.viaggi.viaggi();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: BottoneNuovo(
        heroTag: 'viaggi',
        onPressed: () async {
          final id = await apriEditorViaggio(context);
          if (id != null && context.mounted) await apriViaggio(context, id);
        },
        testo: 'Nuovo viaggio o evento',
      ),
      body: StreamBuilder<List<Viaggio>>(
        stream: _viaggi,
        builder: (context, s) {
          final viaggi = s.data;
          if (viaggi == null) return const Center(child: CircularProgressIndicator());
          if (viaggi.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Nessun viaggio o evento.\nCrea una vacanza, un matrimonio o un trasloco con il suo budget: '
                'le spese si raccolgono con un\'etichetta e vedi quanto ti resta, anche giorno per giorno.',
                textAlign: TextAlign.center,
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [for (final v in viaggi) _SchedaViaggio(v)],
          );
        },
      ),
    );
  }
}

class _SchedaViaggio extends StatefulWidget {
  const _SchedaViaggio(this.v);
  final Viaggio v;

  @override
  State<_SchedaViaggio> createState() => _SchedaViaggioState();
}

class _SchedaViaggioState extends State<_SchedaViaggio> {
  Stream<RiepilogoViaggio>? _riepilogo;
  Viaggio? _per;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _aggiorna();
  }

  @override
  void didUpdateWidget(covariant _SchedaViaggio old) {
    super.didUpdateWidget(old);
    _aggiorna();
  }

  void _aggiorna() {
    if (_per == widget.v && _riepilogo != null) return;
    _per = widget.v;
    _riepilogo = Servizi.of(context).archivio.viaggi.osservaRiepilogo(widget.v);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final testo = Theme.of(context).textTheme;
    final (icona, stato) = _stato(v, _oggi());
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => apriViaggio(context, v.id),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StreamBuilder<RiepilogoViaggio>(
            stream: _riepilogo,
            builder: (context, s) {
              final r = s.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(v.nome, style: testo.titleMedium)),
                      Icon(icona, size: 18),
                      const SizedBox(width: 4),
                      Text(stato, style: testo.labelMedium),
                    ],
                  ),
                  Text(periodoViaggio(v), style: testo.bodySmall),
                  if (r != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      v.budgetCent == null
                          ? 'Spesi ${euro(r.totaleCent)}'
                          : 'Spesi ${euro(r.totaleCent)} su ${euro(v.budgetCent!)}',
                      style: testo.bodyMedium,
                    ),
                    if (r.quotaBudget != null) ...[const SizedBox(height: 6), _Barra(r.quotaBudget!)],
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.quota);
  final double quota;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1),
        minHeight: 8,
        color: quota >= 1 ? schema.error : (quota >= 0.8 ? schema.tertiary : schema.primary),
        semanticsLabel: 'Budget usato',
        semanticsValue: '${(quota * 100).round()}%',
      ),
    );
  }
}

Future<void> apriViaggio(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DettaglioViaggio(id: id)));

/// Un viaggio: budget, cambio, spese per categoria, elenco e spese del periodo da aggiungere.
class DettaglioViaggio extends StatefulWidget {
  const DettaglioViaggio({super.key, required this.id});
  final String id;

  @override
  State<DettaglioViaggio> createState() => _DettaglioViaggioState();
}

class _DettaglioViaggioState extends State<DettaglioViaggio> {
  Stream<Viaggio?>? _viaggio;
  Viaggio? _per;
  Stream<RiepilogoViaggio>? _riepilogo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _viaggio ??= Servizi.of(context).archivio.viaggi.viaggio(widget.id);
  }

  void _collega(Viaggio v) {
    if (_per == v) return;
    _per = v;
    _riepilogo = Servizi.of(context).archivio.viaggi.osservaRiepilogo(v);
  }

  Future<void> _elimina(Viaggio v) async {
    final archivio = Servizi.of(context).archivio;
    final navigatore = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare "${v.nome}"?'),
        content: const Text('I movimenti restano, con la loro etichetta.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true) return;
    await archivio.viaggi.elimina(v.id);
    navigatore.pop();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Viaggio?>(
      stream: _viaggio,
      builder: (context, s) {
        final v = s.data;
        if (v == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: s.connectionState == ConnectionState.waiting
                  ? const CircularProgressIndicator()
                  : const Text('Questo viaggio non c\'è più.'),
            ),
          );
        }
        _collega(v);
        return Scaffold(
          appBar: AppBar(
            title: Text(v.nome),
            actions: [
              IconButton(
                tooltip: 'Modifica',
                onPressed: () => apriEditorViaggio(context, esistente: v),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Elimina',
                onPressed: () => _elimina(v),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          floatingActionButton: BottoneNuovo(
            heroTag: 'spesa-viaggio',
            onPressed: () => _nuovaSpesa(context, v),
            testo: 'Spesa',
          ),
          body: StreamBuilder<RiepilogoViaggio>(
            stream: _riepilogo,
            builder: (context, r) {
              final riepilogo = r.data;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  Text(periodoViaggio(v), style: Theme.of(context).textTheme.bodyMedium),
                  if (v.note != null) Text(v.note!, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  if (riepilogo == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    _Totali(riepilogo),
                    if (v.conValuta) _Convertitore(v),
                    if (riepilogo.perCategoria.isNotEmpty) ...[
                      _Titolo('Per categoria'),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: BarreOrdinate(
                            voci: [
                              for (final (nome, cent) in riepilogo.perCategoria)
                                VoceBarra(etichetta: nome, valoreCent: cent),
                            ],
                          ),
                        ),
                      ),
                    ],
                    _DaAggiungere(v),
                    _Titolo('Spese (${riepilogo.spese.length})'),
                    if (riepilogo.spese.isEmpty)
                      const Text(
                        'Ancora nessuna spesa. Aggiungi quelle del periodo qui sopra, metti l\'etichetta del '
                        'viaggio a un movimento o segna una spesa in contanti con il pulsante Spesa.',
                      ),
                    for (final s in riepilogo.spese) _RigaSpesa(v, s),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _Titolo extends StatelessWidget {
  const _Titolo(this.testo);
  final String testo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
    child: Text(testo, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Totali extends StatelessWidget {
  const _Totali(this.r);
  final RiepilogoViaggio r;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final v = r.viaggio;
    final restante = r.restanteCent;
    final alGiorno = r.alGiornoCent;
    final media = r.mediaGiornoCent;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Spesi', style: testo.labelLarge),
            Text(euro(r.totaleCent), style: testo.headlineSmall),
            if (v.conValuta)
              Text('circa ${formattaValuta(v.inValuta(r.totaleCent), v.valuta!)}', style: testo.bodySmall),
            if (r.quotaBudget != null) ...[
              const SizedBox(height: 8),
              _Barra(r.quotaBudget!),
              const SizedBox(height: 6),
              Text(
                restante! >= 0
                    ? 'Budget ${euro(v.budgetCent!)}: restano ${euro(restante)}'
                    : 'Budget ${euro(v.budgetCent!)}: superato di ${euro(-restante)}',
                style: testo.bodyMedium,
              ),
            ],
            if (alGiorno != null)
              Text(
                alGiorno == 0
                    ? 'Il budget è finito: ogni spesa ora è in più.'
                    : 'Puoi spendere circa ${euro(alGiorno)} al giorno fino alla fine.',
                style: testo.bodyMedium,
              ),
            if (media != null && r.totaleCent > 0)
              Text('In media ${euro(media)} al giorno.', style: testo.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Quanto fa in euro (e viceversa) col cambio del viaggio.
class _Convertitore extends StatefulWidget {
  const _Convertitore(this.v);
  final Viaggio v;

  @override
  State<_Convertitore> createState() => _ConvertitoreState();
}

class _ConvertitoreState extends State<_Convertitore> {
  final _campo = TextEditingController();
  bool _daValuta = true;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final testo = Theme.of(context).textTheme;
    int? cent;
    try {
      cent = _campo.text.trim().isEmpty ? null : centesimiDaTesto(_campo.text).abs();
    } on FormatException {
      cent = null;
    }
    final risultato = cent == null
        ? ''
        : _daValuta
        ? '= ${euro(v.inEuro(cent))}'
        : '= ${formattaValuta(v.inValuta(cent), v.valuta!)}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cambio: 1 € = ${testoCambio(v.cambio!)} ${v.valuta}', style: testo.labelLarge),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _campo,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Importo', suffixText: _daValuta ? v.valuta : '€'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  tooltip: 'Inverti',
                  onPressed: () => setState(() => _daValuta = !_daValuta),
                  icon: const Icon(Icons.swap_horiz),
                ),
                Expanded(child: Text(risultato, style: testo.titleMedium)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DaAggiungere extends StatefulWidget {
  const _DaAggiungere(this.v);
  final Viaggio v;

  @override
  State<_DaAggiungere> createState() => _DaAggiungereState();
}

class _DaAggiungereState extends State<_DaAggiungere> {
  Stream<List<MovimentoDaAggiungere>>? _stream;
  Viaggio? _per;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _collega();
  }

  @override
  void didUpdateWidget(covariant _DaAggiungere old) {
    super.didUpdateWidget(old);
    _collega();
  }

  void _collega() {
    if (_per == widget.v && _stream != null) return;
    _per = widget.v;
    _stream = Servizi.of(context).archivio.viaggi.daAggiungere(widget.v);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final testo = Theme.of(context).textTheme;
    final archivio = Servizi.of(context).archivio;
    return StreamBuilder<List<MovimentoDaAggiungere>>(
      stream: _stream,
      builder: (context, s) {
        final m = s.data ?? const [];
        if (m.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _Titolo('Spese del periodo da aggiungere (${m.length})')),
                TextButton(
                  onPressed: () async {
                    for (final x in m) {
                      await archivio.viaggi.aggiungiMovimento(v, transactionId: x.id, spaceId: x.spaceId);
                    }
                  },
                  child: const Text('Aggiungi tutte'),
                ),
              ],
            ),
            Card(
              child: Column(
                children: [
                  for (final x in m.take(20))
                    ListTile(
                      dense: true,
                      title: Text(x.descrizione.isEmpty ? '(senza descrizione)' : x.descrizione),
                      subtitle: Text(data(x.data)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(euro(x.importoCent), style: testo.bodyMedium),
                          IconButton(
                            tooltip: 'Aggiungi al viaggio',
                            onPressed: () =>
                                archivio.viaggi.aggiungiMovimento(v, transactionId: x.id, spaceId: x.spaceId),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RigaSpesa extends StatelessWidget {
  const _RigaSpesa(this.v, this.s);
  final Viaggio v;
  final SpesaViaggio s;

  Future<void> _apri(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final m = await archivio.movimento(s.transactionId);
    final albero = await archivio.categorie().first;
    if (m == null || !context.mounted) return;
    await apriMovimento(context, m, albero);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(s.descrizione.isEmpty ? '(senza descrizione)' : s.descrizione),
      subtitle: Text([data(s.data), s.categoria ?? 'Da categorizzare', ?s.conto].join(' · ')),
      onTap: () => _apri(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(euro(s.importoCent), style: testo.titleSmall),
          PopupMenuButton<String>(
            tooltip: 'Azioni',
            onSelected: (_) => Servizi.of(context).archivio.viaggi.togliMovimento(v, s.transactionId),
            itemBuilder: (_) => const [PopupMenuItem(value: 'togli', child: Text('Togli dal viaggio'))],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Editor del viaggio
// ---------------------------------------------------------------------------

/// Nuovo viaggio (restituisce l'id) o modifica di uno esistente.
Future<String?> apriEditorViaggio(BuildContext context, {Viaggio? esistente}) => showDialog<String>(
  context: context,
  builder: (_) => _EditorViaggio(esistente: esistente),
);

class _EditorViaggio extends StatefulWidget {
  const _EditorViaggio({this.esistente});
  final Viaggio? esistente;

  @override
  State<_EditorViaggio> createState() => _EditorViaggioState();
}

class _EditorViaggioState extends State<_EditorViaggio> {
  late final Viaggio? e = widget.esistente;
  late final _nome = TextEditingController(text: e?.nome ?? '');
  late final _budget = TextEditingController(
    text: e?.budgetCent == null ? '' : formattaEuro(e!.budgetCent!, simbolo: '').trim(),
  );
  late final _cambio = TextEditingController(text: e?.cambio == null ? '' : testoCambio(e!.cambio!));
  late final _note = TextEditingController(text: e?.note ?? '');
  late DateTimeRange _periodo = DateTimeRange(start: e?.dal ?? _oggi(), end: e?.al ?? piuGiorni(_oggi(), 6));
  late String _valuta = e?.valuta ?? 'EUR';
  List<Spazio> _spazi = const [];
  String? _spazio;
  String? _errore;

  /// Giorno della quotazione BCE da cui viene il cambio scritto (null se a mano).
  DateTime? _cambioBce;

  /// Riempie il cambio con la quotazione BCE piu' recente della valuta scelta.
  Future<void> _cambioDallaBce() async {
    final q = await Servizi.of(context).archivio.cambi.quotazione(_valuta);
    if (!mounted) return;
    setState(() {
      if (q == null) {
        _errore = 'Cambio BCE non disponibile: controlla la connessione o scrivilo a mano';
        return;
      }
      _cambio.text = testoCambio(q.$1);
      _cambioBce = q.$2;
      _errore = null;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_spazi.isNotEmpty) return;
    unawaited(
      Servizi.of(context).archivio.spazi().first.then((s) {
        if (!mounted) return;
        setState(() {
          _spazi = s;
          _spazio ??= e?.spaceId ?? s.where((x) => x.condiviso).firstOrNull?.id ?? s.firstOrNull?.id;
        });
      }),
    );
  }

  Future<void> _scegliPeriodo() async {
    final p = await showDateRangePicker(
      context: context,
      initialDateRange: _periodo,
      firstDate: DateTime(2000),
      lastDate: DateTime(_oggi().year + 5),
      helpText: 'Date del viaggio o dell\'evento',
    );
    if (p != null) setState(() => _periodo = p);
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    if (_nome.text.trim().isEmpty) return setState(() => _errore = 'Scrivi il nome');
    int? budget;
    if (_budget.text.trim().isNotEmpty) {
      try {
        budget = centesimiDaTesto(_budget.text).abs();
        if (budget == 0) budget = null;
      } on FormatException {
        return setState(() => _errore = 'Budget non valido');
      }
    }
    double? cambio;
    if (_valuta != 'EUR') {
      cambio = double.tryParse(_cambio.text.trim().replaceAll(',', '.'));
      if (cambio == null || cambio <= 0) {
        return setState(() => _errore = 'Scrivi il cambio: quante $_valuta vale 1 euro');
      }
    }
    if (_spazio == null) return setState(() => _errore = 'Nessuno spazio disponibile');
    final String id;
    if (e == null) {
      id = await archivio.viaggi.crea(
        spaceId: _spazio!,
        nome: _nome.text,
        dal: _periodo.start,
        al: _periodo.end,
        budgetCent: budget,
        valuta: _valuta,
        cambio: cambio,
        note: _note.text,
      );
    } else {
      id = e!.id;
      await archivio.viaggi.modifica(
        e!,
        nome: _nome.text,
        dal: _periodo.start,
        al: _periodo.end,
        budgetCent: budget,
        valuta: _valuta,
        cambio: cambio,
        note: _note.text,
      );
    }
    if (mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final p = _periodo;
    return AlertDialog(
      title: Text(e == null ? 'Nuovo viaggio o evento' : 'Modifica'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              TextField(
                controller: _nome,
                autofocus: e == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'Es. Vacanza a Lisbona'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.date_range_outlined),
                title: const Text('Date'),
                subtitle: Text(
                  p.start == p.end
                      ? _lungo.format(p.start)
                      : '${_lungo.format(p.start)} – ${_lungo.format(p.end)} (${giorniTra(p.start, p.end) + 1} giorni)',
                ),
                onTap: _scegliPeriodo,
              ),
              TextField(
                controller: _budget,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Budget (€)', helperText: 'Facoltativo'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _valuta,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Valuta del posto'),
                items: [
                  const DropdownMenuItem(value: 'EUR', child: Text('Euro')),
                  for (final v in valuteViaggio.entries)
                    DropdownMenuItem(value: v.key, child: Text('${v.value} (${v.key})')),
                ],
                onChanged: (v) {
                  setState(() {
                    _valuta = v ?? 'EUR';
                    _cambioBce = null;
                  });
                  // il cambio di oggi della BCE, se non ne e' gia' scritto uno
                  if (_valuta != 'EUR' && _cambio.text.trim().isEmpty) _cambioDallaBce();
                },
              ),
              if (_valuta != 'EUR') ...[
                TextField(
                  controller: _cambio,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Cambio: 1 € = ? $_valuta',
                    helperText: _cambioBce == null
                        ? 'Lo trovi nell\'app della banca; puoi cambiarlo quando vuoi'
                        : 'Cambio BCE del ${_cambioBce!.day}/${_cambioBce!.month}; puoi cambiarlo quando vuoi',
                  ),
                  onChanged: (_) => setState(() => _cambioBce = null),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _cambioDallaBce,
                    icon: const Icon(Icons.currency_exchange, size: 18),
                    label: const Text('Usa il cambio BCE di oggi'),
                  ),
                ),
              ],
              if (_spazi.length > 1 && e == null)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _spazio,
                  decoration: const InputDecoration(labelText: 'Spazio'),
                  items: [for (final s in _spazi) DropdownMenuItem(value: s.id, child: Text(s.nome))],
                  onChanged: (v) => setState(() => _spazio = v),
                ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'Note'),
              ),
              const SizedBox(height: 12),
              Text(
                'Le spese del viaggio sono i movimenti con l\'etichetta "${_nome.text.trim().isEmpty ? 'nome del viaggio' : _nome.text.trim()}".',
                style: testo.bodySmall,
              ),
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

// ---------------------------------------------------------------------------
// Spesa fatta in viaggio
// ---------------------------------------------------------------------------

Future<void> _nuovaSpesa(BuildContext context, Viaggio v) =>
    showDialog<void>(context: context, builder: (_) => _NuovaSpesa(v));

class _NuovaSpesa extends StatefulWidget {
  const _NuovaSpesa(this.v);
  final Viaggio v;

  @override
  State<_NuovaSpesa> createState() => _NuovaSpesaState();
}

class _NuovaSpesaState extends State<_NuovaSpesa> {
  final _importo = TextEditingController();
  final _descrizione = TextEditingController();
  late bool _inValuta = widget.v.conValuta;
  late DateTime _data = () {
    final o = _oggi();
    if (o.isBefore(widget.v.dal)) return widget.v.dal;
    if (o.isAfter(widget.v.al)) return widget.v.al;
    return o;
  }();
  List<Conto> _conti = const [];
  String? _conto;
  String? _errore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_conti.isNotEmpty) return;
    unawaited(
      Servizi.of(context).archivio.conti().first.then((c) {
        if (!mounted) return;
        final usabili = [
          for (final x in c)
            if (x.tipo != 'investimenti' && x.tipo != 'prestito') x,
        ];
        setState(() {
          _conti = usabili;
          _conto ??=
              usabili.where((x) => x.tipo == 'contanti').firstOrNull?.id ??
              usabili.where((x) => x.spaceId == widget.v.spaceId).firstOrNull?.id ??
              usabili.firstOrNull?.id;
        });
      }),
    );
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    final int cent;
    try {
      cent = centesimiDaTesto(_importo.text).abs();
      if (cent == 0) throw const FormatException();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    if (_conto == null) return setState(() => _errore = 'Scegli il conto');
    await archivio.viaggi.nuovaSpesa(
      widget.v,
      accountId: _conto!,
      importoCent: cent,
      inValuta: _inValuta,
      data: _data,
      descrizione: _descrizione.text.trim().isEmpty ? widget.v.nome : _descrizione.text.trim(),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    int? cent;
    try {
      cent = _importo.text.trim().isEmpty ? null : centesimiDaTesto(_importo.text).abs();
    } on FormatException {
      cent = null;
    }
    return AlertDialog(
      title: const Text('Spesa del viaggio'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              if (v.conValuta)
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: true, label: Text(v.valuta!)),
                    const ButtonSegment(value: false, label: Text('€')),
                  ],
                  selected: {_inValuta},
                  onSelectionChanged: (x) => setState(() => _inValuta = x.first),
                ),
              TextField(
                controller: _importo,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Importo (${_inValuta && v.conValuta ? v.valuta : '€'})',
                  helperText: _inValuta && v.conValuta && cent != null
                      ? 'Circa ${euro(v.inEuro(cent))}'
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _descrizione,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Per cosa', hintText: 'Es. Cena, taxi, museo'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Data'),
                subtitle: Text(data(_data)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _data,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(_oggi().year + 5),
                  );
                  if (d != null) setState(() => _data = d);
                },
              ),
              if (_conti.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: _conto,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Pagato con'),
                  items: [for (final c in _conti) DropdownMenuItem(value: c.id, child: Text(c.nome))],
                  onChanged: (x) => setState(() => _conto = x),
                ),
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

/// Viaggi ed eventi come pagina a se' (dalle scorciatoie del cruscotto).
Future<void> apriViaggi(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Viaggi ed eventi')),
      body: const PaginaViaggi(),
    ),
  ),
);
