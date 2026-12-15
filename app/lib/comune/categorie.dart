import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Icone delle macro-categorie (nomi salvati nel database).
const _icone = <String, IconData>{
  'home': Icons.home_outlined,
  'shopping_cart': Icons.shopping_cart_outlined,
  'restaurant': Icons.restaurant,
  'directions_car': Icons.directions_car_outlined,
  'medical_services': Icons.medical_services_outlined,
  'spa': Icons.spa_outlined,
  'checkroom': Icons.checkroom,
  'family_restroom': Icons.family_restroom,
  'pets': Icons.pets,
  'school': Icons.school_outlined,
  'theater_comedy': Icons.theater_comedy_outlined,
  'subscriptions': Icons.subscriptions_outlined,
  'devices': Icons.devices,
  'account_balance': Icons.account_balance_outlined,
  'credit_card': Icons.credit_card,
  'redeem': Icons.redeem,
  'work': Icons.work_outline,
  'work_outline': Icons.work_outline,
  'shopping_bag': Icons.shopping_bag_outlined,
  'savings': Icons.savings_outlined,
  'more_horiz': Icons.more_horiz,
  'payments': Icons.payments_outlined,
  'trending_up': Icons.trending_up,
  'volunteer_activism': Icons.volunteer_activism_outlined,
  'add_circle': Icons.add_circle_outline,
};

IconData iconaCategoria(AlberoCategorie albero, String? id) {
  if (id == null) return Icons.help_outline;
  final percorso = albero.percorso(id);
  final nome = percorso.isEmpty ? null : percorso.first.icona;
  return _icone[nome] ?? Icons.label_outline;
}

/// Colore della macro-categoria: solo per i grafici (il pallino accanto al
/// nome), non per le icone degli elenchi, che restano in un solo tono.
Color? coloreCategoria(AlberoCategorie albero, String? id) {
  if (id == null) return null;
  final percorso = albero.percorso(id);
  final hex = percorso.isEmpty ? null : percorso.first.colore;
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

/// Apre la scelta della categoria. [tipo]: 'spesa' o 'entrata'.
/// Con [gruppi] si possono scegliere anche le categorie che ne contengono
/// altre (es. "Casa" per tutte le spese di casa), utile nei filtri.
Future<Categoria?> scegliCategoria(
  BuildContext context, {
  required String tipo,
  String? attuale,
  bool gruppi = false,
}) {
  final stretto = MediaQuery.sizeOf(context).width < 600;
  final contenuto = _SceltaCategoria(tipoIniziale: tipo, attuale: attuale, gruppi: gruppi);
  return showDialog<Categoria>(
    context: context,
    builder: (context) => stretto
        ? Dialog.fullscreen(child: contenuto)
        : Dialog(child: SizedBox(width: 560, height: 680, child: contenuto)),
  );
}

class _SceltaCategoria extends StatefulWidget {
  const _SceltaCategoria({required this.tipoIniziale, this.attuale, this.gruppi = false});
  final String tipoIniziale;
  final String? attuale;
  final bool gruppi;

  @override
  State<_SceltaCategoria> createState() => _SceltaCategoriaState();
}

class _SceltaCategoriaState extends State<_SceltaCategoria> {
  Stream<AlberoCategorie>? _albero;
  late String _tipo = widget.tipoIniziale;
  String _cerca = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _albero ??= Servizi.of(context).archivio.categorie();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scegli la categoria'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Chiudi',
          onPressed: () => Navigator.pop(context),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(112),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'spesa', label: Text('Spese'), icon: Icon(Icons.arrow_upward)),
                    ButtonSegment(value: 'entrata', label: Text('Entrate'), icon: Icon(Icons.arrow_downward)),
                  ],
                  selected: {_tipo},
                  onSelectionChanged: (s) => setState(() => _tipo = s.first),
                ),
                const SizedBox(height: 8),
                SearchBar(
                  autoFocus: MediaQuery.sizeOf(context).width >= 600,
                  hintText: 'Cerca (es. gas, palestra, Netflix)',
                  leading: const Icon(Icons.search),
                  onChanged: (v) => setState(() => _cerca = normalizzaTesto(v)),
                ),
              ],
            ),
          ),
        ),
      ),
      body: StreamBuilder<AlberoCategorie>(
        stream: _albero,
        builder: (context, s) {
          final albero = s.data;
          if (albero == null) return const Center(child: CircularProgressIndicator());
          if (albero.perId.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Le categorie arrivano con la prima sincronizzazione.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return _cerca.isEmpty ? _alberoCompleto(albero) : _risultati(albero);
        },
      ),
    );
  }

  Widget _foglia(AlberoCategorie albero, Categoria c, {bool conPercorso = false, String? titolo}) {
    final selezionata = c.id == widget.attuale;
    return ListTile(
      dense: true,
      selected: selezionata,
      contentPadding: EdgeInsets.only(left: conPercorso ? 16 : 32 + (c.livello - 2) * 16, right: 16),
      leading: conPercorso ? Icon(iconaCategoria(albero, c.id)) : null,
      title: Text(titolo ?? c.nome),
      subtitle: conPercorso && c.livello > 1
          ? Text(albero.percorso(c.id).take(albero.percorso(c.id).length - 1).map((p) => p.nome).join(' › '))
          : null,
      trailing: selezionata ? const Icon(Icons.check) : null,
      onTap: () => Navigator.pop(context, c),
    );
  }

  Widget _alberoCompleto(AlberoCategorie albero) {
    final testo = Theme.of(context).textTheme;
    return ListView(
      children: [
        for (final macro in albero.radici(_tipo))
          ExpansionTile(
            leading: Icon(iconaCategoria(albero, macro.id)),
            title: Text(macro.nome),
            initiallyExpanded:
                widget.attuale != null && albero.percorso(widget.attuale!).first.id == macro.id,
            children: [
              if (widget.gruppi) _foglia(albero, macro, titolo: 'Tutta la categoria'),
              for (final cat in albero.figliDi(macro.id))
                if (albero.figliDi(cat.id).isEmpty)
                  _foglia(albero, cat)
                else if (widget.gruppi) ...[
                  _foglia(albero, cat),
                  for (final sotto in albero.figliDi(cat.id)) _foglia(albero, sotto),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(32, 8, 16, 0),
                    child: Text(cat.nome, style: testo.labelLarge),
                  ),
                  for (final sotto in albero.figliDi(cat.id)) _foglia(albero, sotto),
                ],
            ],
          ),
      ],
    );
  }

  Widget _risultati(AlberoCategorie albero) {
    final trovate =
        [
          for (final c
              in widget.gruppi ? albero.perId.values.where((c) => c.tipo == _tipo) : albero.foglie(_tipo))
            if (normalizzaTesto(albero.nomeCompleto(c.id)).contains(_cerca)) c,
        ]..sort((a, b) {
          // prima quelle il cui nome comincia con il testo cercato
          final pa = normalizzaTesto(a.nome).startsWith(_cerca) ? 0 : 1;
          final pb = normalizzaTesto(b.nome).startsWith(_cerca) ? 0 : 1;
          return pa != pb ? pa - pb : a.nome.compareTo(b.nome);
        });
    if (trovate.isEmpty) {
      return const Center(child: Text('Nessuna categoria trovata.'));
    }
    return ListView(children: [for (final c in trovate) _foglia(albero, c, conPercorso: true)]);
  }
}
