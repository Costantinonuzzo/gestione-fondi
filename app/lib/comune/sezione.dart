import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Scelta tra tutti i conti, solo quelli personali e solo quelli di coppia.
/// Compare solo quando esiste uno spazio di coppia: senza, e' tutto personale.
class SceltaSezione extends StatefulWidget {
  const SceltaSezione({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsetsGeometry padding;

  @override
  State<SceltaSezione> createState() => _SceltaSezioneState();
}

class _SceltaSezioneState extends State<SceltaSezione> {
  Stream<List<Spazio>>? _spazi;
  Stream<Sezione>? _sezione;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _spazi ??= archivio.spazi();
    _sezione ??= archivio.sezione();
  }

  @override
  Widget build(BuildContext context) {
    final archivio = Servizi.of(context).archivio;
    return StreamBuilder<List<Spazio>>(
      stream: _spazi,
      builder: (context, spazi) => StreamBuilder<Sezione>(
        stream: _sezione,
        builder: (context, s) {
          final sezione = s.data;
          if (!spazi.hasData || sezione == null) return const SizedBox.shrink();
          final coppia = spazi.data!.where((x) => x.condiviso).firstOrNull;
          if (coppia == null) {
            // uscito dallo spazio di coppia: non restare su una sezione vuota
            if (sezione == Sezione.coppia) {
              WidgetsBinding.instance.addPostFrameCallback((_) => archivio.scegliSezione(Sezione.tutto));
            }
            return const SizedBox.shrink();
          }
          return Padding(
            padding: widget.padding,
            child: SegmentedButton<Sezione>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(
                  value: Sezione.tutto,
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  label: Text('Tutto'),
                ),
                const ButtonSegment(
                  value: Sezione.personale,
                  icon: Icon(Icons.person_outline),
                  label: Text('Personale'),
                  tooltip: 'Solo i tuoi conti personali: li vedi solo tu',
                ),
                ButtonSegment(
                  value: Sezione.coppia,
                  icon: const Icon(Icons.people_outline),
                  label: Text(coppia.nome),
                  tooltip: 'Solo i conti condivisi',
                ),
              ],
              selected: {sezione},
              onSelectionChanged: (v) => archivio.scegliSezione(v.first),
            ),
          );
        },
      ),
    );
  }
}

/// Mostra [child] solo nelle [sezioni] indicate.
class SoloInSezione extends StatefulWidget {
  const SoloInSezione({super.key, required this.sezioni, required this.child});
  final Set<Sezione> sezioni;
  final Widget child;

  @override
  State<SoloInSezione> createState() => _SoloInSezioneState();
}

class _SoloInSezioneState extends State<SoloInSezione> {
  Stream<Sezione>? _sezione;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sezione ??= Servizi.of(context).archivio.sezione();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Sezione>(
    stream: _sezione,
    builder: (context, s) =>
        s.hasData && widget.sezioni.contains(s.data) ? widget.child : const SizedBox.shrink(),
  );
}
