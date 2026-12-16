import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/ricerca.dart';

final _giornoMese = DateFormat('d MMM', 'it_IT');

/// Periodi pronti, rispetto a oggi.
List<(String, DateTime, DateTime?)> periodiPronti(DateTime oggi) => [
  ('Questo mese', DateTime(oggi.year, oggi.month), null),
  ('Mese scorso', DateTime(oggi.year, oggi.month - 1), DateTime(oggi.year, oggi.month, 0)),
  ('Ultimi 3 mesi', DateTime(oggi.year, oggi.month - 2), null),
  ('Quest\'anno', DateTime(oggi.year), null),
  ('Anno scorso', DateTime(oggi.year - 1), DateTime(oggi.year - 1, 12, 31)),
];

String descriviPeriodo(DateTime? dal, DateTime? al, {DateTime? oggi}) {
  final adesso = oggi ?? DateTime.now();
  for (final (nome, d, a) in periodiPronti(adesso)) {
    if (dal != null &&
        DateUtils.isSameDay(dal, d) &&
        (a == null ? al == null : al != null && DateUtils.isSameDay(al, a))) {
      return nome;
    }
  }
  if (dal != null && al != null) return '${_giornoMese.format(dal)} – ${data(al)}';
  if (dal != null) return 'Dal ${data(dal)}';
  if (al != null) return 'Fino al ${data(al)}';
  return 'Sempre';
}

String descriviImporto(int? minimo, int? massimo) {
  if (minimo != null && massimo != null) return '${euro(minimo)} – ${euro(massimo)}';
  if (minimo != null) return 'Almeno ${euro(minimo)}';
  return 'Fino a ${euro(massimo ?? 0)}';
}

/// Filtri avanzati attivi, ognuno con il filtro che resta togliendolo.
List<(String, FiltroMovimenti)> filtriAttivi(
  FiltroMovimenti f, {
  required Map<String, String> conti,
  AlberoCategorie? albero,
}) => [
  if (f.dal != null || f.al != null) (descriviPeriodo(f.dal, f.al), f.copia(dal: null, al: null)),
  if (f.tipo != null) (f.tipo!.etichetta, f.copia(tipo: null)),
  if (f.minimoCent != null || f.massimoCent != null)
    (descriviImporto(f.minimoCent, f.massimoCent), f.copia(minimoCent: null, massimoCent: null)),
  if (f.accountId != null) (conti[f.accountId] ?? 'Conto', f.copia(accountId: null)),
  if (f.categoryId != null) (albero?.perId[f.categoryId]?.nome ?? 'Categoria', f.copia(categoryId: null)),
  if (f.etichetta != null) ('# ${f.etichetta}', f.copia(etichetta: null)),
  if (f.soloConScontrino) ('Con scontrino', f.copia(soloConScontrino: false)),
];

/// Pannello della ricerca avanzata: restituisce i filtri scelti.
Future<FiltroMovimenti?> apriFiltri(
  BuildContext context, {
  required FiltroMovimenti filtro,
  required List<VoceMovimento> movimenti,
  AlberoCategorie? albero,
}) {
  return showModalBottomSheet<FiltroMovimenti>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => PannelloFiltri(filtro: filtro, movimenti: movimenti, albero: albero),
  );
}

class PannelloFiltri extends StatefulWidget {
  const PannelloFiltri({super.key, required this.filtro, required this.movimenti, this.albero, this.oggi});
  final FiltroMovimenti filtro;
  final List<VoceMovimento> movimenti;
  final AlberoCategorie? albero;
  final DateTime? oggi;

  @override
  State<PannelloFiltri> createState() => _PannelloFiltriState();
}

class _PannelloFiltriState extends State<PannelloFiltri> {
  late FiltroMovimenti _f = widget.filtro;
  late final _minimo = TextEditingController(text: _testoImporto(widget.filtro.minimoCent));
  late final _massimo = TextEditingController(text: _testoImporto(widget.filtro.massimoCent));
  String? _erroreMinimo, _erroreMassimo;

  static String _testoImporto(int? cent) => cent == null
      ? ''
      : (cent / 100).toStringAsFixed(2).replaceAll('.', ',').replaceAll(RegExp(r',00$'), '');

  @override
  void dispose() {
    _minimo.dispose();
    _massimo.dispose();
    super.dispose();
  }

  /// Importo scritto, null se vuoto; segna l'errore se non e' un numero.
  int? _leggi(String testo, void Function(String?) errore) {
    if (testo.trim().isEmpty) {
      errore(null);
      return null;
    }
    try {
      final c = centesimiDigitati(testo).abs();
      errore(null);
      return c;
    } on FormatException {
      errore('Importo non valido');
      return null;
    }
  }

  void _importi() => setState(() {
    _f = _f.copia(
      minimoCent: _leggi(_minimo.text, (e) => _erroreMinimo = e),
      massimoCent: _leggi(_massimo.text, (e) => _erroreMassimo = e),
    );
  });

  Future<void> _scegliDate() async {
    final oggi = widget.oggi ?? DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(oggi.year + 1, 12, 31),
      initialDateRange: _f.dal != null && _f.al != null ? DateTimeRange(start: _f.dal!, end: _f.al!) : null,
      helpText: 'Periodo dei movimenti',
    );
    if (r != null) setState(() => _f = _f.copia(dal: r.start, al: r.end));
  }

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(
      context,
      tipo: _f.tipo == TipoCercato.entrate ? 'entrata' : 'spesa',
      attuale: _f.categoryId,
      gruppi: true,
    );
    if (c != null) setState(() => _f = _f.copia(categoryId: c.id));
  }

  Widget _titolo(String testo) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(testo, style: Theme.of(context).textTheme.titleSmall),
  );

  @override
  Widget build(BuildContext context) {
    final oggi = widget.oggi ?? DateTime.now();
    final conti = <String, String>{for (final m in widget.movimenti) m.accountId: m.conto};
    final etichette = <String, String>{
      for (final m in widget.movimenti)
        for (final e in m.etichette) e.toLowerCase(): e,
    }.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final trovati = widget.movimenti.where((m) => _f.corrisponde(m, albero: widget.albero)).length;
    final periodoPronto = _f.dal == null && _f.al == null
        ? 'Sempre'
        : periodiPronti(oggi).map((p) => p.$1).contains(descriviPeriodo(_f.dal, _f.al, oggi: oggi))
        ? descriviPeriodo(_f.dal, _f.al, oggi: oggi)
        : null;
    final categoria = _f.categoryId == null ? null : widget.albero?.nomeCompleto(_f.categoryId!);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Ricerca avanzata', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      TextButton(
                        onPressed: _f.avanzati == 0
                            ? null
                            : () => setState(() {
                                _f = _f.senzaAvanzati();
                                _minimo.clear();
                                _massimo.clear();
                                _erroreMinimo = _erroreMassimo = null;
                              }),
                        child: const Text('Azzera'),
                      ),
                    ],
                  ),
                  _titolo('Periodo'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Sempre'),
                        selected: periodoPronto == 'Sempre',
                        onSelected: (_) => setState(() => _f = _f.copia(dal: null, al: null)),
                      ),
                      for (final (nome, dal, al) in periodiPronti(oggi))
                        ChoiceChip(
                          label: Text(nome),
                          selected: periodoPronto == nome,
                          onSelected: (_) => setState(() => _f = _f.copia(dal: dal, al: al)),
                        ),
                      ChoiceChip(
                        avatar: const Icon(Icons.date_range, size: 18),
                        label: Text(
                          periodoPronto == null ? descriviPeriodo(_f.dal, _f.al) : 'Scegli le date',
                        ),
                        selected: periodoPronto == null,
                        onSelected: (_) => _scegliDate(),
                      ),
                    ],
                  ),
                  _titolo('Tipo'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Tutti'),
                        selected: _f.tipo == null,
                        onSelected: (_) => setState(() => _f = _f.copia(tipo: null)),
                      ),
                      for (final t in TipoCercato.values)
                        ChoiceChip(
                          label: Text(t.etichetta),
                          selected: _f.tipo == t,
                          onSelected: (_) => setState(() => _f = _f.copia(tipo: t)),
                        ),
                    ],
                  ),
                  _titolo('Importo'),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('importo_minimo'),
                          controller: _minimo,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Da (€)',
                            errorText: _erroreMinimo,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => _importi(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          key: const Key('importo_massimo'),
                          controller: _massimo,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'A (€)',
                            errorText: _erroreMassimo,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => _importi(),
                        ),
                      ),
                    ],
                  ),
                  if (conti.length > 1) ...[
                    _titolo('Conto'),
                    DropdownButtonFormField<String?>(
                      initialValue: conti.containsKey(_f.accountId) ? _f.accountId : null,
                      isExpanded: true,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Tutti i conti')),
                        for (final e in conti.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => _f = _f.copia(accountId: v)),
                    ),
                  ],
                  _titolo('Categoria'),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          categoria ?? 'Tutte le categorie',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_f.categoryId != null)
                        IconButton(
                          tooltip: 'Tutte le categorie',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _f = _f.copia(categoryId: null)),
                        ),
                      FilledButton.tonal(onPressed: _scegliCategoria, child: const Text('Scegli')),
                    ],
                  ),
                  if (etichette.isNotEmpty) ...[
                    _titolo('Etichetta'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in etichette)
                          ChoiceChip(
                            label: Text(e),
                            selected: _f.etichetta?.toLowerCase() == e.toLowerCase(),
                            onSelected: (on) => setState(() => _f = _f.copia(etichetta: on ? e : null)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Solo con scontrino'),
                    secondary: const Icon(Icons.receipt_outlined),
                    value: _f.soloConScontrino,
                    onChanged: (v) => setState(() => _f = _f.copia(soloConScontrino: v)),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _f),
                child: Text(
                  trovati == 1
                      ? 'Mostra 1 movimento'
                      : trovati == 0
                      ? 'Nessun movimento'
                      : 'Mostra $trovati movimenti',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
