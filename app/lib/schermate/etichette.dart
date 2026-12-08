import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/etichette.dart';
import '../dati/servizi.dart';

/// Etichette del movimento, con aggiunta e rimozione.
class SezioneEtichette extends StatefulWidget {
  const SezioneEtichette({super.key, required this.m});
  final VoceMovimento m;

  @override
  State<SezioneEtichette> createState() => _SezioneEtichetteState();
}

class _SezioneEtichetteState extends State<SezioneEtichette> {
  Stream<List<Etichetta>>? _etichette;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _etichette ??= Servizi.of(context).archivio.etichette.diMovimento(widget.m.id);
  }

  Future<void> _aggiungi(List<Etichetta> gia) async {
    final archivio = Servizi.of(context).archivio.etichette;
    final scelta = await scegliEtichetta(
      context,
      spaceId: widget.m.spaceId,
      escluse: {for (final e in gia) e.id},
    );
    if (scelta == null) return;
    await archivio.aggiungi(transactionId: widget.m.id, etichetta: scelta);
  }

  @override
  Widget build(BuildContext context) {
    final archivio = Servizi.of(context).archivio.etichette;
    return StreamBuilder<List<Etichetta>>(
      stream: _etichette,
      builder: (context, s) {
        final etichette = s.data ?? const <Etichetta>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Etichette', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final e in etichette)
                  InputChip(
                    avatar: const Icon(Icons.sell_outlined, size: 18),
                    label: Text(e.nome),
                    deleteButtonTooltipMessage: 'Togli l\'etichetta',
                    onDeleted: () => archivio.togli(transactionId: widget.m.id, tagId: e.id),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(etichette.isEmpty ? 'Aggiungi un\'etichetta' : 'Aggiungi'),
                  onPressed: () => _aggiungi(etichette),
                ),
              ],
            ),
            if (etichette.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Es. "Vacanza in Sicilia" o "Regali di Natale": raggruppano movimenti di '
                  'categorie diverse e si cercano dai filtri.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Sceglie un'etichetta dello spazio o ne crea una nuova.
Future<Etichetta?> scegliEtichetta(
  BuildContext context, {
  required String spaceId,
  Set<String> escluse = const {},
}) {
  return showDialog<Etichetta>(
    context: context,
    builder: (_) => _SceltaEtichetta(spaceId: spaceId, escluse: escluse),
  );
}

class _SceltaEtichetta extends StatefulWidget {
  const _SceltaEtichetta({required this.spaceId, required this.escluse});
  final String spaceId;
  final Set<String> escluse;

  @override
  State<_SceltaEtichetta> createState() => _SceltaEtichettaState();
}

class _SceltaEtichettaState extends State<_SceltaEtichetta> {
  final _testo = TextEditingController();
  Stream<List<Etichetta>>? _tutte;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tutte ??= Servizi.of(context).archivio.etichette.elenco(spaceId: widget.spaceId);
  }

  @override
  void dispose() {
    _testo.dispose();
    super.dispose();
  }

  Future<void> _crea() async {
    final nome = nomeEtichetta(_testo.text);
    if (nome.isEmpty) return;
    final navigatore = Navigator.of(context);
    final e = await Servizi.of(context).archivio.etichette.trovaOCrea(widget.spaceId, nome);
    navigatore.pop(e);
  }

  @override
  Widget build(BuildContext context) {
    final cercato = nomeEtichetta(_testo.text).toLowerCase();
    return AlertDialog(
      title: const Text('Etichetta'),
      content: SizedBox(
        width: 400,
        child: StreamBuilder<List<Etichetta>>(
          stream: _tutte,
          builder: (context, s) {
            final tutte = s.data ?? const <Etichetta>[];
            final trovate = [
              for (final e in tutte)
                if (!widget.escluse.contains(e.id) && e.nome.toLowerCase().contains(cercato)) e,
            ];
            final esiste = tutte.any((e) => e.nome.toLowerCase() == cercato);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _testo,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nome',
                    hintText: 'es. Vacanza in Sicilia',
                    prefixIcon: Icon(Icons.sell_outlined),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => trovate.length == 1 && cercato.isNotEmpty && !esiste
                      ? Navigator.pop(context, trovate.single)
                      : _crea(),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (cercato.isNotEmpty && !esiste)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.add),
                          title: Text('Crea "${nomeEtichetta(_testo.text)}"'),
                          onTap: _crea,
                        ),
                      for (final e in trovate)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.sell_outlined),
                          title: Text(e.nome),
                          onTap: () => Navigator.pop(context, e),
                        ),
                      if (tutte.isEmpty && cercato.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('Ancora nessuna etichetta: scrivi il nome della prima.'),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla'))],
    );
  }
}
