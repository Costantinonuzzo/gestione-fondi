import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/tema.dart';
import '../comune/moduli.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import 'dettaglio_movimento.dart';
import '../comune/fab.dart';

Future<void> apriGaranzie(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaGaranzie()));

DateTime _oggi() {
  final o = DateTime.now();
  return DateTime(o.year, o.month, o.day);
}

(IconData, String) _stato(Garanzia g, DateTime oggi) {
  final giorni = g.giorniAllaScadenza(oggi);
  return switch (g.stato(oggi)) {
    StatoGaranzia.scaduta => (Icons.history, 'Scaduta il ${data(g.scadenza)}'),
    StatoGaranzia.inScadenza => (
      Icons.warning_amber_outlined,
      giorni == 0
          ? 'Scade oggi'
          : giorni == 1
          ? 'Scade domani'
          : 'Scade tra $giorni giorni (${data(g.scadenza)})',
    ),
    StatoGaranzia.valida => (Icons.verified_user_outlined, 'Valida fino al ${data(g.scadenza)}'),
  };
}

/// Riquadro del cruscotto: solo quando una garanzia sta per scadere.
class RiquadroGaranzie extends StatefulWidget {
  const RiquadroGaranzie({super.key});

  @override
  State<RiquadroGaranzie> createState() => _RiquadroGaranzieState();
}

class _RiquadroGaranzieState extends State<RiquadroGaranzie> {
  Stream<List<Garanzia>>? _garanzie;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _garanzie ??= Servizi.of(context).archivio.garanzie.garanzie();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Garanzia>>(
      stream: _garanzie,
      builder: (context, s) {
        final oggi = _oggi();
        final quasi = [
          for (final g in s.data ?? const <Garanzia>[])
            if (g.stato(oggi) == StatoGaranzia.inScadenza) g,
        ];
        if (quasi.isEmpty) return const SizedBox.shrink();
        final prima = quasi.first;
        return RigaModulo(
          icona: Icons.verified_user_outlined,
          colore: ColoriApp.of(context).ambra,
          titolo: quasi.length == 1
              ? 'Una garanzia sta per scadere'
              : '${quasi.length} garanzie stanno per scadere',
          sottotitolo: '${prima.prodotto}: ${_stato(prima, oggi).$2.toLowerCase()}',
          onTap: () => apriGaranzie(context),
        );
      },
    );
  }
}

/// Garanzie dei prodotti comprati: quelle in scadenza davanti, poi le valide,
/// le scadute in fondo; sopra gli acquisti che potrebbero averne una.
class PaginaGaranzie extends StatefulWidget {
  const PaginaGaranzie({super.key});

  @override
  State<PaginaGaranzie> createState() => _PaginaGaranzieState();
}

class _PaginaGaranzieState extends State<PaginaGaranzie> {
  Stream<List<Garanzia>>? _garanzie;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _garanzie ??= Servizi.of(context).archivio.garanzie.garanzie();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Garanzie')),
      floatingActionButton: BottoneNuovo(
        heroTag: 'garanzie',
        onPressed: () => apriEditorGaranzia(context),
        testo: 'Aggiungi',
      ),
      body: StreamBuilder<List<Garanzia>>(
        stream: _garanzie,
        builder: (context, s) {
          final tutte = s.data;
          if (tutte == null) return const Center(child: CircularProgressIndicator());
          final oggi = _oggi();
          List<Garanzia> conStato(StatoGaranzia st) => [
            for (final g in tutte)
              if (g.stato(oggi) == st) g,
          ];
          final quasi = conStato(StatoGaranzia.inScadenza);
          final valide = conStato(StatoGaranzia.valida);
          final scadute = conStato(StatoGaranzia.scaduta).reversed.toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (tutte.isEmpty)
                StatoVuoto(
                  icona: Icons.verified_user_outlined,
                  testo: 'Nessuna garanzia segnata',
                  spiegazione: 'Per i prodotti nuovi il negozio risponde dei difetti per 24 mesi: segna quelli '
                      'importanti e l\'app ti avvisa un mese prima della scadenza.',
                  azione: 'Segna una garanzia',
                  onAzione: () => apriEditorGaranzia(context),
                ),
              const _Proposte(),
              if (quasi.isNotEmpty) ...[
                _Titolo('Stanno per scadere', testo),
                ElencoRaggruppato(children: [for (final g in quasi) _SchedaGaranzia(g, oggi: oggi)]),
              ],
              if (valide.isNotEmpty) ...[
                _Titolo('Valide', testo),
                ElencoRaggruppato(children: [for (final g in valide) _SchedaGaranzia(g, oggi: oggi)]),
              ],
              if (scadute.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Scadute (${scadute.length})', style: testo.titleMedium),
                  children: [
                    ElencoRaggruppato(children: [for (final g in scadute.take(50)) _SchedaGaranzia(g, oggi: oggi)]),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Titolo extends StatelessWidget {
  const _Titolo(this.testo, this.stili);
  final String testo;
  final TextTheme stili;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
    child: Text(testo, style: stili.titleMedium),
  );
}

class _Proposte extends StatefulWidget {
  const _Proposte();

  @override
  State<_Proposte> createState() => _ProposteState();
}

class _ProposteState extends State<_Proposte> {
  Stream<List<AcquistoDurevole>>? _proposte;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _proposte ??= Servizi.of(context).archivio.garanzie.proposte();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return StreamBuilder<List<AcquistoDurevole>>(
      stream: _proposte,
      builder: (context, s) {
        final p = s.data ?? const [];
        if (p.isEmpty) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.only(top: 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Acquisti che potrebbero avere una garanzia', style: testo.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Elettrodomestici, telefoni, computer, mobili degli ultimi 24 mesi.',
                  style: testo.bodySmall,
                ),
                for (final a in p.take(5))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(a.conScontrino ? Icons.receipt_long_outlined : Icons.shopping_bag_outlined),
                    title: Text(a.descrizione.isEmpty ? '(senza descrizione)' : a.descrizione),
                    subtitle: Text(
                      [
                        data(a.data),
                        euro(a.importoCent),
                        if (a.categoria != null) a.categoria!,
                        if (a.conScontrino) 'con scontrino',
                      ].join(' · '),
                    ),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Nessuna garanzia da segnare',
                          onPressed: () => Servizi.of(context).archivio.garanzie.scarta(a.transactionId),
                          icon: const Icon(Icons.close),
                        ),
                        IconButton(
                          tooltip: 'Segna la garanzia',
                          onPressed: () => apriEditorGaranzia(context, acquisto: a),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ),
                if (p.length > 5)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('E altri ${p.length - 5}.', style: testo.bodySmall),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SchedaGaranzia extends StatelessWidget {
  const _SchedaGaranzia(this.g, {required this.oggi});
  final Garanzia g;
  final DateTime oggi;

  Future<void> _apriMovimento(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final m = await archivio.movimento(g.transactionId!);
    final albero = await archivio.categorie().first;
    if (m == null || !context.mounted) return;
    await apriMovimento(context, m, albero);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final (icona, frase) = _stato(g, oggi);
    final stato = g.stato(oggi);
    // sempre dentro un elenco raggruppato: una riga dell'elenco
    return Card(
      child: InkWell(
        onTap: () => apriEditorGaranzia(context, esistente: g),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.prodotto, style: testo.titleMedium),
                    Text(
                      [if (g.negozio != null) g.negozio!, 'comprato il ${data(g.dataAcquisto)}'].join(' · '),
                      style: testo.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          icona,
                          size: 18,
                          color: stato == StatoGaranzia.inScadenza ? schema.error : schema.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(child: Text(frase, style: testo.bodyMedium)),
                      ],
                    ),
                    if (stato != StatoGaranzia.scaduta) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: g.trascorso(oggi),
                          minHeight: 6,
                          semanticsLabel: 'Tempo di garanzia passato',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Azioni',
                onSelected: (v) => switch (v) {
                  'movimento' => _apriMovimento(context),
                  'modifica' => apriEditorGaranzia(context, esistente: g),
                  _ => _elimina(context, g),
                },
                itemBuilder: (_) => [
                  if (g.transactionId != null)
                    const PopupMenuItem(value: 'movimento', child: Text('Apri il movimento e lo scontrino')),
                  const PopupMenuItem(value: 'modifica', child: Text('Modifica')),
                  const PopupMenuItem(value: 'elimina', child: Text('Elimina')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _elimina(BuildContext context, Garanzia g) async {
  final archivio = Servizi.of(context).archivio;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Eliminare questa garanzia?'),
      content: Text('${g.prodotto}, valida fino al ${data(g.scadenza)}.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
      ],
    ),
  );
  if (ok == true) await archivio.garanzie.elimina(g.id);
}

/// Nuova garanzia (anche da un movimento o da una proposta) o modifica di una esistente.
Future<bool> apriEditorGaranzia(
  BuildContext context, {
  Garanzia? esistente,
  VoceMovimento? movimento,
  AcquistoDurevole? acquisto,
}) async {
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => _EditorGaranzia(esistente: esistente, movimento: movimento, acquisto: acquisto),
  );
  return esito ?? false;
}

class _EditorGaranzia extends StatefulWidget {
  const _EditorGaranzia({this.esistente, this.movimento, this.acquisto});
  final Garanzia? esistente;
  final VoceMovimento? movimento;
  final AcquistoDurevole? acquisto;

  @override
  State<_EditorGaranzia> createState() => _EditorGaranziaState();
}

class _EditorGaranziaState extends State<_EditorGaranzia> {
  static const _durate = [12, 24, 36, 60];

  late final Garanzia? e = widget.esistente;
  late final _prodotto = TextEditingController(text: e?.prodotto ?? '');
  late final _negozio = TextEditingController(
    text: e?.negozio ?? widget.movimento?.descrizione ?? widget.acquisto?.descrizione ?? '',
  );
  late final _note = TextEditingController(text: e?.note ?? '');
  late DateTime _acquisto = e?.dataAcquisto ?? widget.movimento?.data ?? widget.acquisto?.data ?? _oggi();

  /// Mesi di durata; null = data di scadenza scelta a mano.
  late int? _mesi = () {
    final g = e;
    if (g == null) return mesiGaranziaLegale;
    return _durate.where((m) => scadenzaGaranzia(g.dataAcquisto, mesi: m) == g.scadenza).firstOrNull;
  }();
  late DateTime _scadenzaAMano = e?.scadenza ?? scadenzaGaranzia(_acquisto);
  List<Spazio> _spazi = const [];
  String? _spazio;
  String? _errore;

  String? get _transactionId => e?.transactionId ?? widget.movimento?.id ?? widget.acquisto?.transactionId;

  DateTime get _scadenza => _mesi == null ? _scadenzaAMano : scadenzaGaranzia(_acquisto, mesi: _mesi!);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_spazi.isNotEmpty) return;
    unawaited(
      Servizi.of(context).archivio.spazi().first.then((s) {
        if (!mounted) return;
        setState(() {
          _spazi = s;
          _spazio ??=
              e?.spaceId ??
              widget.movimento?.spaceId ??
              widget.acquisto?.spaceId ??
              s.where((x) => !x.condiviso).firstOrNull?.id ??
              s.firstOrNull?.id;
        });
      }),
    );
  }

  Future<void> _scegliAcquisto() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _acquisto,
      firstDate: DateTime(2000),
      lastDate: _oggi(),
      helpText: 'Data di acquisto o consegna',
    );
    if (d != null) setState(() => _acquisto = d);
  }

  Future<void> _scegliScadenza() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _scadenza.isBefore(_acquisto) ? _acquisto : _scadenza,
      firstDate: _acquisto,
      lastDate: DateTime(_acquisto.year + 20),
      helpText: 'Scadenza della garanzia',
    );
    if (d != null) {
      setState(() {
        _mesi = null;
        _scadenzaAMano = d;
      });
    }
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    if (_prodotto.text.trim().isEmpty) return setState(() => _errore = 'Scrivi che prodotto è');
    if (_spazio == null) return setState(() => _errore = 'Nessuno spazio disponibile');
    if (_scadenza.isBefore(_acquisto)) return setState(() => _errore = 'La scadenza è prima dell\'acquisto');
    if (e == null) {
      await archivio.garanzie.aggiungi(
        spaceId: _spazio!,
        prodotto: _prodotto.text,
        negozio: _negozio.text,
        dataAcquisto: _acquisto,
        scadenza: _scadenza,
        transactionId: _transactionId,
        note: _note.text,
      );
    } else {
      await archivio.garanzie.modifica(
        e!.id,
        prodotto: _prodotto.text,
        negozio: _negozio.text,
        dataAcquisto: _acquisto,
        scadenza: _scadenza,
        note: _note.text,
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(e == null ? 'Nuova garanzia' : 'Garanzia'),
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
                controller: _prodotto,
                autofocus: e == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Prodotto', hintText: 'Es. Lavatrice, telefono'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _negozio,
                decoration: const InputDecoration(labelText: 'Negozio o venditore'),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Comprato il'),
                subtitle: Text(data(_acquisto)),
                onTap: _scegliAcquisto,
              ),
              DropdownButtonFormField<int?>(
                isExpanded: true,
                initialValue: _mesi,
                decoration: const InputDecoration(labelText: 'Durata'),
                items: [
                  for (final m in _durate)
                    DropdownMenuItem(
                      value: m,
                      child: Text(m == mesiGaranziaLegale ? '24 mesi (garanzia legale)' : '$m mesi'),
                    ),
                  const DropdownMenuItem(value: null, child: Text('Scelgo la data')),
                ],
                onChanged: (v) => v == null ? _scegliScadenza() : setState(() => _mesi = v),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.verified_user_outlined),
                title: const Text('Valida fino al'),
                subtitle: Text(data(_scadenza)),
                onTap: _scegliScadenza,
              ),
              if (_spazi.length > 1 && e == null && _transactionId == null)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _spazio,
                  decoration: const InputDecoration(labelText: 'Spazio'),
                  items: [for (final s in _spazi) DropdownMenuItem(value: s.id, child: Text(s.nome))],
                  onChanged: (v) => setState(() => _spazio = v),
                ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'Note', hintText: 'Es. numero di serie'),
              ),
              if (_transactionId != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('Collegata al movimento: lo scontrino resta lì.', style: testo.bodySmall),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}

/// Nella scheda di un movimento: la garanzia collegata o il pulsante per segnarla.
class SezioneGaranzia extends StatefulWidget {
  const SezioneGaranzia({super.key, required this.m});
  final VoceMovimento m;

  @override
  State<SezioneGaranzia> createState() => _SezioneGaranziaState();
}

class _SezioneGaranziaState extends State<SezioneGaranzia> {
  Stream<Garanzia?>? _garanzia;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _garanzia ??= Servizi.of(context).archivio.garanzie.diMovimento(widget.m.id);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Garanzia?>(
      stream: _garanzia,
      builder: (context, s) {
        final g = s.data;
        if (g == null) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final messaggi = ScaffoldMessenger.of(context);
                if (await apriEditorGaranzia(context, movimento: widget.m)) {
                  messaggi.showSnackBar(
                    const SnackBar(content: Text('Garanzia segnata: ti avviso un mese prima della scadenza')),
                  );
                }
              },
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Ha una garanzia'),
            ),
          );
        }
        final (icona, frase) = _stato(g, _oggi());
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icona),
          title: Text('Garanzia: ${g.prodotto}'),
          subtitle: Text(frase),
          trailing: TextButton(
            onPressed: () => apriEditorGaranzia(context, esistente: g),
            child: const Text('Modifica'),
          ),
        );
      },
    );
  }
}
