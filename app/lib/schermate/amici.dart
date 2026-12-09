import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/tema.dart';
import '../comune/moduli.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

final _giorno = DateFormat('d MMM', 'it_IT');

Future<void> apriAmici(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaAmici()));

/// Riquadro del cruscotto, solo se c'e' qualcosa di aperto.
class RiquadroAmici extends StatefulWidget {
  const RiquadroAmici({super.key});

  @override
  State<RiquadroAmici> createState() => _RiquadroAmiciState();
}

class _RiquadroAmiciState extends State<RiquadroAmici> {
  Stream<List<Prestito>>? _prestiti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prestiti ??= Servizi.of(context).archivio.amici.prestiti();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Prestito>>(
      stream: _prestiti,
      builder: (context, s) {
        final situazione = situazioneAmici(s.data ?? const []);
        if (situazione.vuota) return const SizedBox.shrink();
        return RigaModulo(
          icona: Icons.people_alt_outlined,
          colore: ColoriApp.of(context).pesca,
          titolo: [
            if (situazione.tiDevonoCent > 0) 'Ti devono ${euro(situazione.tiDevonoCent)}',
            if (situazione.deviCent > 0) 'devi ${euro(situazione.deviCent)}',
          ].join(' · '),
          sottotitolo: situazione.persone
              .take(3)
              .map((p) => '${p.persona} ${euro(p.restanteCent.abs())}')
              .join(' · '),
          onTap: () => apriAmici(context),
        );
      },
    );
  }
}

/// Soldi con gli amici: chi ti deve quanto, quanto devi tu, promemoria.
class PaginaAmici extends StatefulWidget {
  const PaginaAmici({super.key});

  @override
  State<PaginaAmici> createState() => _PaginaAmiciState();
}

class _PaginaAmiciState extends State<PaginaAmici> {
  Stream<List<Prestito>>? _prestiti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prestiti ??= Servizi.of(context).archivio.amici.prestiti();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Soldi con gli amici')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'amici',
        onPressed: () => apriNuovoPrestito(context),
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi'),
      ),
      body: StreamBuilder<List<Prestito>>(
        stream: _prestiti,
        builder: (context, s) {
          final tutti = s.data;
          if (tutti == null) return const Center(child: CircularProgressIndicator());
          final situazione = situazioneAmici(tutti);
          final chiusi = [
            for (final p in tutti)
              if (!p.aperto) p,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              if (situazione.vuota)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Nessun conto in sospeso.\nHai pagato la cena per tutti o anticipato un biglietto? '
                    'Segna chi ti deve quanto: l\'app te lo ricorda nel giorno che scegli.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _Totale('Ti devono', situazione.tiDevonoCent),
                    _Totale('Devi tu', situazione.deviCent),
                  ],
                ),
              for (final persona in situazione.persone) _SchedaPersona(persona),
              if (chiusi.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Sistemati (${chiusi.length})', style: testo.titleMedium),
                  children: [
                    for (final p in chiusi.take(50))
                      ListTile(
                        dense: true,
                        title: Text('${p.persona} · ${p.descrizione ?? 'senza descrizione'}'),
                        subtitle: Text(
                          '${data(p.data)}${p.saldatoIl == null ? '' : ' · sistemato il ${data(p.saldatoIl!)}'}',
                        ),
                        trailing: Text(euro(p.importoCent.abs())),
                        onLongPress: () => _elimina(context, p),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Totale extends StatelessWidget {
  const _Totale(this.etichetta, this.cent);
  final String etichetta;
  final int cent;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return SizedBox(
      width: 200,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etichetta, style: testo.labelLarge),
              const SizedBox(height: 4),
              Text(euro(cent), style: testo.headlineSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _SchedaPersona extends StatelessWidget {
  const _SchedaPersona(this.persona);
  final SaldoAmico persona;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final r = persona.restanteCent;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(persona.persona, style: testo.titleMedium)),
                Text(
                  r > 0
                      ? 'ti deve ${euro(r)}'
                      : r < 0
                      ? 'gli devi ${euro(-r)}'
                      : 'in pari',
                  style: testo.titleSmall,
                ),
                const SizedBox(width: 8),
              ],
            ),
            for (final p in persona.prestiti) _RigaPrestito(p),
          ],
        ),
      ),
    );
  }
}

class _RigaPrestito extends StatelessWidget {
  const _RigaPrestito(this.p);
  final Prestito p;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final dettagli = [
      data(p.data),
      if (p.restituitoCent > 0) 'già tornati ${euro(p.restituitoCent)} su ${euro(p.importoCent.abs())}',
      if (p.promemoria != null) 'promemoria ${_giorno.format(p.promemoria!)}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.descrizione ?? (p.tiDeve ? 'Ti deve' : 'Gli devi')),
                Text(dettagli, style: testo.bodySmall),
              ],
            ),
          ),
          Text(euro(p.restanteCent.abs()), style: testo.titleSmall),
          PopupMenuButton<String>(
            tooltip: 'Azioni',
            onSelected: (v) => switch (v) {
              'tutto' => Servizi.of(context).archivio.amici.restituito(p),
              'parte' => _parte(context, p),
              'promemoria' => _promemoria(context, p),
              _ => _elimina(context, p),
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'tutto',
                child: Text(p.tiDeve ? 'Me li ha dati tutti' : 'Li ho dati tutti'),
              ),
              const PopupMenuItem(value: 'parte', child: Text('Ne è tornata una parte')),
              const PopupMenuItem(value: 'promemoria', child: Text('Promemoria')),
              const PopupMenuItem(value: 'elimina', child: Text('Elimina')),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _parte(BuildContext context, Prestito p) async {
  final campo = TextEditingController();
  final archivio = Servizi.of(context).archivio;
  final cent = await showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Quanto è tornato?'),
      content: TextField(
        controller: campo,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Importo (€)',
          helperText: 'Mancano ${euro(p.restanteCent.abs())}',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () {
            try {
              Navigator.pop(context, centesimiDaTesto(campo.text).abs());
            } on FormatException {
              Navigator.pop(context);
            }
          },
          child: const Text('Segna'),
        ),
      ],
    ),
  );
  if (cent != null && cent > 0) await archivio.amici.restituito(p, cent: cent);
}

Future<void> _promemoria(BuildContext context, Prestito p) async {
  final archivio = Servizi.of(context).archivio;
  final oggi = DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: p.promemoria ?? DateTime(oggi.year, oggi.month, oggi.day + 7),
    firstDate: DateTime(oggi.year - 1),
    lastDate: DateTime(oggi.year + 5),
    helpText: 'Quando ricordartelo',
    cancelText: 'Nessun promemoria',
  );
  await archivio.amici.impostaPromemoria(p.id, d);
}

Future<void> _elimina(BuildContext context, Prestito p) async {
  final archivio = Servizi.of(context).archivio;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Eliminare questa voce?'),
      content: Text(
        '${p.persona}: ${euro(p.importoCent.abs())}${p.descrizione == null ? '' : ' per ${p.descrizione}'}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
      ],
    ),
  );
  if (ok == true) await archivio.amici.elimina(p.id);
}

/// Nuova voce: chi ti deve (o a chi devi) quanto. Dalla scheda di un
/// movimento parte gia' con descrizione, data e meta' dell'importo.
Future<bool> apriNuovoPrestito(BuildContext context, {VoceMovimento? movimento}) async {
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => _NuovoPrestito(movimento: movimento),
  );
  return esito ?? false;
}

class _NuovoPrestito extends StatefulWidget {
  const _NuovoPrestito({this.movimento});
  final VoceMovimento? movimento;

  @override
  State<_NuovoPrestito> createState() => _NuovoPrestitoState();
}

class _NuovoPrestitoState extends State<_NuovoPrestito> {
  late final VoceMovimento? m = widget.movimento;
  late bool _tiDeve = m == null || m!.importoCent < 0;
  final _persona = TextEditingController();
  late final _importo = TextEditingController(
    text: m == null ? '' : formattaEuro(m!.importoCent.abs() ~/ 2, simbolo: '').trim(),
  );
  late final _descrizione = TextEditingController(text: m?.descrizione ?? '');
  late DateTime _data = m?.data ?? DateTime.now();
  DateTime? _promemoria = () {
    final o = DateTime.now();
    return DateTime(o.year, o.month, o.day + 7);
  }();
  List<String> _nomi = const [];
  List<Spazio> _spazi = const [];
  String? _spazio;
  String? _errore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    unawaited(
      archivio.amici.persone().then((n) {
        if (mounted) setState(() => _nomi = n);
      }),
    );
    unawaited(
      archivio.spazi().first.then((s) {
        if (!mounted) return;
        setState(() {
          _spazi = s;
          _spazio ??= m?.spaceId ?? s.where((x) => !x.condiviso).firstOrNull?.id ?? s.firstOrNull?.id;
        });
      }),
    );
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    final int cent;
    try {
      cent = centesimiDaTesto(_importo.text).abs();
      if (cent == 0) throw const FormatException();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    if (_persona.text.trim().isEmpty) return setState(() => _errore = 'Scrivi il nome');
    if (_spazio == null) return setState(() => _errore = 'Nessuno spazio disponibile');
    await archivio.amici.aggiungi(
      spaceId: _spazio!,
      persona: _persona.text,
      importoCent: _tiDeve ? cent : -cent,
      data: _data,
      descrizione: _descrizione.text,
      transactionId: m?.id,
      promemoria: _promemoria,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Soldi con un amico'),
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
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Mi deve')),
                  ButtonSegment(value: false, label: Text('Gli devo')),
                ],
                selected: {_tiDeve},
                onSelectionChanged: (v) => setState(() => _tiDeve = v.first),
              ),
              const SizedBox(height: 12),
              Autocomplete<String>(
                optionsBuilder: (v) =>
                    _nomi.where((n) => v.text.isNotEmpty && n.toLowerCase().startsWith(v.text.toLowerCase())),
                onSelected: (n) => _persona.text = n,
                fieldViewBuilder: (context, controller, focus, invia) => TextField(
                  controller: controller,
                  focusNode: focus,
                  onChanged: (t) => _persona.text = t,
                  decoration: const InputDecoration(labelText: 'Chi', hintText: 'es. Luca'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _importo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Importo (€)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descrizione,
                decoration: const InputDecoration(
                  labelText: 'Per cosa',
                  hintText: 'es. Cena, biglietti concerto',
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _data,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => _data = d);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Quando'),
                  child: Text(data(_data)),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final o = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _promemoria ?? DateTime(o.year, o.month, o.day + 7),
                    firstDate: DateTime(o.year - 1),
                    lastDate: DateTime(o.year + 5),
                    helpText: 'Quando ricordartelo',
                    cancelText: 'Nessun promemoria',
                  );
                  setState(() => _promemoria = d);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Promemoria'),
                  child: Text(_promemoria == null ? 'Nessuno' : data(_promemoria!)),
                ),
              ),
              if (_spazi.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _spazio,
                  decoration: const InputDecoration(labelText: 'Di chi'),
                  items: [
                    for (final s in _spazi)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(s.condiviso ? '${s.nome} (tutti e due)' : 'Solo mio'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _spazio = v),
                ),
              ],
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
