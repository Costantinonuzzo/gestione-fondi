// Mutuo: impostazioni del piano e simulatore.
part of '../mutuo.dart';

/// Scrive o cambia il contratto del prestito [nome]. Restituisce null se
/// chiuso, (impostazioni,) con "Salva" e (null,) con "Togli il piano".
Future<(ImpostazioniMutuo?,)?> apriImpostazioniMutuo(
  BuildContext context, {
  required String nome,
  ImpostazioniMutuo? attuali,
  int debitoCent = 0,
}) => showDialog<(ImpostazioniMutuo?,)>(
  context: context,
  builder: (_) => _DialogoPiano(nome: nome, attuali: attuali, debitoCent: debitoCent),
);

class _DialogoPiano extends StatefulWidget {
  const _DialogoPiano({required this.nome, this.attuali, required this.debitoCent});
  final String nome;
  final ImpostazioniMutuo? attuali;
  final int debitoCent;

  @override
  State<_DialogoPiano> createState() => _DialogoPianoState();
}

class _DialogoPianoState extends State<_DialogoPiano> {
  late final _importo = TextEditingController(
    text: widget.attuali != null
        ? _importo_(widget.attuali!.importoCent)
        : widget.debitoCent > 0
        ? _importo_(widget.debitoCent)
        : '',
  );
  late final _tasso = TextEditingController(
    text: widget.attuali == null ? '' : widget.attuali!.tassoAnnuo.toString().replaceAll('.', ','),
  );
  late final _mesi = TextEditingController(text: widget.attuali?.mesi?.toString() ?? '');
  late final _rata = TextEditingController(
    text: widget.attuali?.rataCent == null ? '' : _importo_(widget.attuali!.rataCent!),
  );
  late final _speseIniziali = TextEditingController(
    text: (widget.attuali?.speseInizialiCent ?? 0) == 0 ? '' : _importo_(widget.attuali!.speseInizialiCent),
  );
  late final _speseRata = TextEditingController(
    text: (widget.attuali?.speseMensiliCent ?? 0) == 0 ? '' : _importo_(widget.attuali!.speseMensiliCent),
  );
  late final _penale = TextEditingController(
    text: (widget.attuali?.penalePercento ?? 0) == 0
        ? ''
        : widget.attuali!.penalePercento.toString().replaceAll('.', ','),
  );
  late bool _conDurata = widget.attuali == null || widget.attuali!.mesi != null;
  late DateTime _primaRata = widget.attuali?.primaRata ?? _primoDelProssimoMese();
  bool _altro = false;
  String? _errore;

  static String _importo_(int cent) => _testoImporto(cent);

  static DateTime _primoDelProssimoMese() {
    final oggi = DateTime.now();
    return DateTime(oggi.year, oggi.month + 1, 1);
  }

  @override
  void dispose() {
    for (final c in [_importo, _tasso, _mesi, _rata, _speseIniziali, _speseRata, _penale]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _cent(TextEditingController c, {bool obbligatorio = false}) {
    if (c.text.trim().isEmpty) return obbligatorio ? null : 0;
    try {
      return centesimiDigitati(c.text).abs();
    } on FormatException {
      return null;
    }
  }

  double? _numero(TextEditingController c, {bool obbligatorio = false}) {
    if (c.text.trim().isEmpty) return obbligatorio ? null : 0;
    return double.tryParse(c.text.trim().replaceAll(',', '.'));
  }

  /// Le impostazioni per quello che e' scritto, o il motivo per cui non vanno.
  (ImpostazioniMutuo?, String?) get _lettura {
    final importo = _cent(_importo, obbligatorio: true);
    if (importo == null || importo == 0) return (null, 'Scrivi l\'importo del prestito.');
    final tasso = _numero(_tasso, obbligatorio: true);
    if (tasso == null || tasso < 0 || tasso > 50) {
      return (null, 'Scrivi il tasso annuo (TAN), per esempio 3,2.');
    }
    int? mesi;
    int? rata;
    if (_conDurata) {
      mesi = int.tryParse(_mesi.text.trim());
      if (mesi == null || mesi <= 0 || mesi > 600) {
        return (null, 'Scrivi la durata in mesi (12 mesi = 1 anno).');
      }
      if (_rata.text.trim().isNotEmpty) {
        rata = _cent(_rata);
        if (rata == null || rata == 0) return (null, 'La rata non è un importo valido.');
        if (mesiPerEstinguere(importo, tasso, rata) == null) {
          return (
            null,
            'Con questa rata non si copre nemmeno l\'interesse del mese: controlla rata e tasso.',
          );
        }
      }
    } else {
      rata = _cent(_rata, obbligatorio: true);
      if (rata == null || rata == 0) return (null, 'Scrivi la rata del contratto.');
      if (mesiPerEstinguere(importo, tasso, rata) == null) {
        return (null, 'Con questa rata non si copre nemmeno l\'interesse del mese: controlla rata e tasso.');
      }
    }
    final speseIniziali = _cent(_speseIniziali);
    final speseRata = _cent(_speseRata);
    final penale = _numero(_penale);
    if (speseIniziali == null || speseRata == null || penale == null || penale < 0 || penale > 10) {
      return (null, 'Controlla spese e penale.');
    }
    return (
      ImpostazioniMutuo(
        importoCent: importo,
        tassoAnnuo: tasso,
        primaRata: _primaRata,
        mesi: mesi,
        rataCent: rata,
        speseInizialiCent: speseIniziali,
        speseMensiliCent: speseRata,
        penalePercento: penale,
      ),
      null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final (imp, motivo) = _lettura;
    final piano = imp?.piano();
    final taeg = piano == null ? null : imp!.taeg(piano);
    return AlertDialog(
      title: Text('Il piano di ${widget.nome}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _importo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Importo preso in prestito',
                  suffixText: '€',
                  helperText: 'Il capitale all\'inizio, non quello che resta oggi',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tasso,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Tasso annuo (TAN)',
                  suffixText: '%',
                  helperText: 'Sul contratto; per il variabile, quello di oggi',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Conosco la durata')),
                  ButtonSegment(value: false, label: Text('Conosco la rata')),
                ],
                selected: {_conDurata},
                onSelectionChanged: (s) => setState(() => _conDurata = s.first),
              ),
              const SizedBox(height: 12),
              if (_conDurata)
                TextField(
                  controller: _mesi,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Durata',
                    suffixText: 'mesi',
                    helperText: '20 anni = 240 mesi',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
              if (_conDurata) const SizedBox(height: 12),
              TextField(
                controller: _rata,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _conDurata
                      ? 'Rata del contratto (se diversa da quella calcolata)'
                      : 'Rata del contratto',
                  suffixText: '€',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('Prima rata il ${data(_primaRata)}')),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _primaRata,
                        firstDate: DateTime(1990),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setState(() => _primaRata = d);
                    },
                    child: const Text('Cambia data'),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: () => setState(() => _altro = !_altro),
                icon: Icon(_altro ? Icons.expand_less : Icons.expand_more),
                label: const Text('Spese e penale'),
              ),
              if (_altro) ...[
                TextField(
                  controller: _speseIniziali,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Spese iniziali',
                    suffixText: '€',
                    helperText: 'Istruttoria, perizia, imposta sostitutiva',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _speseRata,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Spese su ogni rata',
                    suffixText: '€',
                    helperText: 'Incasso rata, assicurazione',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _penale,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Penale di estinzione anticipata',
                    suffixText: '%',
                    helperText: 'Zero per i mutui prima casa dal 2007; al massimo 1% sui prestiti',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
              ],
              const SizedBox(height: 12),
              if (piano != null && imp != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: schema.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${euro(piano.rataCent)} al mese per ${piano.mesi} rate',
                        style: testo.titleSmall?.copyWith(fontFeatures: cifreTabellari),
                      ),
                      Text(
                        'Interessi in tutto ${euro(piano.interessiCent)}'
                        '${taeg == null ? '' : ' · TAEG ${_percento(taeg)}'}'
                        '${piano.fine == null ? '' : ' · ultima rata ${_meseAnno(piano.fine!)}'}',
                        style: testo.bodySmall,
                      ),
                    ],
                  ),
                )
              else
                Text(
                  _errore ?? motivo ?? '',
                  style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.attuali != null)
          TextButton(onPressed: () => Navigator.pop(context, (null,)), child: const Text('Togli il piano')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () {
            final (imp, motivo) = _lettura;
            if (imp == null) {
              setState(() => _errore = motivo);
              return;
            }
            Navigator.pop(context, (imp,));
          },
          child: const Text('Salva'),
        ),
      ],
    );
  }
}

/// Quanto costa un mutuo o un prestito nuovo: rata, interessi, TAEG e peso
/// sulle entrate. Restituisce la rata (in centesimi) con "Usa questa rata".
Future<int?> apriSimulatoreMutuo(BuildContext context, {required int entrateMensiliCent}) => showDialog<int>(
  context: context,
  builder: (_) => _DialogoSimulatore(entrateMensiliCent: entrateMensiliCent),
);

class _DialogoSimulatore extends StatefulWidget {
  const _DialogoSimulatore({required this.entrateMensiliCent});
  final int entrateMensiliCent;

  @override
  State<_DialogoSimulatore> createState() => _DialogoSimulatoreState();
}

class _DialogoSimulatoreState extends State<_DialogoSimulatore> {
  final _importo = TextEditingController(text: '150.000');
  final _tasso = TextEditingController(text: '3,2');
  final _spese = TextEditingController();
  int _anni = 25;

  @override
  void dispose() {
    _importo.dispose();
    _tasso.dispose();
    _spese.dispose();
    super.dispose();
  }

  (int, double, int)? get _valori {
    try {
      final importo = _importo.text.trim().isEmpty ? 0 : centesimiDigitati(_importo.text).abs();
      final tasso = double.tryParse(_tasso.text.trim().replaceAll(',', '.'));
      final spese = _spese.text.trim().isEmpty ? 0 : centesimiDigitati(_spese.text).abs();
      if (importo <= 0 || tasso == null || tasso < 0 || tasso > 50) return null;
      return (importo, tasso, spese);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final v = _valori;
    PianoAmmortamento? piano;
    double? taeg;
    if (v != null) {
      final oggi = DateTime.now();
      piano = pianoAmmortamento(
        capitaleCent: v.$1,
        tassoAnnuo: v.$2,
        mesi: _anni * 12,
        primaRata: giornoDopoMesi(oggi, 1),
      );
      taeg = taegPrestito(piano, erogazione: oggi, speseInizialiCent: v.$3);
    }
    final quota = piano == null ? null : quotaRata(piano.rataCent, widget.entrateMensiliCent);
    final sostenibile = v == null || widget.entrateMensiliCent <= 0
        ? null
        : capitaleSostenibile(widget.entrateMensiliCent, v.$2, _anni * 12);
    return AlertDialog(
      title: const Text('Un mutuo o un prestito: quanto costa?'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _importo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Importo', suffixText: '€'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tasso,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Tasso annuo (TAN)', suffixText: '%'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(child: Text('Durata')),
                  Text('$_anni anni', style: testo.bodyMedium?.copyWith(fontFeatures: cifreTabellari)),
                ],
              ),
              Slider(
                value: _anni.toDouble(),
                min: 1,
                max: 40,
                divisions: 39,
                label: '$_anni anni',
                onChanged: (x) => setState(() => _anni = x.round()),
              ),
              TextField(
                controller: _spese,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Spese iniziali (facoltative)',
                  suffixText: '€',
                  helperText: 'Istruttoria, perizia, imposta sostitutiva: alzano il TAEG',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              if (piano == null)
                Text(
                  'Scrivi importo e tasso.',
                  style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                )
              else ...[
                _Riga('Rata al mese', euro(piano.rataCent), forte: true),
                _Riga('Interessi in tutto', euro(piano.interessiCent)),
                _Riga('Restituisci in tutto', euro(piano.totaleCent + (v?.$3 ?? 0))),
                if (taeg != null) _Riga('TAEG', _percento(taeg)),
                if (quota != null) ...[
                  const Divider(height: 16),
                  Text(
                    'La rata è il ${_percento(quota, decimali: 1)} delle tue entrate di un mese normale '
                    '(${euro(widget.entrateMensiliCent)}): ${livelloRata(quota).nome.toLowerCase()}.',
                    style: testo.bodyMedium?.copyWith(
                      color: switch (livelloRata(quota)) {
                        LivelloRata.leggera => colori.positivo,
                        LivelloRata.pesante => colori.ambra,
                        LivelloRata.eccessiva => schema.error,
                      },
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (sostenibile != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Con una rata al ${quotaRataPrudente.round()}% delle entrate, a questo tasso e durata, '
                        'potresti chiedere fino a ${euro(sostenibile)}.',
                        style: testo.bodySmall,
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        FilledButton(
          onPressed: piano == null ? null : () => Navigator.pop(context, piano!.rataCent),
          child: const Text('Usa questa rata'),
        ),
      ],
    );
  }
}
