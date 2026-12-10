import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/servizi.dart';

/// Apre le domande del fondo emergenza su misura e salva le risposte.
/// [variabilita] e' quanto cambiano le entrate da un mese all'altro (dai dati).
Future<bool> apriFondoSuMisura(BuildContext context, {double? variabilita}) async {
  final archivio = Servizi.of(context).archivio;
  final attuale = await archivio.fondoEmergenza.profilo();
  if (!context.mounted) return false;
  final scelto = await showDialog<ProfiloFondo>(
    context: context,
    builder: (_) => _DialogoFondo(attuale, variabilita: variabilita),
  );
  if (scelto == null) return false;
  await archivio.fondoEmergenza.salvaProfilo(scelto);
  return true;
}

class _DialogoFondo extends StatefulWidget {
  const _DialogoFondo(this.iniziale, {this.variabilita});
  final ProfiloFondo iniziale;
  final double? variabilita;

  @override
  State<_DialogoFondo> createState() => _DialogoFondoState();
}

class _DialogoFondoState extends State<_DialogoFondo> {
  late bool? _stabile = widget.iniziale.lavoroStabile;
  late bool? _dueRedditi = widget.iniziale.dueRedditi;
  late bool? _aCarico = widget.iniziale.personeACarico;
  late bool? _fissePesanti = widget.iniziale.speseFissePesanti;

  ProfiloFondo get _profilo => ProfiloFondo(
    lavoroStabile: _stabile,
    dueRedditi: _dueRedditi,
    personeACarico: _aCarico,
    speseFissePesanti: _fissePesanti,
    variabilitaEntrate: widget.variabilita,
  );

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final f = calcolaFondoSuMisura(_profilo);
    final variabilita = widget.variabilita;
    return AlertDialog(
      title: const Text('Fondo emergenza su misura'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Quattro domande per capire quanti mesi di spese tenere da parte: da 3 a 9. '
                'Le risposte restano su questo dispositivo.',
              ),
              const SizedBox(height: 12),
              _Domanda(
                'Le tue entrate sono garantite?',
                nota: variabilita == null
                    ? 'Sì con un contratto a tempo indeterminato o la pensione; no se a termine, partita IVA o saltuario.'
                    : 'Dai tuoi movimenti le entrate cambiano del ${(variabilita * 100).round()}% da un mese all\'altro. '
                          'Sì con un contratto a tempo indeterminato o la pensione.',
                valore: _stabile,
                onChanged: (v) => setState(() => _stabile = v),
              ),
              _Domanda(
                'In casa entrano due redditi?',
                valore: _dueRedditi,
                onChanged: (v) => setState(() => _dueRedditi = v),
              ),
              _Domanda(
                'Hai figli o altre persone a carico?',
                valore: _aCarico,
                onChanged: (v) => setState(() => _aCarico = v),
              ),
              _Domanda(
                'Mutuo, affitto e spese fisse pesano più della metà delle entrate?',
                valore: _fissePesanti,
                onChanged: (v) => setState(() => _fissePesanti = v),
              ),
              const Divider(height: 24),
              Text(
                f.suMisura ? 'Per te: ${f.mesi} mesi di spese essenziali' : 'Senza risposte: tra 3 e 6 mesi',
                style: testo.titleMedium,
              ),
              const SizedBox(height: 4),
              for (final m in f.motivi) Text('• $m', style: testo.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        if (!widget.iniziale.senzaRisposte)
          TextButton(
            onPressed: () => Navigator.pop(context, const ProfiloFondo()),
            child: const Text('Azzera le risposte'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, _profilo), child: const Text('Salva')),
      ],
    );
  }
}

class _Domanda extends StatelessWidget {
  const _Domanda(this.testo, {required this.valore, required this.onChanged, this.nota});
  final String testo;
  final String? nota;
  final bool? valore;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    final stile = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(testo, style: stile.bodyLarge),
          if (nota != null) Text(nota!, style: stile.bodySmall),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Sì')),
              ButtonSegment(value: false, label: Text('No')),
            ],
            emptySelectionAllowed: true,
            selected: {?valore},
            onSelectionChanged: (s) => onChanged(s.isEmpty ? null : s.first),
          ),
        ],
      ),
    );
  }
}
