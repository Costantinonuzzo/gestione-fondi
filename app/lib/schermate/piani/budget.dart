// Pianifica: budget del mese, limiti per categoria.
part of '../piani.dart';

class _Budget extends StatefulWidget {
  const _Budget();

  @override
  State<_Budget> createState() => _BudgetState();
}

class _BudgetState extends State<_Budget> {
  StreamSubscription<List<Spazio>>? _ascoltoSpazi;
  StreamSubscription<AlberoCategorie>? _ascoltoAlbero;
  StreamSubscription<BudgetMese>? _ascoltoBudget;
  List<Spazio>? _spazi;
  AlberoCategorie? _albero;
  String? _spazio;
  BudgetMese? _budget;
  Future<List<(Categoria, int)>>? _suggerimenti;
  Future<AssegnazioneSpazio>? _assegnazione;
  Future<List<(Categoria, int)>>? _senzaLimite;

  ArchivioPiani get _piani => Servizi.of(context).archivio.piani;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _ascoltoAlbero ??= archivio.categorie().listen((a) => setState(() => _albero = a));
    _ascoltoSpazi ??= archivio.spazi().listen((s) {
      setState(() => _spazi = s);
      if (_spazio == null || !s.any((x) => x.id == _spazio)) _scegliSpazio(s.firstOrNull?.id);
    });
  }

  void _scegliSpazio(String? id) {
    _ascoltoBudget?.cancel();
    setState(() {
      _spazio = id;
      _budget = null;
      _assegnazione = null;
      _senzaLimite = null;
      _suggerimenti = id == null ? null : _piani.suggerimenti(id);
    });
    if (id != null) {
      _ascoltoBudget = _piani.budget(id).listen((b) {
        if (!mounted) return;
        setState(() {
          _budget = b;
          _assegnazione = _piani.assegnazione(id, budget: b);
          _senzaLimite = _piani.senzaLimite(id);
        });
      });
    }
  }

  @override
  void dispose() {
    _ascoltoSpazi?.cancel();
    _ascoltoAlbero?.cancel();
    _ascoltoBudget?.cancel();
    super.dispose();
  }

  Future<void> _aggiungi({Categoria? categoria, int? suggerito}) async {
    final spazio = _spazio;
    if (spazio == null) return;
    final c = categoria ?? await scegliCategoria(context, tipo: 'spesa');
    if (c == null || !mounted) return;
    final riporto = ValueNotifier(false);
    final importo = await _chiediImporto(
      context,
      titolo: 'Limite al mese per ${c.nome}',
      spiegazione: suggerito == null
          ? 'Quanto vuoi spendere al massimo ogni mese in questa categoria (sottocategorie comprese)?'
          : 'Negli ultimi 3 mesi hai speso in media circa ${euro(suggerito)}.',
      iniziale: suggerito,
      riporto: riporto,
    );
    if (importo == null || importo < 0) return;
    await _piani.impostaLimite(
      spaceId: spazio,
      categoryId: c.id,
      importoCent: importo,
      riporto: riporto.value,
    );
    if (mounted) {
      setState(() {
        _suggerimenti = _piani.suggerimenti(spazio);
      });
    }
  }

  Future<void> _modifica(RigaBudget r) async {
    final riporto = ValueNotifier(r.riporto);
    final importo = await _chiediImporto(
      context,
      titolo: 'Limite al mese per ${r.nome}',
      iniziale: r.limiteBaseCent,
      eliminabile: true,
      riporto: riporto,
    );
    if (importo == null) return;
    if (importo == -1) {
      await _piani.togliLimite(r.id);
    } else {
      await _piani.impostaLimite(
        spaceId: _spazio!,
        categoryId: r.categoryId,
        importoCent: importo,
        riporto: riporto.value,
      );
    }
    if (mounted) {
      setState(() {
        _suggerimenti = _piani.suggerimenti(_spazio!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final spazi = _spazi;
    if (spazi == null) return const Center(child: CircularProgressIndicator());
    if (spazi.isEmpty) {
      return const Center(child: Text('Crea prima uno spazio e un conto dal Cruscotto.'));
    }
    final budget = _budget;
    final testo = Theme.of(context).textTheme;
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        floatingActionButton: nascosto
            ? null
            : BottoneNuovo(heroTag: 'budget', onPressed: () => _aggiungi(), testo: 'Nuovo limite'),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            if (spazi.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [for (final s in spazi) ButtonSegment(value: s.id, label: Text(s.nome))],
                  selected: {?_spazio},
                  onSelectionChanged: (v) => _scegliSpazio(v.first),
                ),
              ),
            if (budget == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              _Riepilogo(budget),
              FutureBuilder<AssegnazioneSpazio>(
                future: _assegnazione,
                builder: (context, a) => a.data == null ? const SizedBox.shrink() : _Assegnazione(a.data!),
              ),
              FutureBuilder<List<(Categoria, int)>>(
                future: _senzaLimite,
                builder: (context, s) => s.data == null || s.data!.isEmpty
                    ? const SizedBox.shrink()
                    : _SenzaLimite(
                        s.data!,
                        albero: _albero,
                        onLimite: (c, speso) => _aggiungi(categoria: c, suggerito: limiteSuggerito([speso])),
                      ),
              ),
              if (budget.righe.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Nessun limite ancora.\nDai un tetto mensile alle categorie che vuoi tenere d\'occhio '
                    '(es. spesa, ristoranti, shopping): qui vedrai quanto ti resta e se stai andando troppo veloce.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final r in budget.righe) _RigaLimite(r, albero: _albero, onTap: () => _modifica(r)),
            ],
            FutureBuilder<List<(Categoria, int)>>(
              future: _suggerimenti,
              builder: (context, s) {
                final proposte = s.data ?? const [];
                if (proposte.isEmpty) return const SizedBox.shrink();
                return Card(
                  margin: const EdgeInsets.only(top: 16),
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.auto_awesome_outlined),
                          title: Text('Limiti proposti dalle tue spese', style: testo.titleSmall),
                          subtitle: const Text('Media degli ultimi 3 mesi interi, arrotondata.'),
                        ),
                        for (final (c, limite) in proposte.take(8))
                          ListTile(
                            dense: true,
                            leading: _albero == null
                                ? null
                                : Icon(
                                    iconaCategoria(_albero!, c.id),
                                    color: coloreCategoria(_albero!, c.id),
                                  ),
                            title: Text(_albero?.nomeCompleto(c.id) ?? c.nome),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${euro(limite)} al mese'),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _aggiungi(categoria: c, suggerito: limite),
                                  child: const Text('Usa'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Riepilogo extends StatelessWidget {
  const _Riepilogo(this.budget);
  final BudgetMese budget;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final oggi = DateTime.now();
    final giorni = DateTime(budget.mese.year, budget.mese.month + 1, 0).day;
    final inCorso = oggi.year == budget.mese.year && oggi.month == budget.mese.month;
    final limite = budget.limiteCent;
    final speso = budget.spesoCent;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_maiuscola(_meseAnno.format(budget.mese))}${inCorso ? ' · giorno ${oggi.day} di $giorni' : ''}',
              style: testo.titleMedium,
            ),
            if (limite > 0) ...[
              const SizedBox(height: 12),
              Text('Speso ${euro(speso)} di ${euro(limite)}', style: testo.bodyLarge),
              const SizedBox(height: 8),
              _Barretta(speso / limite, speso > limite ? schema.error : schema.primary),
              const SizedBox(height: 8),
              Text(
                speso > limite
                    ? 'Oltre i limiti di ${euro(speso - limite)}'
                    : 'Restano ${euro(limite - speso)}'
                          '${inCorso ? ', circa ${euro(((limite - speso) / (giorni - oggi.day + 1)).floor())} al giorno' : ''}',
                style: testo.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RigaLimite extends StatelessWidget {
  const _RigaLimite(this.r, {required this.albero, required this.onTap});
  final RigaBudget r;
  final AlberoCategorie? albero;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = r.andamento;
    final (icona, etichetta, colore) = _statoBudget(context, a.stato);
    final testo = Theme.of(context).textTheme;
    final albero = this.albero;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                albero == null ? Icons.label_outline : iconaCategoria(albero, r.categoryId),
                color: albero == null ? null : coloreCategoria(albero, r.categoryId),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(r.nome, style: testo.titleSmall)),
                        Icon(icona, size: 18, color: colore),
                        const SizedBox(width: 4),
                        Text(etichetta, style: testo.labelMedium?.copyWith(color: colore)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _Barretta(
                      a.quota,
                      a.stato == StatoBudget.superato ? colore : Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        'Speso ${euro(a.spesoCent)} di ${euro(a.limiteCent)}',
                        if (a.restanteCent >= 0)
                          'restano ${euro(a.restanteCent)}'
                        else
                          'oltre di ${euro(-a.restanteCent)}',
                      ].join(' · '),
                      style: testo.bodyMedium,
                    ),
                    if (r.riporto && r.riportoCent != 0)
                      Text(
                        r.riportoCent > 0
                            ? 'Limite ${euro(r.limiteBaseCent)} + ${euro(r.riportoCent)} avanzati dai mesi scorsi'
                            : 'Limite ${euro(r.limiteBaseCent)} - ${euro(-r.riportoCent)} sforati nei mesi scorsi',
                        style: testo.bodySmall,
                      ),
                    if (a.stato != StatoBudget.superato && a.previstoCent > a.limiteCent)
                      Text(
                        'Al ritmo attuale arriverai a circa ${euro(a.previstoCent)} a fine mese',
                        style: testo.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Spese del mese in categorie senza un tetto.
class _SenzaLimite extends StatelessWidget {
  const _SenzaLimite(this.voci, {required this.albero, required this.onLimite});
  final List<(Categoria, int)> voci;
  final AlberoCategorie? albero;
  final void Function(Categoria, int) onLimite;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final totale = voci.fold(0, (t, v) => t + v.$2);
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: const Icon(Icons.rule_folder_outlined),
              title: Text('Senza limite questo mese: ${euro(totale)}', style: testo.titleSmall),
              subtitle: const Text(
                'Spese in categorie che non hanno un tetto. Un limite le tiene d\'occhio.',
              ),
            ),
            for (final (c, speso) in voci.take(6))
              ListTile(
                dense: true,
                leading: albero == null
                    ? null
                    : Icon(iconaCategoria(albero!, c.id), color: coloreCategoria(albero!, c.id)),
                title: Text(albero?.nomeCompleto(c.id) ?? c.nome),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(euro(speso)),
                    const SizedBox(width: 8),
                    TextButton(onPressed: () => onLimite(c, speso), child: const Text('Metti un limite')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
