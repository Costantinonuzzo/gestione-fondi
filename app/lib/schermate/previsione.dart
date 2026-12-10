import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/tema.dart';
import '../comune/moduli.dart';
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
    final schema = Theme.of(context).colorScheme;
    return StreamBuilder<List<PrevisioneSpazio>>(
      stream: _dati,
      builder: (context, s) {
        final elenco = s.data;
        if (elenco == null || elenco.isEmpty) return const SizedBox.shrink();
        final tutti = elenco.first;
        final avvisi = [for (final p in elenco.skip(elenco.length > 1 ? 1 : 0)) ?avvisoPrevisione(p)];
        final v = tutti.previsione;
        return RigaModulo(
          icona: Icons.event_note_outlined,
          colore: avvisi.isEmpty ? ColoriApp.of(context).blu : schema.error,
          titolo: 'A fine ${_mese.format(v.al)}: ${euro(v.saldoFinaleCent)} previsti',
          sottotitolo: [
            if (v.conFascia) 'Di solito tra ${euro(v.saldoFinaleBassoCent)} e ${euro(v.saldoFinaleAltoCent)}',
            if (elenco.length > 1)
              elenco.skip(1).map((p) => '${p.nome} ${euro(p.previsione.saldoFinaleCent)}').join(' · '),
            ...avvisi,
          ].join('\n'),
          coloreSottotitolo: avvisi.isEmpty ? null : schema.error,
          onTap: () => apriPrevisione(context),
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
  final _accuratezze = <String?, Future<AccuratezzaPrevisione?>>{};
  int _scelta = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.previsione.osserva();
  }

  Future<AccuratezzaPrevisione?> _accuratezza(BuildContext context, String? tipoSpazio) =>
      _accuratezze[tipoSpazio] ??= Servizi.of(context).archivio.previsione
          .accuratezza(tipoSpazio: tipoSpazio);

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
                  showSelectedIcon: false,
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
      if (v.conFascia)
        Text(
          'Di solito tra ${euro(v.saldoFinaleBassoCent)} e ${euro(v.saldoFinaleAltoCent)}: dipende da quanto '
          'ballano le spese di tutti i giorni (${euro(v.scartoGiornalieroCent!)} al giorno, in più o in meno).',
          style: testo.bodyMedium,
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
                    : 'Circa ${euro(-v.spesaGiornalieraStagionaleCent!)} al giorno per ${v.giorniRimanenti} giorni '
                          '(media recente${v.conStagione ? ' ${v.fattoreStagionale > 1 ? 'alzata' : 'abbassata'} '
                                    'del ${((v.fattoreStagionale - 1).abs() * 100).round()}% perché a '
                                    '${nomeMese(v.oggi.month)} di solito spendi ${v.fattoreStagionale > 1 ? 'di più' : 'di meno'}' : ''}, '
                          'senza le scadenze)',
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
                fascia: v.conFascia
                    ? FasciaLinee(
                        'Di solito',
                        p.suiGiorniDelMese(v.andamentoBasso),
                        p.suiGiorniDelMese(v.andamentoAlto),
                        colori.serie2,
                      )
                    : null,
                altezza: 220,
              ),
            ],
          ),
        ),
      ),
      FutureBuilder<AccuratezzaPrevisione?>(
        future: _accuratezza(context, p.tipoSpazio),
        builder: (context, s) {
          final a = s.data;
          if (a == null) return const SizedBox.shrink();
          final scarto = a.scartoSulleUscite;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Com\'è andata a ${_mese.format(a.mese)}', style: testo.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'Il 1° ${_mese.format(a.mese)} la previsione diceva ${euro(a.previstoCent)} a fine mese'
                    '${a.bassoCent != a.altoCent ? ' (tra ${euro(a.bassoCent)} e ${euro(a.altoCent)})' : ''}; '
                    'il mese è finito a ${euro(a.realeCent)}: '
                    '${a.scartoCent == 0 ? 'esatto.' : '${a.scartoCent > 0 ? 'meglio' : 'peggio'} di ${euro(a.scartoCent.abs())}'
                              '${scarto == null ? '.' : ', il ${(scarto * 100).round()}% delle uscite del mese.'}'}'
                    '${a.dentroLaFascia
                        ? ' Dentro la fascia.'
                        : a.bassoCent != a.altoCent
                        ? ' Fuori dalla fascia.'
                        : ''}',
                    style: testo.bodyMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Rifatta oggi con il saldo di quel giorno, le scadenze come erano allora e le spese di tutti i '
                    'giorni dei 90 giorni prima.',
                    style: testo.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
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
