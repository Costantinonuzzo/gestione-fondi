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
            if (situazione.rimborsiCent > 0) 'rimborsi attesi ${euro(situazione.rimborsiCent)}',
          ].join(' · ').replaceFirstMapped(RegExp('^[a-z]'), (m) => m[0]!.toUpperCase()),
          sottotitolo: [
            for (final p in situazione.persone.take(3)) '${p.persona} ${euro(p.restanteCent.abs())}',
            for (final r in situazione.rimborsi.take(3)) '${r.persona} ${euro(r.restanteCent)}',
          ].take(3).join(' · '),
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
  Stream<List<Restituzione>>? _restituzioni;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prestiti ??= Servizi.of(context).archivio.amici.prestiti();
    _restituzioni ??= Servizi.of(context).archivio.amici.osservaRestituzioni();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Amici e rimborsi')),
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
              StreamBuilder<List<Restituzione>>(
                stream: _restituzioni,
                builder: (context, r) => _Restituzioni(r.data ?? const []),
              ),
              if (situazione.vuota)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Nessun conto in sospeso.\nHai pagato la cena per tutti o anticipato un biglietto? '
                    'Hai fatto un reso o aspetti il rimborso di una nota spese? Segnalalo qui: l\'app te lo '
                    'ricorda nel giorno che scegli e riconosce i soldi quando arrivano.',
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
                    if (situazione.rimborsi.isNotEmpty) _Totale('Rimborsi attesi', situazione.rimborsiCent),
                  ],
                ),
              if (situazione.rimborsi.isNotEmpty) _SchedaRimborsi(situazione.rimborsi),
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

/// I rimborsi attesi (resi, note spese, assicurazione), dal piu' vecchio.
class _SchedaRimborsi extends StatelessWidget {
  const _SchedaRimborsi(this.rimborsi);
  final List<Prestito> rimborsi;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Rimborsi attesi', style: testo.titleMedium),
            for (final p in rimborsi) _RigaPrestito(p),
          ],
        ),
      ),
    );
  }
}

/// Entrate che sembrano restituzioni o rimborsi: si confermano con un tocco.
class _Restituzioni extends StatelessWidget {
  const _Restituzioni(this.elenco);
  final List<Restituzione> elenco;

  @override
  Widget build(BuildContext context) {
    if (elenco.isEmpty) return const SizedBox.shrink();
    final testo = Theme.of(context).textTheme;
    final amici = Servizi.of(context).archivio.amici;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.mark_email_unread_outlined, color: ColoriApp.of(context).positivo),
                const SizedBox(width: 8),
                Expanded(child: Text('Forse sono arrivati', style: testo.titleMedium)),
              ],
            ),
            for (final r in elenco)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r.prestito.persona.trim()}: ${euro(r.entrata.importoCent)} il ${data(r.entrata.data)}',
                      style: testo.bodyLarge,
                    ),
                    Text(
                      '${r.entrata.descrizione} · per ${r.prestito.descrizione ?? 'il prestito del ${data(r.prestito.data)}'}',
                      style: testo.bodySmall,
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () => amici.confermaRestituzione(r),
                          child: Text(
                            r.prestito.rimborso ? 'Sì, è il rimborso' : 'Sì, segna come restituiti',
                          ),
                        ),
                        TextButton(onPressed: () => amici.scartaRestituzione(r), child: const Text('No')),
                      ],
                    ),
                  ],
                ),
              ),
          ],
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
    final oggi = DateTime.now();
    final inRitardo =
        p.promemoria != null && p.promemoria!.isBefore(DateTime(oggi.year, oggi.month, oggi.day));
    final dettagli = [
      if (p.rimborso && p.dettaglio != null) p.dettaglio!,
      data(p.data),
      if (p.restituitoCent > 0) 'già tornati ${euro(p.restituitoCent)} su ${euro(p.importoCent.abs())}',
      if (p.promemoria != null)
        p.rimborso
            ? (inRitardo
                  ? 'in ritardo dal ${_giorno.format(p.promemoria!)}'
                  : 'atteso entro il ${_giorno.format(p.promemoria!)}')
            : 'promemoria ${_giorno.format(p.promemoria!)}',
    ].join(' · ');
    final titolo = p.rimborso
        ? '${p.persona.trim()} · ${p.motivo!.etichetta}'
        : (p.descrizione ?? (p.tiDeve ? 'Ti deve' : 'Gli devi'));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titolo),
                Text(
                  dettagli,
                  style: testo.bodySmall?.copyWith(
                    color: p.rimborso && inRitardo ? Theme.of(context).colorScheme.error : null,
                  ),
                ),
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
                child: Text(
                  p.rimborso
                      ? 'È arrivato tutto'
                      : p.tiDeve
                      ? 'Me li ha dati tutti'
                      : 'Li ho dati tutti',
                ),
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

/// Nuova voce: chi ti deve (o a chi devi) quanto, o un rimborso atteso. Dalla
/// scheda di un movimento parte gia' con descrizione, data e meta' dell'importo
/// (tutto l'importo per un rimborso).
Future<bool> apriNuovoPrestito(
  BuildContext context, {
  VoceMovimento? movimento,
  bool rimborso = false,
}) async {
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => _NuovoPrestito(movimento: movimento, rimborso: rimborso),
  );
  return esito ?? false;
}

enum _Verso { miDeve, gliDevo, rimborso }

class _NuovoPrestito extends StatefulWidget {
  const _NuovoPrestito({this.movimento, this.rimborso = false});
  final VoceMovimento? movimento;
  final bool rimborso;

  @override
  State<_NuovoPrestito> createState() => _NuovoPrestitoState();
}

class _NuovoPrestitoState extends State<_NuovoPrestito> {
  late final VoceMovimento? m = widget.movimento;
  late _Verso _verso = widget.rimborso
      ? _Verso.rimborso
      : m == null || m!.importoCent < 0
      ? _Verso.miDeve
      : _Verso.gliDevo;
  bool get _tiDeve => _verso != _Verso.gliDevo;
  var _motivo = MotivoRimborso.reso;
  late final _persona = TextEditingController(text: widget.rimborso ? _negozio(m?.descrizione) : '');
  late final _importo = TextEditingController(
    text: m == null
        ? ''
        : formattaEuro(
            widget.rimborso ? m!.importoCent.abs() : m!.importoCent.abs() ~/ 2,
            simbolo: '',
          ).trim(),
  );
  late final _descrizione = TextEditingController(text: widget.rimborso ? '' : m?.descrizione ?? '');
  late DateTime _data = m?.data ?? DateTime.now();
  late DateTime? _promemoria = _dataAttesa(widget.rimborso ? _motivo.giorniAttesa : 7);
  var _promemoriaScelto = false;

  static DateTime _dataAttesa(int giorni) {
    final o = DateTime.now();
    return DateTime(o.year, o.month, o.day + giorni);
  }

  /// Il negozio dalla descrizione del movimento: le prime parole, senza numeri.
  static String _negozio(String? descrizione) {
    final parole = (descrizione ?? '').trim().split(RegExp(r'\s+')).where((w) => !RegExp(r'\d').hasMatch(w));
    return parole.take(2).join(' ');
  }

  void _cambiaVerso(_Verso v) => setState(() {
    _verso = v;
    if (!_promemoriaScelto) _promemoria = _dataAttesa(v == _Verso.rimborso ? _motivo.giorniAttesa : 7);
  });

  void _cambiaMotivo(MotivoRimborso v) => setState(() {
    _motivo = v;
    if (!_promemoriaScelto) _promemoria = _dataAttesa(v.giorniAttesa);
  });
  List<String> _nomi = const [];
  List<Spazio> _spazi = const [];
  String? _spazio;

  /// Gli spazi letti dall'archivio (servono per salvare).
  Future<void> _spaziLetti = Future.value();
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
    _spaziLetti = archivio.spazi().first.then((s) {
      if (!mounted) return;
      setState(() {
        _spazi = s;
        _spazio ??= m?.spaceId ?? s.where((x) => !x.condiviso).firstOrNull?.id ?? s.firstOrNull?.id;
      });
    });
    unawaited(_spaziLetti);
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
    // salvato subito dopo l'apertura: gli spazi potrebbero non essere ancora letti
    if (_spazio == null) await _spaziLetti;
    if (!mounted) return;
    if (_spazio == null) return setState(() => _errore = 'Nessuno spazio disponibile');
    await archivio.amici.aggiungi(
      spaceId: _spazio!,
      persona: _persona.text,
      importoCent: _tiDeve ? cent : -cent,
      data: _data,
      descrizione: _verso == _Verso.rimborso
          ? descrizioneRimborso(_motivo, _descrizione.text)
          : _descrizione.text,
      transactionId: m?.id,
      promemoria: _promemoria,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_verso == _Verso.rimborso ? 'Rimborso atteso' : 'Soldi con un amico'),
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
              SegmentedButton<_Verso>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Verso.miDeve, label: Text('Mi deve')),
                  ButtonSegment(value: _Verso.gliDevo, label: Text('Gli devo')),
                  ButtonSegment(value: _Verso.rimborso, label: Text('Rimborso')),
                ],
                selected: {_verso},
                onSelectionChanged: (v) => _cambiaVerso(v.first),
              ),
              const SizedBox(height: 12),
              if (_verso == _Verso.rimborso) ...[
                DropdownButtonFormField<MotivoRimborso>(
                  isExpanded: true,
                  initialValue: _motivo,
                  decoration: const InputDecoration(labelText: 'Motivo'),
                  items: [
                    for (final v in MotivoRimborso.values)
                      DropdownMenuItem(value: v, child: Text(v.etichetta)),
                  ],
                  onChanged: (v) {
                    if (v != null) _cambiaMotivo(v);
                  },
                ),
                const SizedBox(height: 12),
              ],
              Autocomplete<String>(
                optionsBuilder: (v) =>
                    _nomi.where((n) => v.text.isNotEmpty && n.toLowerCase().startsWith(v.text.toLowerCase())),
                onSelected: (n) => _persona.text = n,
                fieldViewBuilder: (context, controller, focus, invia) => TextField(
                  controller: controller,
                  focusNode: focus,
                  onChanged: (t) => _persona.text = t,
                  decoration: InputDecoration(
                    labelText: _verso == _Verso.rimborso ? 'Da chi' : 'Chi',
                    hintText: _verso == _Verso.rimborso
                        ? 'es. il negozio, l\'azienda, l\'assicurazione'
                        : 'es. Luca',
                    helperText: _verso == _Verso.rimborso
                        ? 'Il nome come appare nel bonifico: così l\'app lo riconosce quando arriva'
                        : null,
                    helperMaxLines: 3,
                  ),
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
                decoration: InputDecoration(
                  labelText: _verso == _Verso.rimborso ? 'Dettaglio' : 'Per cosa',
                  hintText: _verso == _Verso.rimborso
                      ? 'es. scarpe, trasferta di novembre'
                      : 'es. Cena, biglietti concerto',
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
                  setState(() {
                    _promemoria = d;
                    _promemoriaScelto = true;
                  });
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: _verso == _Verso.rimborso ? 'Avvisami se non arriva entro il' : 'Promemoria',
                  ),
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
