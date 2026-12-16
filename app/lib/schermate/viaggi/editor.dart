// Viaggi: editor del viaggio e nuova spesa.
part of '../viaggi.dart';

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
  Future<void> _cambioDallaBce({bool forza = false}) async {
    final q = await Servizi.of(context).archivio.cambi.quotazione(_valuta, forza: forza);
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
        budget = centesimiDigitati(_budget.text).abs();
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
            // spazio tra i campi: l'etichetta di un campo non copre la nota di quello sopra
            spacing: 12,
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
                    onPressed: () => _cambioDallaBce(forza: true),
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

  bool _salvataggio = false;

  Future<void> _salva() async {
    if (_salvataggio) return;
    final archivio = Servizi.of(context).archivio;
    final int cent;
    try {
      cent = centesimiDigitati(_importo.text).abs();
      if (cent == 0) throw const FormatException();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    if (_conto == null) return setState(() => _errore = 'Scegli il conto');
    _salvataggio = true;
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
      cent = _importo.text.trim().isEmpty ? null : centesimiDigitati(_importo.text).abs();
    } on FormatException {
      cent = null;
    }
    return AlertDialog(
      title: const Text('Spesa del viaggio'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            // spazio tra i campi: l'etichetta di un campo non copre la nota di quello sopra
            spacing: 12,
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
                onSubmitted: (_) => _salva(),
              ),
              TextField(
                controller: _descrizione,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Per cosa', hintText: 'Es. Cena, taxi, museo'),
                onSubmitted: (_) => _salva(),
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
