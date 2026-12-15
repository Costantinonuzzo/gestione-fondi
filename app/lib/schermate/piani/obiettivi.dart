// Pianifica: obiettivi di risparmio, versamenti e assegnazioni.
part of '../piani.dart';

class _Obiettivi extends StatefulWidget {
  const _Obiettivi();

  @override
  State<_Obiettivi> createState() => _ObiettiviState();
}

class _ObiettiviState extends State<_Obiettivi> {
  StreamSubscription<List<Obiettivo>>? _ascolto;
  List<Obiettivo>? _elenco;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ascolto ??= Servizi.of(context).archivio.piani.obiettivi().listen((o) {
      if (mounted) setState(() => _elenco = o);
    });
  }

  @override
  void dispose() {
    _ascolto?.cancel();
    super.dispose();
  }

  Future<void> _versa(Obiettivo o, {bool preleva = false}) async {
    final importo = await _chiediImporto(
      context,
      titolo: preleva ? 'Preleva da "${o.nome}"' : 'Metti da parte per "${o.nome}"',
      conferma: preleva ? 'Preleva' : 'Versa',
    );
    if (importo == null || importo <= 0 || !mounted) return;
    await Servizi.of(context).archivio.piani
        .versa(goalId: o.id, spaceId: o.spaceId, importoCent: preleva ? -importo : importo);
  }

  @override
  Widget build(BuildContext context) {
    final elenco = _elenco;
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        floatingActionButton: nascosto
            ? null
            : BottoneNuovo(
                heroTag: 'obiettivi',
                onPressed: () => apriEditorObiettivo(context),
                testo: 'Nuovo obiettivo',
              ),
        body: elenco == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (elenco.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nessun obiettivo ancora.\nUn viaggio, il fondo emergenze, una macchina nuova: '
                        'scegli quanto e per quando, e l\'app ti dice quanto mettere da parte ogni mese.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final o in elenco)
                    _SchedaObiettivo(
                      o,
                      onVersa: () => _versa(o),
                      onPreleva: () => _versa(o, preleva: true),
                      onModifica: () => apriEditorObiettivo(context, esistente: o),
                    ),
                ],
              ),
      ),
    );
  }
}

class _SchedaObiettivo extends StatelessWidget {
  const _SchedaObiettivo(this.o, {required this.onVersa, required this.onPreleva, required this.onModifica});
  final Obiettivo o;
  final VoidCallback onVersa;
  final VoidCallback onPreleva;
  final VoidCallback onModifica;

  @override
  Widget build(BuildContext context) {
    final a = o.andamento;
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final dettagli = <(IconData, String, Color?)>[
      if (a.raggiunto)
        (Icons.emoji_events_outlined, 'Obiettivo raggiunto', schema.primary)
      else if (o.scadenza != null) ...[
        (
          Icons.event_outlined,
          a.scaduto
              ? 'La data (${data(o.scadenza!)}) è passata: mancano ${euro(a.mancanteCent)}'
              : 'Entro il ${data(o.scadenza!)}: metti da parte ${euro(a.alMeseCent!)} al mese',
          a.scaduto ? schema.error : null,
        ),
        if (a.inRitardo && !a.scaduto)
          (Icons.warning_amber_rounded, 'Sei indietro rispetto al ritmo costante', schema.tertiary),
      ] else
        (Icons.savings_outlined, 'Mancano ${euro(a.mancanteCent)} · nessuna data', null),
      if (!a.raggiunto && a.ritmoMensileCent != null) _previsione(a, schema),
      if (o.conto != null) (Icons.account_balance_wallet_outlined, 'Segue il saldo di ${o.conto}', null),
      if (o.segueContoSpendibile)
        (
          Icons.info_outline,
          'È un conto di tutti i giorni: ogni spesa fa scendere anche l\'obiettivo. '
              'Meglio collegare un salvadanaio o un deposito.',
          schema.tertiary,
        ),
      if (o.perPersona.isNotEmpty)
        (
          Icons.people_outline,
          [for (final e in o.perPersona.entries) '${e.key} ${euro(e.value)}'].join(' · '),
          null,
        ),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(o.nome, style: testo.titleMedium)),
                IconButton(tooltip: 'Modifica', onPressed: onModifica, icon: const Icon(Icons.edit_outlined)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${euro(a.versatoCent)} di ${euro(a.obiettivoCent)} · ${(a.quota * 100).round()}%',
                    style: testo.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  _Barretta(a.quota, schema.primary),
                  const SizedBox(height: 8),
                  for (final (icona, t, colore) in dettagli)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(icona, size: 18, color: colore),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(t, style: testo.bodyMedium?.copyWith(color: colore)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (o.accountId == null)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: onPreleva, child: const Text('Preleva')),
                  FilledButton.tonalIcon(
                    onPressed: onVersa,
                    icon: const Icon(Icons.add),
                    label: const Text('Metti da parte'),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Crea o modifica un obiettivo di risparmio.
/// Per un obiettivo nuovo si possono proporre [nome] e [importoCent].
Future<void> apriEditorObiettivo(
  BuildContext context, {
  Obiettivo? esistente,
  String? nome,
  int? importoCent,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EditorObiettivo(esistente, nome: nome, importoCent: importoCent),
  );
}

class _EditorObiettivo extends StatefulWidget {
  const _EditorObiettivo(this.e, {this.nome, this.importoCent});
  final Obiettivo? e;
  final String? nome;
  final int? importoCent;

  @override
  State<_EditorObiettivo> createState() => _EditorObiettivoState();
}

class _EditorObiettivoState extends State<_EditorObiettivo> {
  late final _nome = TextEditingController(text: widget.e?.nome ?? widget.nome ?? '');
  late final _importo = TextEditingController(
    text: switch (widget.e?.andamento.obiettivoCent ?? widget.importoCent) {
      final cent? => formattaEuro(cent, simbolo: '').trim(),
      null => '',
    },
  );
  late DateTime? _scadenza = widget.e?.scadenza;
  late String? _spazio = widget.e?.spaceId;
  late String? _conto = widget.e?.accountId;
  Future<(List<Spazio>, List<Conto>)>? _dati;
  String? _errore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _dati ??= () async {
      return (await archivio.spazi().first, await archivio.conti().first);
    }();
  }

  Future<void> _salva() async {
    final piani = Servizi.of(context).archivio.piani;
    final int cent;
    try {
      cent = centesimiDaTesto(_importo.text).abs();
      if (cent == 0) throw const FormatException();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    if (_nome.text.trim().isEmpty) return setState(() => _errore = 'Scrivi un nome');
    // Il menu mostra già il primo spazio come scelto: lo stesso vale al salvataggio.
    final spazio = _spazio ?? (await _dati)?.$1.firstOrNull?.id;
    if (spazio == null) return setState(() => _errore = 'Scegli lo spazio');
    await piani.salvaObiettivo(
      id: widget.e?.id,
      spaceId: spazio,
      nome: _nome.text,
      importoCent: cent,
      scadenza: _scadenza,
      accountId: _conto,
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _elimina() async {
    final piani = Servizi.of(context).archivio.piani;
    final navigatore = Navigator.of(context);
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare "${widget.e!.nome}"?'),
        content: const Text('I versamenti registrati non contano più. I movimenti dei conti restano.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (conferma != true) return;
    await piani.eliminaObiettivo(widget.e!.id);
    navigatore.pop();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<Spazio>, List<Conto>)>(
      future: _dati,
      builder: (context, s) {
        final (spazi, conti) = s.data ?? (const <Spazio>[], const <Conto>[]);
        final spazio = _spazio ?? spazi.firstOrNull?.id;
        final contiSpazio = [
          for (final c in conti)
            if (c.spaceId == spazio) c,
        ];
        return AlertDialog(
          title: Text(widget.e == null ? 'Nuovo obiettivo' : 'Modifica obiettivo'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _nome,
                    decoration: const InputDecoration(
                      labelText: 'Nome',
                      hintText: 'es. Viaggio in Giappone, Fondo emergenze',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _importo,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quanto vuoi mettere da parte (€)'),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () async {
                      final oggi = DateTime.now();
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _scadenza ?? DateTime(oggi.year + 1, oggi.month, oggi.day),
                        firstDate: DateTime(oggi.year - 1),
                        lastDate: DateTime(oggi.year + 50),
                        helpText: 'Entro quando',
                      );
                      if (d != null) setState(() => _scadenza = d);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Entro quando (facoltativo)',
                        suffixIcon: _scadenza == null
                            ? null
                            : IconButton(
                                tooltip: 'Nessuna data',
                                onPressed: () => setState(() => _scadenza = null),
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                      child: Text(_scadenza == null ? 'Nessuna data' : data(_scadenza!)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: spazi.any((x) => x.id == spazio) ? spazio : null,
                    decoration: const InputDecoration(labelText: 'Spazio'),
                    items: [
                      for (final x in spazi)
                        DropdownMenuItem(
                          value: x.id,
                          child: Text('${x.nome} · ${x.condiviso ? 'condiviso' : 'personale'}'),
                        ),
                    ],
                    onChanged: widget.e != null
                        ? null
                        : (v) => setState(() {
                            _spazio = v;
                            _conto = null;
                          }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(spazio),
                    isExpanded: true,
                    initialValue: contiSpazio.any((c) => c.id == _conto) ? _conto : null,
                    decoration: const InputDecoration(
                      labelText: 'Conto dei risparmi (facoltativo)',
                      helperText: 'Se lo scegli, il progresso segue il saldo del conto (es. il salvadanaio).',
                      helperMaxLines: 2,
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Nessuno: registro io i versamenti')),
                      for (final c in contiSpazio) DropdownMenuItem(value: c.id, child: Text(c.nome)),
                    ],
                    onChanged: (v) => setState(() => _conto = v),
                  ),
                  if (_errore != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (widget.e != null) TextButton(onPressed: _elimina, child: const Text('Elimina')),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
            FilledButton(
              onPressed: () {
                _spazio ??= spazio;
                _salva();
              },
              child: const Text('Salva'),
            ),
          ],
        );
      },
    );
  }
}

/// Dove vanno le entrate di un mese normale: spese fisse, limiti, da mettere
/// da parte e quanto resta libero.
class _Assegnazione extends StatelessWidget {
  const _Assegnazione(this.a);
  final AssegnazioneSpazio a;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final m = a.mese;
    Widget riga(String nome, int cent, {bool forte = false, Color? colore}) {
      final stile = forte ? testo.titleSmall : testo.bodyMedium;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(nome, style: stile)),
            Text(
              euro(cent),
              style: stile?.copyWith(color: colore, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dove vanno le entrate di un mese normale', style: testo.titleMedium),
            const SizedBox(height: 8),
            if (!m.calcolabile)
              Text(
                'Le entrate di questo spazio non sono ancora note: servono entrate o versamenti negli ultimi mesi.',
                style: testo.bodySmall,
              )
            else ...[
              riga('Entrate di un mese normale', m.entrateCent),
              riga('Spese fisse (scadenze fuori dai limiti)', -m.fisseCent),
              riga('Limiti del budget', -m.limitiCent),
              riga('Da mettere da parte (obiettivi e viaggi)', -m.accantonamentiCent),
              const Divider(),
              riga(
                m.inEccesso ? 'Assegnato più di quanto entra' : 'Non assegnato',
                m.nonAssegnatoCent,
                forte: true,
                colore: m.inEccesso ? schema.error : null,
              ),
              const SizedBox(height: 8),
              Text(
                m.inEccesso
                    ? 'Hai assegnato ${euro(-m.nonAssegnatoCent)} più di quanto entra in un mese normale: '
                          'abbassa un limite o un accantonamento, oppure il mese finisce in rosso.'
                    : m.nonAssegnatoCent == 0
                    ? 'Ogni euro ha un posto.'
                    : 'Sono soldi liberi: puoi alzare un limite, metterli da parte o tenerli come margine '
                          'per gli imprevisti.',
                style: testo.bodySmall,
              ),
            ],
            if (a.riportoCent != 0) ...[
              const SizedBox(height: 6),
              Text(
                a.riportoCent > 0
                    ? 'Nei limiti di questo mese ci sono ${euro(a.riportoCent)} avanzati dai mesi scorsi.'
                    : 'Nei limiti di questo mese mancano ${euro(-a.riportoCent)} sforati nei mesi scorsi.',
                style: testo.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
