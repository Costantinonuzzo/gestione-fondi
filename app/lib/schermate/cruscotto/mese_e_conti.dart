// Cruscotto: riepilogo del mese, elenco dei conti e conti archiviati.
part of '../cruscotto.dart';

class _RiepilogoMese extends StatefulWidget {
  const _RiepilogoMese();

  @override
  State<_RiepilogoMese> createState() => _RiepilogoMeseState();
}

class _RiepilogoMeseState extends State<_RiepilogoMese> {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  DateTime _mese = DateTime(DateTime.now().year, DateTime.now().month);

  // ascoltati qui (non con StreamBuilder): questo riquadro sta in una ListView
  final _ascolti = <StreamSubscription<Object?>>[];
  StreamSubscription<Object?>? _ascoltoTotali, _ascoltoSpese;
  TotaliMese _totali = TotaliMese(0, 0);
  Map<String?, int> _spese = const {};
  List<(DateTime, TotaliMese)> _andamento = const [];
  AlberoCategorie? _albero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolti.isNotEmpty) return;
    final archivio = Servizi.of(context).archivio;
    _ascolti
      ..add(archivio.categorie().listen((a) => setState(() => _albero = a)))
      ..add(archivio.andamento().listen((a) => setState(() => _andamento = a)));
    _ascoltaMese();
  }

  void _ascoltaMese() {
    final archivio = Servizi.of(context).archivio;
    _ascoltoTotali?.cancel();
    _ascoltoSpese?.cancel();
    _ascoltoTotali = archivio.totaliMese(_mese).listen((t) => setState(() => _totali = t));
    _ascoltoSpese = archivio.spesePerCategoria(_mese).listen((s) => setState(() => _spese = s));
  }

  @override
  void dispose() {
    for (final a in [..._ascolti, _ascoltoTotali, _ascoltoSpese]) {
      a?.cancel();
    }
    super.dispose();
  }

  bool get _meseCorrente {
    final oggi = DateTime.now();
    return _mese.year == oggi.year && _mese.month == oggi.month;
  }

  void _vaiA(DateTime mese) {
    setState(() {
      _mese = DateTime(mese.year, mese.month);
      _totali = TotaliMese(0, 0);
      _spese = const {};
    });
    _ascoltaMese();
  }

  /// Spese del mese raggruppate per macro-categoria.
  List<VoceBarra> _perMacro(BuildContext context) {
    final albero = _albero;
    final somme = <String?, int>{};
    for (final e in _spese.entries) {
      final p = e.key == null || albero == null ? const <Categoria>[] : albero.percorso(e.key!);
      final macro = p.isEmpty ? null : p.first.id;
      somme[macro] = (somme[macro] ?? 0) + e.value;
    }
    return [
      for (final e in somme.entries)
        VoceBarra(
          etichetta: e.key == null ? 'Senza categoria' : albero!.perId[e.key]!.nome,
          valoreCent: e.value,
          icona: albero == null ? null : iconaCategoria(albero, e.key),
          coloreIcona: albero == null ? null : coloreCategoria(albero, e.key),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DettaglioCategoria(
                macroId: e.key,
                nome: e.key == null ? 'Senza categoria' : albero!.perId[e.key]!.nome,
                mese: _mese,
              ),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final titolo = _formatoMese.format(_mese);
    final t = _totali;
    final voci = _perMacro(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 0, 2),
          child: Row(
            children: [
              Expanded(
                child: Text('Il mese', style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: () => _vaiA(DateTime(_mese.year, _mese.month - 1)),
                icon: const Icon(Icons.chevron_left),
                tooltip: 'Mese precedente',
              ),
              Text('${titolo[0].toUpperCase()}${titolo.substring(1)}', style: testo.labelLarge),
              IconButton(
                onPressed: () => _vaiA(DateTime(_mese.year, _mese.month + 1)),
                icon: const Icon(Icons.chevron_right),
                tooltip: 'Mese successivo',
              ),
            ],
          ),
        ),
        // sul telefono il mese in corso e' gia' nel riquadro in alto: qui solo le categorie
        if (!schermoStretto(context) || !_meseCorrente)
          Row(
            children: [
              Expanded(child: Riquadro('Entrate', t.entrateCent, schema.primary)),
              const SizedBox(width: 8),
              Expanded(child: Riquadro('Uscite', t.usciteCent, schema.error)),
              const SizedBox(width: 8),
              Expanded(
                child: Riquadro(
                  'Risparmio',
                  t.risparmioCent,
                  t.risparmioCent >= 0 ? schema.primary : schema.error,
                ),
              ),
            ],
          ),
        if (t.accantonatoCent > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
            child: Text(
              'Messi da parte su risparmi e investimenti: ${euro(t.accantonatoCent)} '
              '(fuori dalle uscite, dentro il risparmio).',
              style: testo.bodySmall,
            ),
          ),
        const SizedBox(height: 4),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Spese per categoria', style: testo.titleMedium),
                const SizedBox(height: 8),
                if (voci.isEmpty) const Text('Nessuna spesa in questo mese.') else BarreOrdinate(voci: voci),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Entrate e uscite negli ultimi 12 mesi', style: testo.titleMedium),
                Text('Tocca un mese per vederne il dettaglio.', style: testo.bodySmall),
                const SizedBox(height: 12),
                ColonneMensili(
                  punti: [for (final (m, x) in _andamento) PuntoMese(m, x.entrateCent, x.usciteCent)],
                  onTapMese: _vaiA,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// I conti della sezione scelta, con il loro totale.
class _ElencoConti extends StatefulWidget {
  const _ElencoConti({required this.spazi});
  final List<Spazio> spazi;

  @override
  State<_ElencoConti> createState() => _ElencoContiState();
}

class _ElencoContiState extends State<_ElencoConti> {
  Stream<List<Conto>>? _conti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conti ??= Servizi.of(context).archivio.contiDellaSezione();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conto>>(
    stream: _conti,
    builder: (context, s) => s.hasData ? _elenco(context, s.data!) : const SizedBox.shrink(),
  );

  Widget _elenco(BuildContext context, List<Conto> conti) {
    final spazi = widget.spazi;
    final testo = Theme.of(context).textTheme;
    final liquidi = conti.where((c) => !tipiNonLiquidi.contains(c.tipo)).toList();
    final altri = conti.where((c) => tipiNonLiquidi.contains(c.tipo)).toList();
    final spendibili = liquidi.where((c) => contoSpendibile(c.tipo)).toList();
    final daParte = liquidi.where((c) => tipiRisparmio.contains(c.tipo)).toList();
    // beni, investimenti e prestiti non sono soldi da spendere: fuori dal totale
    final totale = liquidi.fold<int>(0, (t, c) => t + c.saldoCent);
    final gruppi = [
      ('Conti condivisi', spendibili.where((c) => c.spazioCondiviso).toList()),
      ('Conti personali', spendibili.where((c) => !c.spazioCondiviso).toList()),
      ('Messi da parte · ${euro(daParte.fold<int>(0, (t, c) => t + c.saldoCent))}', daParte),
      ('Beni, investimenti e prestiti · ${euro(altri.fold<int>(0, (t, c) => t + c.saldoCent))}', altri),
    ];
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Conti', style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Text('Totale ${euro(totale)}', style: testo.titleSmall),
            ],
          ),
        ),
        for (final (titolo, elenco) in gruppi)
          if (elenco.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Text(titolo, style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
            ),
            for (final c in elenco)
              Card(
                child: ListTile(
                  onTap: () => ArchivioSottoconti.tipi.contains(c.tipo)
                      ? apriContoDeposito(context, c.id)
                      : c.tipo == 'prestito'
                      ? apriMutuo(context, c.id)
                      : c.tipo == 'investimenti'
                      ? apriInvestimenti(context, c.id)
                      : c.tipo == 'contanti'
                      ? apriContanti(context, c.id)
                      : apriConto(context, c),
                  contentPadding: const EdgeInsets.fromLTRB(14, 4, 16, 4),
                  leading: IconaModulo(
                    iconaConto(c.tipo),
                    colore: tipiNonLiquidi.contains(c.tipo)
                        ? colori.ambra
                        : (c.spazioCondiviso ? colori.viola : colori.blu),
                  ),
                  title: Text(c.nome),
                  subtitle: Text(
                    [tipiConto[c.tipo] ?? c.tipo, if (c.istituto != null) c.istituto!].join(' · '),
                  ),
                  trailing: Text(
                    euro(c.saldoCent),
                    style: testo.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ),
          ],
        const SizedBox(height: 4),
        if (spazi.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => unawaited(aggiungiConto(context, spazi)),
              icon: const Icon(Icons.add),
              label: const Text('Aggiungi conto'),
            ),
          ),
        const _Archiviati(),
      ],
    );
  }
}

/// Conti archiviati: fuori da elenchi e totali, si riprendono toccandoli.
class _Archiviati extends StatefulWidget {
  const _Archiviati();

  @override
  State<_Archiviati> createState() => _ArchiviatiState();
}

class _ArchiviatiState extends State<_Archiviati> {
  Stream<List<Conto>>? _conti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conti ??= Servizi.of(context).archivio.contiArchiviati();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conto>>(
    stream: _conti,
    builder: (context, s) {
      final conti = s.data ?? const <Conto>[];
      if (conti.isEmpty) return const SizedBox.shrink();
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('Conti archiviati (${conti.length})'),
        children: [
          for (final c in conti)
            ListTile(
              leading: Icon(iconaConto(c.tipo)),
              title: Text(c.nome),
              subtitle: Text(c.spazioCondiviso ? 'condiviso' : 'personale'),
              onTap: () => apriConto(context, c),
            ),
        ],
      );
    },
  );
}
