import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/piani.dart';
import '../dati/servizi.dart';
import 'accantonamenti.dart';
import 'piano_risparmio.dart';
import 'scadenze.dart';
import 'viaggi.dart';
import '../comune/fab.dart';
import '../comune/schede.dart';

final _meseAnno = DateFormat('MMMM yyyy', 'it_IT');
String _maiuscola(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Area "Pianifica": scadenze, piano di risparmio del mese, budget del mese
/// per categoria, obiettivi di risparmio, quanto mettere da parte per le spese
/// annuali e quelle previste, viaggi ed eventi.
class Piani extends StatelessWidget {
  const Piani({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: _Barra(),
        body: TabBarView(
          children: [
            Scadenze(incorporata: true),
            PianoRisparmioVista(),
            _Budget(),
            _Obiettivi(),
            DaMettereDaParte(),
            PaginaViaggi(),
          ],
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget implements PreferredSizeWidget {
  const _Barra();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Pianifica'),
      bottom: const BarraSchede(
        schede: [
          Tab(text: 'Scadenze'),
          Tab(text: 'Piano di risparmio'),
          Tab(text: 'Budget del mese'),
          Tab(text: 'Obiettivi di risparmio'),
          Tab(text: 'Da mettere da parte'),
          Tab(text: 'Viaggi ed eventi'),
        ],
      ),
    );
  }
}

/// Stato del budget mostrato con icona e parola, non solo con il colore.
(IconData, String, Color) _statoBudget(BuildContext context, StatoBudget s) {
  final schema = Theme.of(context).colorScheme;
  return switch (s) {
    StatoBudget.ok => (Icons.check_circle_outline, 'In linea', schema.primary),
    StatoBudget.attenzione => (Icons.warning_amber_rounded, 'Attenzione', schema.tertiary),
    StatoBudget.superato => (Icons.error_outline, 'Superato', schema.error),
  };
}

class _Barretta extends StatelessWidget {
  const _Barretta(this.quota, this.colore);
  final double quota;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1).toDouble(),
        minHeight: 8,
        color: colore,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        semanticsLabel: 'Quota usata',
      ),
    );
  }
}

Future<int?> _chiediImporto(
  BuildContext context, {
  required String titolo,
  String? spiegazione,
  int? iniziale,
  String conferma = 'Salva',
  bool eliminabile = false,
  ValueNotifier<bool>? riporto,
}) async {
  final testo = TextEditingController(
    text: iniziale == null ? '' : formattaEuro(iniziale, simbolo: '').trim(),
  );
  String? errore;
  // -1 = elimina
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: Text(titolo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (spiegazione != null)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(spiegazione)),
            TextField(
              controller: testo,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Importo (€)', errorText: errore),
            ),
            if (riporto != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Porta l\'avanzo al mese dopo'),
                subtitle: const Text(
                  'Quello che non spendi si aggiunge al limite del mese dopo; se sfori, il mese dopo hai meno.',
                ),
                value: riporto.value,
                onChanged: (v) => aggiorna(() => riporto.value = v),
              ),
          ],
        ),
        actions: [
          if (eliminabile)
            TextButton(onPressed: () => Navigator.pop(context, -1), child: const Text('Togli')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              try {
                final c = centesimiDaTesto(testo.text).abs();
                if (c == 0) throw const FormatException();
                Navigator.pop(context, c);
              } on FormatException {
                aggiorna(() => errore = 'Importo non valido');
              }
            },
            child: Text(conferma),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Budget
// ---------------------------------------------------------------------------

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

// ---------------------------------------------------------------------------
// Obiettivi
// ---------------------------------------------------------------------------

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

/// Quando si arriva all'obiettivo al ritmo degli ultimi 3 mesi.
(IconData, String, Color?) _previsione(AndamentoObiettivo a, ColorScheme schema) {
  final ritmo = a.ritmoMensileCent!;
  final quando = a.dataPrevista;
  if (ritmo <= 0 || quando == null) {
    return (
      Icons.trending_flat_rounded,
      'Negli ultimi 3 mesi non è cresciuto: a questo ritmo non ci arrivi',
      a.scadenza == null ? null : schema.tertiary,
    );
  }
  final oltre = a.mesiOltreScadenza;
  final mese = '${nomeMese(quando.month).toLowerCase()} ${quando.year}';
  return (
    Icons.insights_rounded,
    'Al ritmo degli ultimi 3 mesi (${euro(ritmo)} al mese) ci arrivi a $mese'
        '${oltre == null || oltre == 0
            ? ''
            : oltre > 0
            ? ', $oltre ${oltre == 1 ? 'mese' : 'mesi'} dopo la data'
            : ', in anticipo'}',
    oltre != null && oltre > 0 ? schema.tertiary : null,
  );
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
