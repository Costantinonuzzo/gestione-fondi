import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';

/// Scelte di inflazione proposte: obiettivo BCE, inflazione di fondo e ultimo dato ISTAT.
final sceltaInflazione = <(String, double)>[
  ('${_percento(inflazioneObiettivoBce)} obiettivo BCE', inflazioneObiettivoBce),
  (
    '${_percento(inflazioneDiFondoIstat)} di fondo (ISTAT, $inflazioneIstatAggiornataAl)',
    inflazioneDiFondoIstat,
  ),
  ('${_percento(inflazioneUltimaIstat)} ultimo dato ISTAT', inflazioneUltimaIstat),
];

/// Dove arrivano i soldi fra 1, 3, 5 e 10 anni: con gli interessi (al netto
/// della ritenuta, composti ogni mese) e a prezzi di oggi, tolta l'inflazione.
class CardProiezione extends StatefulWidget {
  const CardProiezione({
    super.key,
    required this.capitaleCent,
    this.versamentoMensileCent = 0,
    this.tassoLordo = 0,
    this.titolo = 'Fra 1, 3, 5 e 10 anni',
    this.notaTasso,
    this.versamentoModificabile = true,
    this.versamentoMassimoCent = 200000,
  });

  /// Da dove si parte.
  final int capitaleCent;

  /// Quanto si aggiunge ogni mese (il cursore parte da qui).
  final int versamentoMensileCent;

  /// Tasso lordo annuo in percentuale (0 = conto senza interessi).
  final double tassoLordo;
  final String titolo;

  /// Da dove viene il tasso ("piano Metal", "nessun interesse").
  final String? notaTasso;
  final bool versamentoModificabile;
  final int versamentoMassimoCent;

  @override
  State<CardProiezione> createState() => _CardProiezioneState();
}

class _CardProiezioneState extends State<CardProiezione> {
  late int _versamento = widget.versamentoMensileCent;
  double _inflazione = inflazioneObiettivoBce;

  @override
  void didUpdateWidget(CardProiezione vecchio) {
    super.didUpdateWidget(vecchio);
    if (vecchio.versamentoMensileCent != widget.versamentoMensileCent) {
      _versamento = widget.versamentoMensileCent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final punti = proiettaRisparmio(
      capitaleCent: widget.capitaleCent,
      versamentoMensileCent: _versamento,
      tassoLordo: widget.tassoLordo,
      inflazione: _inflazione,
    );
    final reale = rendimentoReale(widget.tassoLordo, inflazione: _inflazione);
    final massimo = _versamento > widget.versamentoMassimoCent ? _versamento : widget.versamentoMassimoCent;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final intestazione = testo.labelMedium?.copyWith(color: schema.onSurfaceVariant);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.titolo, style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Partendo da ${euro(widget.capitaleCent)}'
              '${_versamento > 0 ? ' e mettendo da parte ${euro(_versamento)} al mese' : ''}, '
              '${widget.tassoLordo > 0 ? 'al ${_percento(widget.tassoLordo)} lordo${widget.notaTasso == null ? '' : ' (${widget.notaTasso})'}' : 'senza interessi${widget.notaTasso == null ? '' : ' (${widget.notaTasso})'}'}.',
              style: testo.bodySmall,
            ),
            if (widget.versamentoModificabile) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(child: Text('Versamento al mese')),
                  Text(euro(_versamento), style: cifre),
                ],
              ),
              Slider(
                value: _versamento.toDouble(),
                max: massimo.toDouble(),
                divisions: massimo ~/ 1000 == 0 ? 1 : massimo ~/ 1000,
                label: euro(_versamento),
                onChanged: (v) => setState(() => _versamento = (v / 1000).round() * 1000),
              ),
            ],
            const SizedBox(height: 4),
            Text('Inflazione', style: intestazione),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (nome, valore) in sceltaInflazione)
                  ChoiceChip(
                    label: Text(nome),
                    selected: _inflazione == valore,
                    onSelected: (_) => setState(() => _inflazione = valore),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      _cella(Text('Fra', style: intestazione)),
                      _cella(Text('Versato', style: intestazione)),
                      _cella(Text('Sul conto', style: intestazione)),
                      _cella(Text('Interessi netti', style: intestazione)),
                      _cella(Text('Vale, a prezzi di oggi', style: intestazione)),
                    ],
                  ),
                  for (final p in punti)
                    TableRow(
                      children: [
                        _cella(Text(p.anni == 1 ? '1 anno' : '${p.anni} anni', style: cifre)),
                        _cella(Text(euro(p.versatoCent), style: cifre)),
                        _cella(Text(euro(p.capitaleCent), style: cifre)),
                        _cella(Text('+${euro(p.interessiNettiCent)}', style: cifre)),
                        _cella(
                          Text(
                            euro(p.valoreRealeCent),
                            style: cifre?.copyWith(color: p.cresceDavvero ? schema.primary : schema.error),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Rendimento reale: ${_conSegno(reale)} l\'anno '
              '(${_percento(widget.tassoLordo)} lordo meno la ritenuta del 26%, tolta l\'inflazione del ${_percento(_inflazione)}). '
              '${reale < 0 ? 'Con questi prezzi i soldi fermi perdono potere d\'acquisto: fra 10 anni con ${euro(punti.last.capitaleCent)} si compra quanto oggi con ${euro(punti.last.valoreRealeCent)}.' : 'I soldi crescono anche a prezzi di oggi.'} '
              'Gli interessi sono composti ogni mese; l\'inflazione è un\'ipotesi: quella vera la decide il futuro.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  static Widget _cella(Widget w) => Padding(padding: const EdgeInsets.fromLTRB(0, 4, 16, 4), child: w);
}

String _percento(double x) =>
    '${x.toStringAsFixed(x == x.roundToDouble() ? 0 : (x * 10 == (x * 10).roundToDouble() ? 1 : 2)).replaceAll('.', ',')}%';
String _conSegno(double x) => '${x >= 0 ? '+' : '-'}${x.abs().toStringAsFixed(2).replaceAll('.', ',')}%';
