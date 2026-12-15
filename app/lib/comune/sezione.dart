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
          // sul telefono le icone non ci stanno: "Personale" andava a capo
          final stretto = MediaQuery.sizeOf(context).width < 420;
          return Padding(
            padding: widget.padding,
            child: SegmentedButton<Sezione>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: Sezione.tutto,
                  icon: stretto ? null : const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('Tutto'),
                ),
                ButtonSegment(
                  value: Sezione.personale,
                  icon: stretto ? null : const Icon(Icons.person_outline),
                  label: const Text('Personale'),
                  tooltip: 'Solo i tuoi conti personali: li vedi solo tu',
                ),
                ButtonSegment(
                  value: Sezione.coppia,
                  icon: stretto ? null : const Icon(Icons.people_outline),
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

/// La stessa scelta in piccolo, per la barra in alto delle aree principali
/// (Cruscotto, Movimenti, Analisi): una pastiglia con la sezione di adesso
/// che apre un menu. Compare solo quando esiste uno spazio di coppia.
class SceltaSezioneCompatta extends StatefulWidget {
  const SceltaSezioneCompatta({super.key});

  @override
  State<SceltaSezioneCompatta> createState() => _SceltaSezioneCompattaState();
}

class _SceltaSezioneCompattaState extends State<SceltaSezioneCompatta> {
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
            if (sezione == Sezione.coppia) {
              WidgetsBinding.instance.addPostFrameCallback((_) => archivio.scegliSezione(Sezione.tutto));
            }
            return const SizedBox.shrink();
          }
          final voci = <(Sezione, String, IconData, String)>[
            (Sezione.tutto, 'Tutto', Icons.account_balance_wallet_outlined, 'Tutti i conti che vedi'),
            (Sezione.personale, 'Personale', Icons.person_outline, 'Solo i tuoi conti: li vedi solo tu'),
            (Sezione.coppia, coppia.nome, Icons.people_outline, 'Solo i conti condivisi'),
          ];
          final scelta = voci.firstWhere((v) => v.$1 == sezione);
          final schema = Theme.of(context).colorScheme;
          final testo = Theme.of(context).textTheme;
          return PopupMenuButton<Sezione>(
            tooltip: 'Quali conti guardare: ora ${scelta.$2}',
            initialValue: sezione,
            onSelected: archivio.scegliSezione,
            position: PopupMenuPosition.under,
            itemBuilder: (context) => [
              for (final (valore, nome, icona, spiegazione) in voci)
                PopupMenuItem<Sezione>(
                  value: valore,
                  child: Row(
                    children: [
                      Icon(icona, size: 20, color: schema.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(spiegazione, style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      if (valore == sezione) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.check, size: 20, color: schema.primary),
                      ],
                    ],
                  ),
                ),
            ],
            // 48 punti da toccare, pastiglia da 36
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                widthFactor: 1,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  decoration: BoxDecoration(
                    color: schema.secondaryContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(scelta.$3, size: 18, color: schema.onSecondaryContainer),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          scelta.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: testo.labelLarge?.copyWith(color: schema.onSecondaryContainer),
                        ),
                      ),
                      Icon(Icons.arrow_drop_down, color: schema.onSecondaryContainer),
                    ],
                  ),
                ),
              ),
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
