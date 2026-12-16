// Scadenze: editor di una scadenza nuova o esistente.
part of '../scadenze.dart';

/// Crea o modifica una scadenza. Restituisce true se e' stata salvata o eliminata.
/// Con [unaTantum] parte da una spesa prevista una volta sola (vacanza, regali).
Future<bool> apriEditorScadenza(
  BuildContext context, {
  Scadenza? esistente,
  RicorrenzaProposta? proposta,
  bool unaTantum = false,
}) async {
  final stretto = MediaQuery.sizeOf(context).width < 600;
  final editor = _Editor(esistente: esistente, proposta: proposta, unaTantum: unaTantum);
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => stretto
        ? Dialog.fullscreen(child: editor)
        : Dialog(child: SizedBox(width: 560, height: 760, child: editor)),
  );
  return esito ?? false;
}

class _Editor extends StatefulWidget {
  const _Editor({this.esistente, this.proposta, this.unaTantum = false});
  final Scadenza? esistente;
  final RicorrenzaProposta? proposta;
  final bool unaTantum;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> with Ascolti {
  late final Scadenza? e = widget.esistente;
  late final RicorrenzaProposta? p = widget.proposta;
  late final _nome = TextEditingController(text: e?.nome ?? p?.nome ?? '');
  late final _importo = TextEditingController(
    text: (e?.importoCent ?? p?.importoCent) == null
        ? ''
        : formattaEuro((e?.importoCent ?? p!.importoCent).abs(), simbolo: '').trim(),
  );
  late final _testo = TextEditingController(text: e?.testo ?? p?.testo ?? '');
  late final _note = TextEditingController(text: e?.note ?? '');

  /// Voce del catalogo: scelta, riconosciuta dal fornitore o dalla categoria.
  late VoceSettore? _voce = e != null
      ? voceDaCategoria(e!.chiaveCategoria)
      : p == null || p!.categoryId != null
      ? null
      : riconosciFornitore('${p!.testo} ${p!.nome}', importoCent: p!.importoCent)?.voce;
  late String _tipo = e?.tipo ?? _voce?.tipo ?? 'altro';
  late bool _entrata = e?.entrata ?? p?.entrata ?? false;
  late bool _stimato = e?.importoStimato ?? ((p?.importoVariabile ?? false) || (_voce?.stimato ?? false));
  late Frequenza _frequenza = _base(e?.frequenza ?? p?.frequenza ?? Frequenza.mensile);
  late bool _unaVolta = e?.unaTantum ?? (p == null && widget.unaTantum);
  late DateTime _data = e?.stato.prossima ?? e?.inizio ?? p?.prossima ?? DateTime.now();
  late String? _conto = e?.accountId ?? p?.accountId;
  late String? _categoria = e?.categoryId ?? p?.categoryId ?? _idCategoria(_voce?.categoria);
  late final Set<int> _preavviso = {...(e?.giorniPreavviso ?? preavvisoPredefinito)};
  Stream<List<Conto>>? _conti;
  AlberoCategorie? _albero;
  String? _errore;

  /// Per riportare in cima il modulo quando compare un errore (sta sopra i campi).
  final _scorrimento = ScrollController();

  @override
  void dispose() {
    _scorrimento.dispose();
    super.dispose();
  }

  void _mostraErrore(String testo) {
    setState(() => _errore = testo);
    if (_scorrimento.hasClients) {
      _scorrimento.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }
  bool _salvando = false;

  /// Frequenza senza giorno/mese fissi: li prende dalla data scelta.
  static Frequenza _base(Frequenza f) => Frequenza(f.unita, intervallo: f.intervallo);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _conti ??= archivio.conti();
    // ascoltato qui e non con uno StreamBuilder: la riga della categoria sta in
    // una ListView e puo' essere ricreata, ascoltando due volte lo stesso flusso
    ascolta('categorie', archivio.categorie, (a) => _albero = a);
  }

  /// Id della categoria [chiave], o del ramo sopra se non e' ancora tra quelle
  /// sincronizzate (es. sottocategorie aggiunte di recente al catalogo).
  String? _idCategoria(String? chiave) {
    final albero = _albero;
    var k = chiave;
    while (k != null) {
      final id = idCategoria(k);
      if (albero == null || albero.perId.containsKey(id)) return id;
      final punto = k.lastIndexOf('.');
      k = punto < 0 ? null : k.substring(0, punto);
    }
    return null;
  }

  /// Chiave di sistema della categoria scelta (o del ramo da cui discende).
  String? get _chiaveCategoria {
    final albero = _albero;
    if (_categoria == null || albero == null) return null;
    for (final c in albero.percorso(_categoria!).reversed) {
      if (c.chiave != null) return c.chiave;
    }
    return null;
  }

  void _usaVoce(VoceSettore v) {
    setState(() {
      _voce = v;
      _tipo = v.tipo;
      _entrata = v.entrata;
      _stimato = v.stimato || (p?.importoVariabile ?? false) || (e?.importoStimato ?? false);
      // per una scadenza nuova la frequenza tipica; per le altre resta quella vera
      if (e == null && p == null && !_unaVolta) _frequenza = _base(v.frequenza);
      _categoria = _idCategoria(v.categoria) ?? _categoria;
      if (_nome.text.trim().isEmpty) _nome.text = v.nome;
    });
  }

  Future<void> _scegliVoce() async {
    final v = await scegliVoceSettore(context, attuale: _voce);
    if (v != null) _usaVoce(v);
  }

  Future<void> _salva(List<Conto> contiCaricati) async {
    final archivio = Servizi.of(context).archivio;
    // i conti possono non essere ancora arrivati dal database: si aspettano
    final conti = contiCaricati.isNotEmpty ? contiCaricati : await archivio.conti().first;
    if (!mounted) return;
    final int cent;
    try {
      cent = centesimiDigitati(_importo.text).abs();
    } on FormatException {
      return _mostraErrore('Importo non valido');
    }
    if (_nome.text.trim().isEmpty) return _mostraErrore('Scrivi un nome');
    final conto = conti.where((c) => c.id == _conto).firstOrNull;
    if (conto == null) {
      return _mostraErrore('Scegli il conto da cui parte (o arriva) il pagamento');
    }
    setState(() {
      _salvando = true;
      _errore = null;
    });
    // la categoria proposta puo' non esistere ancora tra quelle sincronizzate (voce di
    // terzo livello): si ripiega sul ramo piu' vicino, aspettando l'albero se non e' arrivato
    final albero = _albero ??= await archivio.categorie().first;
    if (!mounted) return;
    if (_categoria != null && !albero.perId.containsKey(_categoria)) {
      _categoria = _idCategoria(_voce?.categoria);
    }
    // una volta sola: annuale che finisce il giorno stesso
    final base = _unaVolta ? Frequenza.annuale : _frequenza;
    final frequenza = Frequenza(
      base.unita,
      intervallo: base.intervallo,
      giorno: base.unita == UnitaFrequenza.settimana ? null : _data.day,
      mese: base.unita == UnitaFrequenza.anno ? _data.month : null,
    );
    final inizio = DateTime(_data.year, _data.month, _data.day);
    final (_, collegati) = await archivio.scadenze.salva(
      id: e?.id,
      spaceId: conto.spaceId,
      tipo: (_voce ?? voceDaCategoria(_chiaveCategoria))?.tipo ?? _tipo,
      nome: _nome.text,
      importoCent: _entrata || (_chiaveCategoria?.startsWith('entrata.') ?? false) ? cent : -cent,
      importoStimato: _stimato,
      frequenza: frequenza,
      inizio: inizio,
      fine: _unaVolta ? inizio : null,
      accountId: conto.id,
      categoryId: _categoria,
      testo: _testo.text,
      note: _note.text,
      giorniPreavviso: _preavviso.toList(),
      movimentiDaCollegare: p?.movimenti ?? const [],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          collegati == 0
              ? (_unaVolta ? 'Spesa prevista salvata' : 'Scadenza salvata')
              : '${_unaVolta ? 'Spesa prevista salvata' : 'Scadenza salvata'}, '
                    'con $collegati pagamenti già presenti tra i movimenti',
        ),
      ),
    );
    Navigator.pop(context, true);
  }

  Future<void> _elimina() async {
    final archivio = Servizi.of(context).archivio;
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare "${e!.nome}"?'),
        content: const Text(
          'I movimenti già registrati restano, ma non saranno più collegati a questa scadenza.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (conferma != true) return;
    await archivio.scadenze.elimina(e!.id);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _scegliData() async {
    final scelta = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: _unaVolta ? 'Quando arriva la spesa' : 'Data della prossima scadenza',
    );
    if (scelta != null) setState(() => _data = scelta);
  }

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(context, tipo: _entrata ? 'entrata' : 'spesa', attuale: _categoria);
    if (c != null) setState(() => _categoria = c.id);
  }

  @override
  Widget build(BuildContext context) {
    final voce = _voce ?? voceDaCategoria(_chiaveCategoria);
    final settoreAttuale = voce != null
        ? settore(voce.settore)
        : settorePer(chiaveCategoria: _chiaveCategoria, tipo: _tipo, entrata: _entrata);
    // mentre scrive il nome di una scadenza nuova, propone la voce del fornitore
    final suggerita = _voce == null && e == null
        ? riconosciFornitore(_nome.text, entrata: _entrata)?.voce
        : null;
    final frequenzaScelta = frequenzeComuni.entries
        .where((x) => x.value.unita == _frequenza.unita && x.value.intervallo == _frequenza.intervallo)
        .firstOrNull
        ?.key;
    return StreamBuilder<List<Conto>>(
      stream: _conti,
      builder: (context, s) {
        final conti = s.data ?? const <Conto>[];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              _unaVolta
                  ? (e == null ? 'Nuova spesa prevista' : 'Modifica spesa prevista')
                  : (e == null ? 'Nuova scadenza' : 'Modifica scadenza'),
            ),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context, false),
            ),
            actions: [
              if (e != null)
                IconButton(tooltip: 'Elimina', onPressed: _elimina, icon: const Icon(Icons.delete_outline)),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _salvando ? null : () => _salva(conti),
                  child: const Text('Salva'),
                ),
              ),
            ],
          ),
          body: ListView(
            controller: _scorrimento,
            padding: const EdgeInsets.all(16),
            children: [
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              InkWell(
                onTap: _scegliVoce,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Settore e voce',
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Row(
                    children: [
                      Icon(iconaSettore(settoreAttuale.chiave), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          voce != null
                              ? '${settoreAttuale.nome} › ${voce.nome}'
                              : e == null && _categoria == null
                              ? 'Scegli (luce, affitto, bollo, Netflix, palestra…)'
                              : settoreAttuale.nome,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nome,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nome',
                  hintText: 'es. Affitto, Enel luce, Netflix, Bollo auto',
                ),
              ),
              if (suggerita != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: Icon(iconaSettore(suggerita.settore)),
                      label: Text('È ${suggerita.nome}? (${settore(suggerita.settore).nome})'),
                      onPressed: () => _usaVoce(suggerita),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Uscita')),
                  ButtonSegment(value: true, label: Text('Entrata')),
                ],
                selected: {_entrata},
                onSelectionChanged: (v) => setState(() {
                  _entrata = v.first;
                  // una voce di spesa non vale per un'entrata (e viceversa)
                  if (_voce != null && _voce!.entrata != _entrata) {
                    _voce = null;
                    _categoria = null;
                    _tipo = 'altro';
                  }
                }),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _importo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Importo (€)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CheckboxListTile(
                      value: _stimato,
                      onChanged: (v) => setState(() => _stimato = v ?? false),
                      title: const Text('Importo variabile'),
                      subtitle: const Text('es. bollette'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _unaVolta ? unaVoltaSola : frequenzaScelta,
                      decoration: const InputDecoration(labelText: 'Ogni quanto'),
                      items: [
                        for (final f in [unaVoltaSola, ...frequenzeComuni.keys])
                          DropdownMenuItem(value: f, child: Text(f)),
                      ],
                      onChanged: (v) => setState(() {
                        _unaVolta = v == unaVoltaSola;
                        _frequenza = frequenzeComuni[v] ?? _frequenza;
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: _scegliData,
                      child: InputDecorator(
                        decoration: InputDecoration(labelText: _unaVolta ? 'Quando' : 'Prossima scadenza'),
                        child: Text(data(_data)),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _unaVolta
                      ? 'Una volta sola: entra nel calendario, nella previsione del saldo e in quanto '
                            'mettere da parte ogni mese (Pianifica)'
                      : descriviFrequenza(
                          Frequenza(_frequenza.unita, intervallo: _frequenza.intervallo, giorno: _data.day),
                          _data,
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: conti.any((c) => c.id == _conto) ? _conto : null,
                decoration: InputDecoration(
                  labelText: 'Conto',
                  // l'errore anche sul campo: in cima al modulo puo' essere fuori vista
                  errorText: _errore != null && _conto == null ? 'Scegli il conto' : null,
                ),
                items: [
                  for (final c in conti)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text('${c.nome} · ${c.spazioCondiviso ? 'condiviso' : 'personale'}'),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _conto = v;
                  if (_errore != null && _errore!.startsWith('Scegli il conto')) _errore = null;
                }),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _scegliCategoria,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  child: Text(
                    _categoria == null || _albero == null || _albero!.nomeCompleto(_categoria!).isEmpty
                        ? 'Scegli…'
                        : _albero!.nomeCompleto(_categoria!),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _testo,
                decoration: const InputDecoration(
                  labelText: 'Come compare nei movimenti',
                  hintText: 'es. enel, netflix, nome del proprietario',
                  helperText: 'Serve a riconoscere da solo i pagamenti quando importi l\'estratto conto.',
                ),
              ),
              if (!_entrata) ...[
                const SizedBox(height: 16),
                Text('Avvisami', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in {...preavvisiComuni, ..._preavviso}.toList()..sort())
                      FilterChip(
                        label: Text(descriviPreavviso(g)),
                        selected: _preavviso.contains(g),
                        onSelected: (s) => setState(() => s ? _preavviso.add(g) : _preavviso.remove(g)),
                      ),
                  ],
                ),
                if (_preavviso.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Nessun promemoria per questa scadenza.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'es. numero contratto, scadenza disdetta',
                ),
              ),
              if (e != null && _tipo == 'bolletta') ...[
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.speed_outlined),
                    title: const Text('Letture del contatore e consumi'),
                    subtitle: const Text('Quanto consumi, prezzo per unità, confronto con l\'anno scorso'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => apriLetture(context, e!),
                  ),
                ),
              ],
              if (e != null && e!.numeroPagamenti > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    '${e!.numeroPagamenti} pagamenti collegati'
                    '${e!.stato.ultimoPagamento != null ? ', l\'ultimo il ${data(e!.stato.ultimoPagamento!)}' : ''}.',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
