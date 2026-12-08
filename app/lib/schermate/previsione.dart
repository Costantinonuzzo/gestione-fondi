import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/previsione.dart';
import '../dati/servizi.dart';

Future<void> apriPrevisione(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrevisioneFineMese()));

final _giornoMese = DateFormat('d MMMM', 'it_IT');
final _mese = DateFormat('MMMM', 'it_IT');

/// Avviso se il saldo previsto scende sotto zero prima della fine del mese.
String? avvisoPrevisione(PrevisioneSpazio p) {
  final m = p.previsione.minimo;
  if (m.saldoCent >= 0) return null;
  return 'Il ${_giornoMese.format(m.giorno)} il saldo previsto scende a ${euro(m.saldoCent)}';
}

/// Riquadro del cruscotto: saldo previsto a fine mese per tutti i conti e per spazio.
class RiquadroPrevisione extends StatefulWidget {
  const RiquadroPrevisione({super.key});

  @override
  State<RiquadroPrevisione> createState() => _RiquadroPrevisioneState();
}

class _RiquadroPrevisioneState extends State<RiquadroPrevisione> {
  Stream<List<PrevisioneSpazio>>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.previsione.osserva();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return StreamBuilder<List<PrevisioneSpazio>>(
      stream: _dati,
      builder: (context, s) {
        final elenco = s.data;
        if (elenco == null || elenco.isEmpty) return const SizedBox.shrink();
        final tutti = elenco.first;
        final avvisi = [for (final p in elenco.skip(elenco.length > 1 ? 1 : 0)) ?avvisoPrevisione(p)];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.event_note_outlined),
            title: Text(
              'A fine ${_mese.format(tutti.previsione.al)}: ${euro(tutti.previsione.saldoFinaleCent)} previsti',
            ),
            subtitle: Text(
              [
                if (elenco.length > 1)
                  elenco.skip(1).map((p) => '${p.nome} ${euro(p.previsione.saldoFinaleCent)}').join(' · '),
                ...avvisi,
              ].join('\n'),
              style: avvisi.isEmpty ? null : testo.bodyMedium?.copyWith(color: schema.error),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => apriPrevisione(context),
          ),
        );
      },
    );
  }
}

/// Saldo previsto a fine mese: scadenze ancora da pagare, entrate fisse attese
/// e spese variabili stimate.
class PrevisioneFineMese extends StatefulWidget {
  const PrevisioneFineMese({super.key});

  @override
  State<PrevisioneFineMese> createState() => _PrevisioneFineMeseState();
}

class _PrevisioneFineMeseState extends State<PrevisioneFineMese> {
  Stream<List<PrevisioneSpazio>>? _dati;
  int _scelta = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.previsione.osserva();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Previsione di fine mese')),
      body: StreamBuilder<List<PrevisioneSpazio>>(
        stream: _dati,
        builder: (context, s) {
          final elenco = s.data;
          if (elenco == null) return const Center(child: CircularProgressIndicator());
          if (elenco.isEmpty) {
            return const Center(child: Text('Aggiungi un conto per vedere la previsione.'));
          }
          final i = _scelta.clamp(0, elenco.length - 1);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (elenco.length > 1) ...[
                SegmentedButton<int>(
                  segments: [
                    for (final (k, p) in elenco.indexed) ButtonSegment(value: k, label: Text(p.nome)),
                  ],
                  selected: {i},
                  onSelectionChanged: (v) => setState(() => _scelta = v.first),
                ),
                const SizedBox(height: 16),
              ],
              ..._dettaglio(context, elenco[i]),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _dettaglio(BuildContext context, PrevisioneSpazio p) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriGrafici.of(context);
    final v = p.previsione;
    final cifre = testo.bodyLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final avviso = avvisoPrevisione(p);

    Widget riga(String etichetta, int cent, {String? nota, bool segno = true}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etichetta, style: testo.bodyLarge),
                if (nota != null) Text(nota, style: testo.bodySmall),
              ],
            ),
          ),
          Text('${segno && cent > 0 ? '+' : ''}${euro(cent)}', style: cifre),
        ],
      ),
    );

    return [
      Text('Saldo previsto al ${_giornoMese.format(v.al)}', style: testo.titleMedium),
      Text(
        euro(v.saldoFinaleCent),
        style: testo.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      if (avviso != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: schema.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$avviso: conviene spostare dei soldi prima di quel giorno.',
                  style: testo.bodyMedium?.copyWith(color: schema.error),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              riga('Saldo di oggi', v.saldoOggiCent, segno: false),
              riga('Scadenze da pagare', v.usciteFisseCent),
              riga('Entrate fisse attese', v.entrateFisseCent),
              riga(
                'Spese variabili stimate',
                v.speseVariabiliCent,
                nota: v.spesaGiornalieraCent == null
                    ? 'Servono almeno due settimane di movimenti per stimarle'
                    : 'Circa ${euro(-v.spesaGiornalieraCent!)} al giorno per ${v.giorniRimanenti} giorni '
                          '(media recente, senza le scadenze)',
              ),
              const Divider(),
              riga('Previsto a fine mese', v.saldoFinaleCent, segno: false),
            ],
          ),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Il mese giorno per giorno', style: testo.titleMedium),
              const SizedBox(height: 12),
              LineeSaldi(
                giorni: p.giorniMese,
                serie: [
                  SerieLinea('Saldo reale', p.realeMese, colori.serie1),
                  SerieLinea('Previsto', p.previstoMese, colori.serie2),
                ],
                altezza: 220,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text('In arrivo fino a fine mese', style: testo.titleMedium),
      if (v.voci.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nessuna scadenza da pagare.')),
      for (final voce in v.voci)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(voce.importoCent > 0 ? Icons.south_west : Icons.north_east),
          title: Text(voce.nome),
          subtitle: Text(voce.inRitardo ? 'In ritardo: il pagamento non risulta ancora' : data(voce.data)),
          trailing: Text(
            '${voce.importoCent > 0 ? '+' : ''}${euro(voce.importoCent)}',
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      if (!p.entrateFisse)
        Card(
          color: schema.secondaryContainer,
          child: const ListTile(
            leading: Icon(Icons.lightbulb_outline),
            title: Text('Aggiungi lo stipendio tra le scadenze'),
            subtitle: Text(
              'Le entrate che non sono tra le scadenze non entrano nella previsione, '
              'come i trasferimenti tra i vostri conti.',
            ),
          ),
        ),
    ];
  }
}
