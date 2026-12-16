// Viaggi: dettaglio di un viaggio (totali, convertitore, spese da aggiungere).
part of '../viaggi.dart';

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
              AzioniPagina(
                principali: [
                  AzionePagina('Modifica', Icons.edit_outlined, () => apriEditorViaggio(context, esistente: v)),
                ],
                altre: [AzionePagina('Elimina il viaggio', Icons.delete_outline, () => _elimina(v), pericolosa: true)],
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
                      const StatoVuoto(
                        icona: Icons.receipt_long_outlined,
                        testo: 'Ancora nessuna spesa',
                        spiegazione: 'Aggiungi quelle del periodo qui sopra, metti l\'etichetta del viaggio a un '
                            'movimento o segna una spesa in contanti con il pulsante Spesa.',
                        compatto: true,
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
      cent = _campo.text.trim().isEmpty ? null : centesimiDigitati(_campo.text).abs();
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
