import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/intestazione.dart';
import '../comune/moduli.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import '../dati/viaggi.dart';
import 'dettaglio_movimento.dart';
import '../comune/fab.dart';

part 'viaggi/dettaglio.dart';
part 'viaggi/editor.dart';

final _breve = DateFormat('d MMM', 'it_IT');
final _lungo = DateFormat('d MMM yyyy', 'it_IT');

DateTime _oggi() {
  final o = DateTime.now();
  return DateTime(o.year, o.month, o.day);
}

String periodoViaggio(Viaggio v) {
  final stessoAnno = v.dal.year == v.al.year;
  final dal = stessoAnno ? _breve.format(v.dal) : _lungo.format(v.dal);
  final giorni = v.giorni == 1 ? '1 giorno' : '${v.giorni} giorni';
  return v.dal == v.al ? '${_lungo.format(v.dal)} · $giorni' : '$dal – ${_lungo.format(v.al)} · $giorni';
}

(IconData, String) _stato(Viaggio v, DateTime oggi) {
  switch (v.stato(oggi)) {
    case StatoViaggio.futuro:
      final mancano = giorniTra(oggi, v.dal);
      return (Icons.flight_takeoff, mancano == 1 ? 'Domani' : 'Tra $mancano giorni');
    case StatoViaggio.inCorso:
      return (Icons.luggage_outlined, 'In corso');
    case StatoViaggio.finito:
      return (Icons.check_circle_outline, 'Finito');
  }
}

/// Elenco dei viaggi ed eventi (scheda di Pianifica).
class PaginaViaggi extends StatefulWidget {
  const PaginaViaggi({super.key});

  @override
  State<PaginaViaggi> createState() => _PaginaViaggiState();
}

class _PaginaViaggiState extends State<PaginaViaggi> {
  Stream<List<Viaggio>>? _viaggi;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _viaggi ??= Servizi.of(context).archivio.viaggi.viaggi();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: BottoneNuovo(
        heroTag: 'viaggi',
        onPressed: () async {
          final id = await apriEditorViaggio(context);
          if (id != null && context.mounted) await apriViaggio(context, id);
        },
        testo: 'Nuovo viaggio o evento',
      ),
      body: StreamBuilder<List<Viaggio>>(
        stream: _viaggi,
        builder: (context, s) {
          final viaggi = s.data;
          if (viaggi == null) return const Center(child: CircularProgressIndicator());
          if (viaggi.isEmpty) {
            return ListView(
              children: [
                StatoVuoto(
                  icona: Icons.luggage_outlined,
                  testo: 'Nessun viaggio o evento',
                  spiegazione: 'Una vacanza, un matrimonio o un trasloco con il suo budget: le spese si '
                      'raccolgono con un\'etichetta e vedi quanto ti resta, anche giorno per giorno.',
                  azione: 'Crea un viaggio o un evento',
                  onAzione: () async {
                    final id = await apriEditorViaggio(context);
                    if (id != null && context.mounted) await apriViaggio(context, id);
                  },
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [for (final v in viaggi) _SchedaViaggio(v)],
          );
        },
      ),
    );
  }
}

class _SchedaViaggio extends StatefulWidget {
  const _SchedaViaggio(this.v);
  final Viaggio v;

  @override
  State<_SchedaViaggio> createState() => _SchedaViaggioState();
}

class _SchedaViaggioState extends State<_SchedaViaggio> {
  Stream<RiepilogoViaggio>? _riepilogo;
  Viaggio? _per;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _aggiorna();
  }

  @override
  void didUpdateWidget(covariant _SchedaViaggio old) {
    super.didUpdateWidget(old);
    _aggiorna();
  }

  void _aggiorna() {
    if (_per == widget.v && _riepilogo != null) return;
    _per = widget.v;
    _riepilogo = Servizi.of(context).archivio.viaggi.osservaRiepilogo(widget.v);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final testo = Theme.of(context).textTheme;
    final (icona, stato) = _stato(v, _oggi());
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => apriViaggio(context, v.id),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StreamBuilder<RiepilogoViaggio>(
            stream: _riepilogo,
            builder: (context, s) {
              final r = s.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(v.nome, style: testo.titleMedium)),
                      Icon(icona, size: 18),
                      const SizedBox(width: 4),
                      Text(stato, style: testo.labelMedium),
                    ],
                  ),
                  Text(periodoViaggio(v), style: testo.bodySmall),
                  if (r != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      v.budgetCent == null
                          ? 'Spesi ${euro(r.totaleCent)}'
                          : 'Spesi ${euro(r.totaleCent)} su ${euro(v.budgetCent!)}',
                      style: testo.bodyMedium,
                    ),
                    if (r.quotaBudget != null) ...[const SizedBox(height: 6), _Barra(r.quotaBudget!)],
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.quota);
  final double quota;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1),
        minHeight: 8,
        color: quota >= 1 ? schema.error : (quota >= 0.8 ? schema.tertiary : schema.primary),
        semanticsLabel: 'Budget usato',
        semanticsValue: '${(quota * 100).round()}%',
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Editor del viaggio
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Spesa fatta in viaggio
// ---------------------------------------------------------------------------

/// Viaggi ed eventi come pagina a se' (dalle scorciatoie del cruscotto).
Future<void> apriViaggi(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Viaggi ed eventi')),
      body: const PaginaViaggi(),
    ),
  ),
);
