import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';

/// Dal lordo annuo al netto in busta paga (o il contrario). Restituisce il
/// calcolo scelto con "Usa questo netto", null se chiuso.
Future<CalcoloNetto?> apriLordoNetto(BuildContext context, {int? ralCent, int? nettoMensileCent}) =>
    showDialog<CalcoloNetto>(
      context: context,
      builder: (_) => _DialogoLordoNetto(ralCent: ralCent, nettoMensileCent: nettoMensileCent),
    );

class _DialogoLordoNetto extends StatefulWidget {
  const _DialogoLordoNetto({this.ralCent, this.nettoMensileCent});
  final int? ralCent;
  final int? nettoMensileCent;

  @override
  State<_DialogoLordoNetto> createState() => _DialogoLordoNettoState();
}

class _DialogoLordoNettoState extends State<_DialogoLordoNetto> {
  late bool _dalNetto = widget.ralCent == null && widget.nettoMensileCent != null;
  late final _campo = TextEditingController(
    text: _dalNetto
        ? formattaEuro(widget.nettoMensileCent!, simbolo: '').trim()
        : widget.ralCent == null
        ? ''
        : formattaEuro(widget.ralCent!, simbolo: '').trim(),
  );
  int _mensilita = 13;
  bool _determinato = false;
  double _addizionali = addizionaliTipiche;
  String? _errore;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  /// Il calcolo per quello che e' scritto, null se il campo non e' un importo.
  CalcoloNetto? get _calcolo {
    final int cent;
    try {
      cent = centesimiDigitati(_campo.text).abs();
    } on FormatException {
      return null;
    }
    if (cent == 0) return null;
    final ral = _dalNetto
        ? lordoPerNetto(
            cent,
            mensilita: _mensilita,
            tempoDeterminato: _determinato,
            addizionali: _addizionali,
          )
        : cent;
    return calcolaNettoDipendente(
      ral,
      mensilita: _mensilita,
      tempoDeterminato: _determinato,
      addizionali: _addizionali,
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final c = _calcolo;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget riga(String nome, int cent, {bool negativo = false, bool forte = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(nome, style: forte ? testo.titleSmall : null)),
          Text(
            '${negativo ? '-' : ''}${euro(cent)}',
            style: forte ? cifre?.copyWith(fontWeight: FontWeight.w600) : cifre,
          ),
        ],
      ),
    );
    return AlertDialog(
      title: const Text('Stipendio: dal lordo al netto'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Scrivo il lordo annuo')),
                  ButtonSegment(value: true, label: Text('Scrivo il netto al mese')),
                ],
                selected: {_dalNetto},
                onSelectionChanged: (s) => setState(() {
                  _dalNetto = s.first;
                  _campo.text = '';
                  _errore = null;
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _campo,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _dalNetto ? 'Netto al mese (€)' : 'Retribuzione annua lorda, RAL (€)',
                  helperText: _dalNetto
                      ? 'Quanto arriva in busta paga in un mese normale.'
                      : 'La cifra scritta nel contratto, prima di contributi e tasse.',
                  errorText: _errore,
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 13, label: Text('13 mensilità')),
                      ButtonSegment(value: 14, label: Text('14 mensilità')),
                    ],
                    selected: {_mensilita},
                    onSelectionChanged: (s) => setState(() => _mensilita = s.first),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('Indeterminato')),
                      ButtonSegment(value: true, label: Text('A termine')),
                    ],
                    selected: {_determinato},
                    onSelectionChanged: (s) => setState(() => _determinato = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(child: Text('Addizionali regionale e comunale')),
                  Text('${_addizionali.toStringAsFixed(1).replaceAll('.', ',')}%', style: cifre),
                ],
              ),
              Slider(
                value: _addizionali,
                max: 4,
                divisions: 40,
                label: '${_addizionali.toStringAsFixed(1).replaceAll('.', ',')}%',
                onChanged: (v) => setState(() => _addizionali = v),
              ),
              Text(
                'Cambiano da regione a regione (da circa 1,2% a oltre 3%) e da comune a comune: '
                'le trovi nella tua busta paga.',
                style: testo.bodySmall,
              ),
              const Divider(height: 24),
              if (c == null)
                Text(
                  _dalNetto
                      ? 'Scrivi il netto al mese per vedere il lordo.'
                      : 'Scrivi il lordo per vedere il netto.',
                  style: testo.bodySmall,
                )
              else ...[
                Text(
                  _dalNetto
                      ? 'Serve una RAL di circa ${euro(c.ralCent)}'
                      : 'Netto al mese: circa ${euro(c.nettoMensileCent)}',
                  style: testo.titleMedium?.copyWith(color: schema.primary),
                ),
                const SizedBox(height: 8),
                riga('Lordo annuo', c.ralCent),
                riga(
                  'Contributi INPS (${_perc(aliquotaContributiDipendente * 100)})',
                  c.contributiCent,
                  negativo: true,
                ),
                riga('Imponibile', c.imponibileCent),
                riga('IRPEF lorda', c.irpefLordaCent, negativo: true),
                riga('Detrazione per lavoro dipendente', c.detrazioneLavoroCent),
                if (c.ulterioreDetrazioneCent > 0)
                  riga('Taglio del cuneo: ulteriore detrazione', c.ulterioreDetrazioneCent),
                if (c.bonusCent > 0) riga('Taglio del cuneo: somma non tassata', c.bonusCent),
                if (c.trattamentoIntegrativoCent > 0)
                  riga('Trattamento integrativo', c.trattamentoIntegrativoCent),
                riga('Addizionali (${_perc(c.addizionali)})', c.addizionaliCent, negativo: true),
                riga('Netto annuo', c.nettoAnnuoCent, forte: true),
                riga('Netto al mese (${c.mensilita} mensilità)', c.nettoMensileCent, forte: true),
                const SizedBox(height: 8),
                Text(
                  'Del lordo non arriva il ${(c.trattenutaEffettiva * 100).round()}%; l\'ultimo euro guadagnato '
                  'è tassato al ${(c.aliquotaMarginale * 100).round()}%. Stima con le regole $annoIrpef '
                  '(IRPEF al 23% fino a 28.000 €, 33% fino a 50.000 €, 43% oltre) per un anno intero di lavoro, '
                  'senza familiari a carico né altre detrazioni: la busta paga vera può cambiare di qualche decina di euro.',
                  style: testo.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        FilledButton(
          onPressed: c == null
              ? () => setState(() => _errore = 'Importo non valido')
              : () => Navigator.pop(context, c),
          child: const Text('Usa questo netto'),
        ),
      ],
    );
  }
}

String _perc(double x) =>
    '${x.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '').replaceAll('.', ',')}%';
