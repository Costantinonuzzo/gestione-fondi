import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/formati.dart';
import '../comune/sezione.dart';
import '../dati/previsione.dart';
import '../dati/servizi.dart';
import '../comune/blocchi.dart';

Future<void> apriCalendario(BuildContext context, {DateTime? oggi}) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => CalendarioScadenze(oggi: oggi ?? DateTime.now())));

/// Mesi mostrati nel calendario, compreso quello in corso.
const mesiCalendario = 3;

/// Calendario delle scadenze dei prossimi mesi con il saldo previsto giorno per giorno.
class CalendarioScadenze extends StatefulWidget {
  const CalendarioScadenze({super.key, required this.oggi, this.incorporato = false});
  final DateTime oggi;

  /// Dentro le Scadenze (interruttore Elenco/Calendario): senza barra del titolo.
  final bool incorporato;

  @override
  State<CalendarioScadenze> createState() => _CalendarioScadenzeState();
}

class _CalendarioScadenzeState extends State<CalendarioScadenze> {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  static final _formatoGiorno = DateFormat('EEEE d MMMM', 'it_IT');
  Stream<PrevisioneSpazio?>? _dati;
  late final DateTime _oggi = DateTime(widget.oggi.year, widget.oggi.month, widget.oggi.day);
  late DateTime _mese = DateTime(_oggi.year, _oggi.month);
  DateTime? _scelto;

  DateTime get _ultimo => DateTime(_oggi.year, _oggi.month + mesiCalendario, 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.previsione.fino(_ultimo);
  }

  void _vai(int delta) => setState(() {
    _mese = DateTime(_mese.year, _mese.month + delta);
    _scelto = null;
  });

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final corpo = StreamBuilder<PrevisioneSpazio?>(
        stream: _dati,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting && !s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final p = s.data?.previsione;
          final perGiorno = <DateTime, List<VocePrevista>>{};
          for (final v in p?.voci ?? const <VocePrevista>[]) {
            (perGiorno[v.data] ??= []).add(v);
          }
          int? saldo(DateTime g) {
            if (p == null || g.isBefore(p.oggi) || g.isAfter(p.al)) return null;
            return p.andamento[giorniTra(p.oggi, g).clamp(0, p.andamento.length - 1)];
          }

          final titolo = _formatoMese.format(_mese);
          final primoMese = DateTime(_oggi.year, _oggi.month);
          final giorniLista = [
            for (final g in perGiorno.keys.toList()..sort())
              if (g.year == _mese.year && g.month == _mese.month && (_scelto == null || g == _scelto)) g,
          ];
          final minimo = p?.minimo;
          final sottoZero = p?.primoSottoZero;
          return ListView(
            // ai lati poco margine: sul telefono ogni giorno resta un bersaglio da 48 punti
            padding: EdgeInsets.fromLTRB(10, widget.incorporato ? 8 : 16, 10, widget.incorporato ? 96 : 16),
            children: [
              const SceltaSezione(padding: EdgeInsets.only(bottom: 8)),
              if (p != null && minimo != null)
                Card(
                  color: minimo.saldoCent < 0 ? schema.errorContainer : null,
                  child: ListTile(
                    leading: Icon(minimo.saldoCent < 0 ? Icons.warning_amber : Icons.trending_flat),
                    title: Text(
                      sottoZero != null
                          // il primo giorno in rosso, non quello del minimo: e' da li' che servono soldi
                          ? 'Dal ${dataBreve(sottoZero)} il saldo potrebbe andare sotto zero'
                              '${sottoZero == minimo.giorno ? '' : ' (il punto più basso: ${euro(minimo.saldoCent)} il ${dataBreve(minimo.giorno)})'}'
                          : 'Saldo più basso previsto: ${euro(minimo.saldoCent)} il ${dataBreve(minimo.giorno)}',
                    ),
                    subtitle: Text(
                      'Oggi ${euro(p.saldoOggiCent)} · il ${dataBreve(p.al)} circa ${euro(p.saldoFinaleCent)}. '
                      'Conta le scadenze e le spese di tutti i giorni (media degli ultimi 3 mesi).',
                    ),
                  ),
                ),
              Row(
                children: [
                  IconButton(
                    onPressed: _mese.isAfter(primoMese) ? () => _vai(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Mese precedente',
                  ),
                  Text('${titolo[0].toUpperCase()}${titolo.substring(1)}', style: testo.titleMedium),
                  IconButton(
                    onPressed: DateTime(_mese.year, _mese.month + 1).isAfter(_ultimo) ? null : () => _vai(1),
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Mese successivo',
                  ),
                ],
              ),
              _Griglia(
                mese: _mese,
                oggi: _oggi,
                scelto: _scelto,
                voci: perGiorno,
                saldo: saldo,
                onTap: (g) => setState(() => _scelto = _scelto == g ? null : g),
              ),
              const SizedBox(height: 16),
              if (_scelto != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _scelto = null),
                    icon: const Icon(Icons.close),
                    label: const Text('Tutto il mese'),
                  ),
                ),
              if (giorniLista.isEmpty)
                StatoVuoto(
                  icona: Icons.event_available_outlined,
                  testo: _scelto == null ? 'Nessuna scadenza in questo mese' : 'Nessuna scadenza in questo giorno',
                  compatto: true,
                ),
              for (final g in giorniLista) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(_maiuscola(_formatoGiorno.format(g)), style: testo.labelLarge)),
                      if (saldo(g) case final v?)
                        Text(
                          'saldo previsto ${euro(v)}',
                          style: testo.labelMedium?.copyWith(color: v < 0 ? schema.error : null),
                        ),
                    ],
                  ),
                ),
                for (final v in perGiorno[g]!)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      v.importoCent < 0 ? Icons.arrow_upward : Icons.arrow_downward,
                      color: coloreImporto(context, v.importoCent),
                    ),
                    title: Text(v.nome),
                    subtitle: v.inRitardo
                        ? const Text('Doveva arrivare prima: non risulta ancora pagata')
                        : null,
                    trailing: Text(euro(v.importoCent)),
                  ),
              ],
            ],
          );
        },
    );
    if (widget.incorporato) return corpo;
    return Scaffold(appBar: AppBar(title: const Text('Calendario')), body: corpo);
  }
}

String _maiuscola(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

class _Griglia extends StatelessWidget {
  const _Griglia({
    required this.mese,
    required this.oggi,
    required this.scelto,
    required this.voci,
    required this.saldo,
    required this.onTap,
  });

  final DateTime mese;
  final DateTime oggi;
  final DateTime? scelto;
  final Map<DateTime, List<VocePrevista>> voci;
  final int? Function(DateTime) saldo;
  final ValueChanged<DateTime> onTap;

  static const _giorni = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final primo = DateTime(mese.year, mese.month);
    final vuoti = primo.weekday - 1;
    final quanti = DateTime(mese.year, mese.month + 1, 0).day;
    final celle = <Widget>[
      for (final g in _giorni) Center(child: Text(g, style: testo.labelSmall)),
      for (var i = 0; i < vuoti; i++) const SizedBox.shrink(),
      for (var d = 1; d <= quanti; d++)
        if (DateTime(mese.year, mese.month, d) case final g)
          _Cella(
            giorno: g,
            passato: g.isBefore(oggi),
            oggi: g == oggi,
            scelto: g == scelto,
            voci: voci[g] ?? const [],
            saldo: saldo(g),
            onTap: () => onTap(g),
            schema: schema,
            testo: testo,
          ),
    ];
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 0.9,
      children: celle,
    );
  }
}

class _Cella extends StatelessWidget {
  const _Cella({
    required this.giorno,
    required this.passato,
    required this.oggi,
    required this.scelto,
    required this.voci,
    required this.saldo,
    required this.onTap,
    required this.schema,
    required this.testo,
  });

  final DateTime giorno;
  final bool passato;
  final bool oggi;
  final bool scelto;
  final List<VocePrevista> voci;
  final int? saldo;
  final VoidCallback onTap;
  final ColorScheme schema;
  final TextTheme testo;

  @override
  Widget build(BuildContext context) {
    final uscite = voci.where((v) => v.importoCent < 0).length;
    final entrate = voci.length - uscite;
    final negativo = (saldo ?? 0) < 0;
    return Tooltip(
      message: [
        for (final v in voci) '${v.nome} ${euro(v.importoCent)}',
        if (saldo != null) 'Saldo previsto ${euro(saldo!)}',
      ].join('\n'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: scelto ? schema.primaryContainer : (negativo ? schema.errorContainer : null),
            borderRadius: BorderRadius.circular(8),
            border: oggi ? Border.all(color: schema.primary, width: 2) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${giorno.day}',
                style: testo.bodyMedium?.copyWith(
                  // i giorni passati piu' tenui, ma sempre leggibili
                  color: passato ? schema.onSurfaceVariant : null,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < uscite.clamp(0, 3); i++) _Punto(schema.error),
                  for (var i = 0; i < entrate.clamp(0, 2); i++) _Punto(schema.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Punto extends StatelessWidget {
  const _Punto(this.colore);
  final Color colore;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    margin: const EdgeInsets.symmetric(horizontal: 1),
    decoration: BoxDecoration(color: colore, shape: BoxShape.circle),
  );
}
