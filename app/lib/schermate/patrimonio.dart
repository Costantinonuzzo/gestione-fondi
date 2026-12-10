import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/servizi.dart';
import '../dati/sottoconti.dart' show ArchivioSottoconti;
import 'conto_deposito.dart';
import 'contanti.dart';
import 'investimenti.dart';
import 'mutuo.dart';

Future<void> apriPatrimonio(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Patrimonio()));

DateTime _oggi() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Variazione con segno e freccia: il colore resta quello del testo.
class Variazione extends StatelessWidget {
  const Variazione(this.centesimi, this.periodo, {super.key, this.stile});
  final int centesimi;
  final String periodo;
  final TextStyle? stile;

  @override
  Widget build(BuildContext context) {
    final segno = centesimi > 0 ? '+' : '';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          centesimi > 0
              ? Icons.trending_up
              : centesimi < 0
              ? Icons.trending_down
              : Icons.trending_flat,
          size: 18,
        ),
        const SizedBox(width: 4),
        Flexible(child: Text('$segno${euro(centesimi)} $periodo', style: stile)),
      ],
    );
  }
}

/// Riquadro del cruscotto: patrimonio di oggi, variazione nel mese, andamento di 3 mesi.
class RiquadroPatrimonio extends StatefulWidget {
  const RiquadroPatrimonio({super.key});

  @override
  State<RiquadroPatrimonio> createState() => _RiquadroPatrimonioState();
}

class _RiquadroPatrimonioState extends State<RiquadroPatrimonio> {
  Stream<AndamentoSaldi>? _andamento;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final oggi = _oggi();
    _andamento ??= Servizi.of(context).archivio.patrimonio
        .andamento(dal: DateTime(oggi.year, oggi.month - 3, oggi.day + 1), al: oggi);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriGrafici.of(context);
    return StreamBuilder<AndamentoSaldi>(
      stream: _andamento,
      builder: (context, s) {
        final a = s.data;
        if (a == null || a.attuale == null) return const SizedBox.shrink();
        final oggi = _oggi();
        final meseFa = a.totaleAl(DateTime(oggi.year, oggi.month - 1, oggi.day));
        return Card(
          child: InkWell(
            onTap: () => apriPatrimonio(context),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Patrimonio netto', style: testo.titleMedium)),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    euro(a.attuale!),
                    style: testo.headlineMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                  if (meseFa != null)
                    Variazione(a.attuale! - meseFa, 'rispetto a un mese fa', stile: testo.bodyMedium),
                  const SizedBox(height: 12),
                  LineeSaldi(
                    giorni: a.giorni,
                    serie: [SerieLinea('Patrimonio', a.totale, colori.serie1, area: true)],
                    altezza: 140,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Patrimonio netto e andamento dei saldi, per periodo.
class Patrimonio extends StatefulWidget {
  const Patrimonio({super.key});

  @override
  State<Patrimonio> createState() => _PatrimonioState();
}

class _PatrimonioState extends State<Patrimonio> {
  int _mesi = 6;
  Stream<AndamentoSaldi>? _andamento;

  static const _periodi = {1: '1 mese', 3: '3 mesi', 6: '6 mesi', 12: '12 mesi'};

  void _carica() {
    final oggi = _oggi();
    _andamento = Servizi.of(context).archivio.patrimonio
        .andamento(dal: DateTime(oggi.year, oggi.month - _mesi, oggi.day + 1), al: oggi);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_andamento == null) _carica();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Patrimonio netto')),
      body: StreamBuilder<AndamentoSaldi>(
        stream: _andamento,
        builder: (context, s) {
          final a = s.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final e in _periodi.entries) ButtonSegment(value: e.key, label: Text(e.value)),
                ],
                selected: {_mesi},
                onSelectionChanged: (v) => setState(() {
                  _mesi = v.first;
                  _carica();
                }),
              ),
              const SizedBox(height: 16),
              if (a == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (a.attuale == null)
                const Text('Aggiungi un conto o importa un estratto conto per vedere il patrimonio.')
              else
                ..._contenuto(context, a),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _contenuto(BuildContext context, AndamentoSaldi a) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriGrafici.of(context);
    final gruppi = a.perGruppo();
    final periodo = 'in ${_periodi[_mesi]}';
    final dueSpazi = a.conti.any((c) => c.condiviso) && a.conti.any((c) => !c.condiviso);
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return [
      Text(
        euro(a.attuale!),
        style: testo.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      if (a.variazione != null) Variazione(a.variazione!, periodo, stile: testo.bodyLarge),
      if (gruppi.length > 1) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                for (final e in gruppi.entries)
                  ListTile(
                    dense: true,
                    leading: Icon(_iconaGruppo(e.key)),
                    title: Text(e.key.nome),
                    trailing: Text(euro(e.value), style: cifre),
                  ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Andamento', style: testo.titleMedium),
              const SizedBox(height: 12),
              LineeSaldi(
                giorni: a.giorni,
                serie: [SerieLinea('Patrimonio', a.totale, colori.serie1, area: true)],
              ),
            ],
          ),
        ),
      ),
      const ProiezionePatrimonioCard(),
      if (dueSpazi)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Di coppia e personale', style: testo.titleMedium),
                const SizedBox(height: 12),
                LineeSaldi(
                  giorni: a.giorni,
                  serie: [
                    SerieLinea('Di coppia', a.condiviso, colori.serie1),
                    SerieLinea('Personale', a.personale, colori.serie2),
                  ],
                  altezza: 200,
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 8),
      Text('Saldi dei conti', style: testo.titleMedium),
      const SizedBox(height: 4),
      for (final c in a.conti)
        Card(
          child: ListTile(
            onTap: ArchivioSottoconti.tipi.contains(c.tipo)
                ? () => apriContoDeposito(context, c.id)
                : c.tipo == 'prestito'
                ? () => apriMutuo(context, c.id)
                : c.tipo == 'investimenti'
                ? () => apriInvestimenti(context, c.id)
                : c.tipo == 'contanti'
                ? () => apriContanti(context, c.id)
                : null,
            leading: Icon(iconaConto(c.tipo)),
            title: Text(c.nome),
            subtitle: Text(
              [
                c.condiviso ? 'di coppia' : 'personale',
                if (tipiNonLiquidi.contains(c.tipo))
                  gruppoConto(c.tipo, a.saldoAttuale(c)).nome.toLowerCase(),
                if (a.variazioneConto(c.id) case final v?) '${v > 0 ? '+' : ''}${euro(v)} $periodo',
              ].join(' · '),
            ),
            trailing: tipiNonLiquidi.contains(c.tipo)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(euro(a.saldoAttuale(c)), style: cifre),
                      IconButton(
                        tooltip: 'Aggiorna valore',
                        icon: const Icon(Icons.edit_note),
                        onPressed: () => aggiornaValoreConto(
                          context,
                          accountId: c.id,
                          nome: c.nome,
                          saldoCent: a.saldoAttuale(c),
                        ),
                      ),
                    ],
                  )
                : Text(euro(a.saldoAttuale(c)), style: cifre),
          ),
        ),
      const SizedBox(height: 8),
      Text(
        'Il saldo di ogni conto parte dal saldo di partenza e somma i movimenti registrati. Prima di quella '
        'data, nel totale vale il saldo di partenza. Per aggiungere casa, auto, investimenti o un mutuo crea '
        'un conto di tipo "Investimenti e beni" o "Prestito, mutuo o debito".',
        style: testo.bodySmall,
      ),
    ];
  }
}

IconData _iconaGruppo(GruppoPatrimonio g) => switch (g) {
  GruppoPatrimonio.liquidita => Icons.account_balance_wallet_outlined,
  GruppoPatrimonio.investimenti => Icons.trending_up,
  GruppoPatrimonio.crediti => Icons.call_made,
  GruppoPatrimonio.debiti => Icons.request_quote_outlined,
};

/// Patrimonio previsto tra 3, 6 e 12 mesi al ritmo degli ultimi 6 mesi.
class ProiezionePatrimonioCard extends StatefulWidget {
  const ProiezionePatrimonioCard({super.key});

  @override
  State<ProiezionePatrimonioCard> createState() => _ProiezionePatrimonioCardState();
}

class _ProiezionePatrimonioCardState extends State<ProiezionePatrimonioCard> {
  Stream<AndamentoSaldi>? _andamento;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final oggi = _oggi();
    _andamento ??= Servizi.of(context).archivio.patrimonio
        .andamento(dal: DateTime(oggi.year, oggi.month, oggi.day - 180), al: oggi);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return StreamBuilder<AndamentoSaldi>(
      stream: _andamento,
      builder: (context, s) {
        final a = s.data;
        final p = a == null ? null : proiettaPatrimonio(giorni: a.giorni, totale: a.totale, oggi: _oggi());
        if (p == null) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Se continui così', style: testo.titleMedium),
                const SizedBox(height: 4),
                Variazione(
                  p.alMeseCent,
                  'al mese in media negli ultimi ${(p.giorniUsati / 30.44).round()} mesi',
                ),
                const SizedBox(height: 8),
                for (final (d, v) in p.punti)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text('${nomeMese(d.month)} ${d.year}')),
                        Text(euro(v), style: cifre),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'Stima con l\'andamento del patrimonio degli ultimi mesi: non tiene conto di spese o entrate '
                  'straordinarie future.',
                  style: testo.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
