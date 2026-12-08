import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import 'banca.dart';
import 'dettaglio_movimento.dart';
import 'importa_revolut.dart';

/// Elenco dei movimenti di tutti i conti, raggruppati per giorno, con ricerca.
class Movimenti extends StatefulWidget {
  const Movimenti({super.key});

  @override
  State<Movimenti> createState() => _MovimentiState();
}

class _MovimentiState extends State<Movimenti> {
  static final _giorno = DateFormat('EEEE d MMMM yyyy', 'it_IT');
  Stream<List<VoceMovimento>>? _movimenti;
  Stream<AlberoCategorie>? _categorie;
  String _cerca = '';
  bool _soloDaCategorizzare = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _movimenti ??= archivio.movimenti(limite: 5000);
    _categorie ??= archivio.categorie();
  }

  bool _corrisponde(VoceMovimento m) {
    if (_soloDaCategorizzare && !m.daCategorizzare) return false;
    if (_cerca.isEmpty) return true;
    final q = _cerca.toLowerCase();
    return m.descrizione.toLowerCase().contains(q) ||
        m.categorie.toLowerCase().contains(q) ||
        m.conto.toLowerCase().contains(q) ||
        euro(m.importoCent).contains(q);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Movimenti'),
        actions: [
          if (Servizi.of(context).banca != null)
            TextButton.icon(
              onPressed: () => apriBanca(context),
              icon: const Icon(Icons.account_balance_outlined),
              label: const Text('Banca'),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportaRevolut())),
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Importa estratto conto'),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              hintText: 'Cerca per descrizione, categoria, conto o importo',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _cerca = v.trim()),
            ),
          ),
        ),
      ),
      body: StreamBuilder<AlberoCategorie>(
        stream: _categorie,
        builder: (context, cat) => StreamBuilder<List<VoceMovimento>>(
          stream: _movimenti,
          builder: (context, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final albero = cat.data;
            final daFare = s.data!.where((m) => m.daCategorizzare).length;
            final filtri = Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    label: Text('Da categorizzare ($daFare)'),
                    selected: _soloDaCategorizzare,
                    onSelected: (v) => setState(() => _soloDaCategorizzare = v),
                  ),
                ],
              ),
            );
            final elenco = s.data!.where(_corrisponde).toList();
            if (elenco.isEmpty) {
              return ListView(
                children: [
                  if (s.data!.isNotEmpty) filtri,
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      s.data!.isEmpty
                          ? 'Ancora nessun movimento.\nImporta un estratto conto Revolut con il pulsante in alto.'
                          : _soloDaCategorizzare && _cerca.isEmpty
                          ? 'Tutti i movimenti hanno una categoria.'
                          : 'Nessun movimento trovato.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              );
            }
            final righe = <Widget>[filtri];
            DateTime? giorno;
            for (final m in elenco) {
              if (giorno == null || !DateUtils.isSameDay(giorno, m.data)) {
                giorno = m.data;
                final t = _giorno.format(m.data);
                righe.add(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      '${t[0].toUpperCase()}${t.substring(1)}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                );
              }
              righe.add(RigaVoce(m, albero: albero, onTap: () => apriMovimento(context, m, albero)));
            }
            return ListView(padding: const EdgeInsets.only(bottom: 24), children: righe);
          },
        ),
      ),
    );
  }
}

class RigaVoce extends StatelessWidget {
  const RigaVoce(this.m, {super.key, this.albero, this.onTap});
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final giroconto = m.tipo == 'giroconto';
    final colore = giroconto ? schema.onSurfaceVariant : (m.importoCent < 0 ? schema.error : schema.primary);
    final dettagli = [
      if (giroconto) 'Giroconto' else if (m.categorie.isNotEmpty) m.categorie,
      m.conto,
    ].join(' · ');
    final conCategoria = !giroconto && albero != null && m.categoryId != null && !m.daCategorizzare;
    return ListTile(
      dense: true,
      onTap: onTap,
      leading: conCategoria
          ? Icon(iconaCategoria(albero!, m.categoryId), color: coloreCategoria(albero!, m.categoryId))
          : Icon(
              giroconto
                  ? Icons.swap_horiz
                  : m.daCategorizzare
                  ? Icons.help_outline
                  : m.importoCent < 0
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
              color: m.daCategorizzare && !giroconto ? schema.tertiary : colore,
            ),
      title: Text(
        m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(dettagli, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        euro(m.importoCent),
        style: TextStyle(color: colore, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
