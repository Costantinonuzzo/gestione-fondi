import 'package:flutter/services.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/servizi.dart';

Future<void> apriResocontoCoppia(BuildContext context, {DateTime? oggi}) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ResocontoCoppiaPagina(oggi: oggi ?? DateTime.now())));

/// Il mese della coppia: quanto avete speso insieme, dove, chi ha messo cosa.
class ResocontoCoppiaPagina extends StatefulWidget {
  const ResocontoCoppiaPagina({super.key, required this.oggi});
  final DateTime oggi;

  @override
  State<ResocontoCoppiaPagina> createState() => _ResocontoCoppiaPaginaState();
}

class _ResocontoCoppiaPaginaState extends State<ResocontoCoppiaPagina> {
  static final _formato = DateFormat('MMMM yyyy', 'it_IT');

  // nei primi giorni del mese si guarda il mese appena finito
  late DateTime _mese = widget.oggi.day <= 10
      ? DateTime(widget.oggi.year, widget.oggi.month - 1)
      : DateTime(widget.oggi.year, widget.oggi.month);
  Stream<ResocontoCoppia?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.coppia.osservaResoconto(_mese);
  }

  void _vai(int delta) => setState(() {
    _mese = DateTime(_mese.year, _mese.month + delta);
    _dati = Servizi.of(context).archivio.coppia.osservaResoconto(_mese);
  });

  String get _titolo {
    final t = _formato.format(_mese);
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }

  /// Testo da mandare all'altra persona (senza "tu": lo legge lei).
  String _testo(ResocontoCoppia r) {
    final v = r.variazione;
    final p = r.pareggio;
    String nome(PersonaCoppia x) =>
        x.nome == 'Tu' ? (x.nomeBanca == null ? 'Io' : _nomeBreve(x.nomeBanca!)) : x.nome;
    return [
      'Resoconto di coppia · $_titolo',
      'Spese insieme: ${euro(r.speseCent)}${v == null ? '' : ' (${percentuale(v)} sul mese prima)'}',
      for (final (c, valore) in r.perCategoria.take(5)) '· $c ${euro(valore)}',
      for (final x in r.persone) '${nome(x)} ha messo ${euro(r.messo[x.id] ?? 0)}',
      if (p == null) 'Siamo in pari.' else '${nome(p.da)} deve ${euro(p.importoCent)} a ${nome(p.a)}.',
    ].join('\n');
  }

  static String _nomeBreve(String nomeBanca) {
    final parti = nomeBanca.trim().split(RegExp(r'\s+'));
    final n = parti.first;
    return n.isEmpty ? 'Io' : n[0].toUpperCase() + n.substring(1).toLowerCase();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<ResocontoCoppia?>(
    stream: _dati,
    builder: (context, s) {
      final r = s.data;
      final pronto = s.connectionState != ConnectionState.waiting || s.hasData;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Resoconto di coppia'),
          actions: [
            if (r != null && !r.vuoto)
              IconButton(
                tooltip: 'Copia il testo da mandare',
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: () async {
                  final messaggi = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: _testo(r)));
                  messaggi.showSnackBar(
                    const SnackBar(content: Text('Resoconto copiato: incollalo in un messaggio')),
                  );
                },
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => _vai(-1),
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Mese precedente',
                ),
                Text(_titolo, style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  onPressed: _mese.isBefore(DateTime(widget.oggi.year, widget.oggi.month))
                      ? () => _vai(1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Mese successivo',
                ),
              ],
            ),
            if (!pronto)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (r == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Il resoconto serve quando siete in due: crea lo spazio di coppia e invita l\'altra persona.',
                ),
              )
            else
              ..._contenuto(context, r),
          ],
        ),
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, ResocontoCoppia r) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final v = r.variazione;
    final p = r.pareggio;
    final io = r.persone.where((x) => x.nome == 'Tu').firstOrNull;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Avete speso insieme', style: testo.labelLarge),
              Text(euro(r.speseCent), style: testo.headlineMedium),
              if (v != null)
                Text(
                  '${percentuale(v)} rispetto al mese prima (${euro(r.speseMesePrimaCent)})',
                  style: testo.bodyMedium?.copyWith(
                    color: (v * 100).round() > 0 ? schema.error : schema.primary,
                  ),
                ),
              const SizedBox(height: 12),
              for (final x in r.persone)
                Text(
                  '${x.nome}: ${x.nome == 'Tu' ? 'hai' : 'ha'} messo ${euro(r.messo[x.id] ?? 0)} '
                  '(quota ${(x.quota * 100).round()}%)',
                  style: cifre,
                ),
              const SizedBox(height: 12),
              Text(
                p == null
                    ? 'Ad oggi siete in pari.'
                    : p.da.id == io?.id
                    ? 'Ad oggi devi ${euro(p.importoCent)} a ${p.a.nome}.'
                    : 'Ad oggi ${p.da.nome} ti deve ${euro(p.importoCent)}.',
                style: testo.titleSmall,
              ),
            ],
          ),
        ),
      ),
      if (r.perCategoria.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text('Dove sono andati', style: testo.titleSmall),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: BarreOrdinate(
              voci: [for (final (c, valore) in r.perCategoria) VoceBarra(etichetta: c, valoreCent: valore)],
              massimoRighe: 8,
            ),
          ),
        ),
      ],
      if (r.vuoto)
        const StatoVuoto(
          icona: Icons.favorite_border,
          testo: 'Nessuna spesa comune e nessun versamento in questo mese',
          compatto: true,
        ),
      const SizedBox(height: 8),
      Text(
        'Contano le spese dei conti di coppia e quelle pagate da uno di voi per la coppia; '
        '"chi ha messo cosa" segue le stesse regole del conteggio delle spese di coppia.',
        style: testo.bodySmall,
      ),
    ];
  }
}
