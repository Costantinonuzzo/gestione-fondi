import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Tipo di categoria adatto al movimento: le uscite e i rimborsi sono spese.
String tipoCategoriaPer(VoceMovimento m) =>
    m.tipo == 'entrata' || (m.tipo != 'rimborso' && m.importoCent > 0) ? 'entrata' : 'spesa';

/// Scheda di un movimento con la categoria modificabile.
Future<void> apriMovimento(BuildContext context, VoceMovimento m, AlberoCategorie? albero) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _Dettaglio(m: m, albero: albero),
  );
}

class _Dettaglio extends StatelessWidget {
  const _Dettaglio({required this.m, required this.albero});
  final VoceMovimento m;
  final AlberoCategorie? albero;

  static const _tipi = {
    'uscita': 'Uscita',
    'entrata': 'Entrata',
    'giroconto': 'Giroconto tra conti propri',
    'rimborso': 'Rimborso',
  };

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final categoria = m.categoryId == null || albero == null ? null : albero!.nomeCompleto(m.categoryId!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione, style: testo.titleLarge),
          const SizedBox(height: 4),
          Text(
            euro(m.importoCent),
            style: testo.headlineSmall?.copyWith(
              color: m.giroconto
                  ? schema.onSurfaceVariant
                  : (m.importoCent < 0 ? schema.error : schema.primary),
            ),
          ),
          const SizedBox(height: 12),
          _Voce('Data', data(m.data)),
          _Voce('Conto', m.conto),
          _Voce('Tipo', _tipi[m.tipo] ?? m.tipo),
          if (m.note != null && m.note!.isNotEmpty) _Voce('Descrizione della banca', m.note!),
          const Divider(height: 24),
          if (m.giroconto)
            const Text(
              'I giroconti spostano denaro tra i vostri conti: non hanno categoria '
              'e non contano come spese o entrate.',
            )
          else if (m.numeroSplit > 1)
            Text('Diviso su più categorie: ${m.categorie}')
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: albero == null
                  ? const Icon(Icons.label_outline)
                  : Icon(
                      iconaCategoria(albero!, m.categoryId),
                      color: coloreCategoria(albero!, m.categoryId),
                    ),
              title: Text(categoria ?? (m.categorie.isEmpty ? 'Da categorizzare' : m.categorie)),
              subtitle: m.daCategorizzare ? const Text('Da rivedere') : null,
              trailing: FilledButton.tonal(onPressed: () => _cambia(context), child: const Text('Cambia')),
            ),
        ],
      ),
    );
  }

  Future<void> _cambia(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context);
    final scelta = await scegliCategoria(context, tipo: tipoCategoriaPer(m), attuale: m.categoryId);
    if (scelta == null || !context.mounted) return;
    try {
      await archivio.assegnaCategoria(m, scelta.id);
    } on StateError catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!context.mounted) return;
    final testo = await _chiediSimili(context, archivio, scelta);
    navigatore.pop();
    if (testo == null) {
      messaggi.showSnackBar(SnackBar(content: Text('Categoria: ${scelta.nome}')));
      return;
    }
    final esito = await archivio.creaRegolaEApplica(
      spaceId: m.spaceId,
      testo: testo,
      categoryId: scelta.id,
      tipoCategoria: scelta.tipo,
    );
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          esito.aggiornati == 0
              ? 'Regola salvata: i prossimi import useranno "${scelta.nome}" per "$testo".'
              : 'Categoria "${scelta.nome}" assegnata ad altri ${esito.aggiornati} movimenti. '
                    'I prossimi import la useranno da soli.',
        ),
      ),
    );
  }

  /// Chiede se applicare la categoria anche ai movimenti simili.
  /// Restituisce il testo della regola, o null per "solo questo".
  Future<String?> _chiediSimili(BuildContext context, Archivio archivio, Categoria scelta) {
    return showDialog<String>(
      context: context,
      builder: (_) => _DialogoSimili(
        archivio: archivio,
        testoIniziale: m.descrizione,
        categoria: scelta,
        spaceId: m.spaceId,
      ),
    );
  }
}

class _DialogoSimili extends StatefulWidget {
  const _DialogoSimili({
    required this.archivio,
    required this.testoIniziale,
    required this.categoria,
    required this.spaceId,
  });
  final Archivio archivio;
  final String testoIniziale;
  final Categoria categoria;
  final String spaceId;

  @override
  State<_DialogoSimili> createState() => _DialogoSimiliState();
}

class _DialogoSimiliState extends State<_DialogoSimili> {
  late final _testo = TextEditingController(text: widget.testoIniziale);
  int? _quanti;
  Timer? _attesa;

  @override
  void initState() {
    super.initState();
    _conta();
  }

  @override
  void dispose() {
    _attesa?.cancel();
    super.dispose();
  }

  Future<void> _conta() async {
    final regola = Regola(
      id: '',
      spaceId: widget.spaceId,
      nome: '',
      testi: [_testo.text],
      verso: VersoRegola.perTipoCategoria(widget.categoria.tipo),
      categoryId: widget.categoria.id,
    );
    final n = regola.testi.isEmpty ? 0 : (await widget.archivio.simili(regola)).length;
    if (mounted) setState(() => _quanti = n);
  }

  @override
  Widget build(BuildContext context) {
    final valido = normalizzaTesto(_testo.text).length >= 2;
    return AlertDialog(
      title: const Text('Anche per i movimenti simili?'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'I movimenti che contengono questo testo andranno in "${widget.categoria.nome}", '
              'anche quelli dei prossimi import. Puoi accorciarlo (es. solo "google").',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _testo,
              decoration: const InputDecoration(labelText: 'Contiene'),
              onChanged: (_) {
                setState(() {});
                _attesa?.cancel();
                _attesa = Timer(const Duration(milliseconds: 300), _conta);
              },
            ),
            const SizedBox(height: 8),
            Text(
              _quanti == null
                  ? ' '
                  : _quanti == 0
                  ? 'Nessun altro movimento da categorizzare corrisponde ora.'
                  : 'Altri $_quanti movimenti da categorizzare corrispondono.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Solo questo')),
        FilledButton(
          onPressed: valido ? () => Navigator.pop(context, _testo.text.trim()) : null,
          child: const Text('Applica e ricorda'),
        ),
      ],
    );
  }
}

class _Voce extends StatelessWidget {
  const _Voce(this.etichetta, this.valore);
  final String etichetta;
  final String valore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 170, child: Text(etichetta, style: Theme.of(context).textTheme.labelMedium)),
        Expanded(child: Text(valore)),
      ],
    ),
  );
}
