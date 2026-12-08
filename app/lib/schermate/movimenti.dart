import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Elenco dei movimenti di tutti i conti, raggruppati per giorno, con ricerca.
class Movimenti extends StatefulWidget {
  const Movimenti({super.key});

  @override
  State<Movimenti> createState() => _MovimentiState();
}

class _MovimentiState extends State<Movimenti> {
  static final _giorno = DateFormat('EEEE d MMMM yyyy', 'it_IT');
  Stream<List<VoceMovimento>>? _movimenti;
  String _cerca = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _movimenti ??= Servizi.of(context).archivio.movimenti(limite: 2000);
  }

  bool _corrisponde(VoceMovimento m) {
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
      body: StreamBuilder<List<VoceMovimento>>(
        stream: _movimenti,
        builder: (context, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final elenco = s.data!.where(_corrisponde).toList();
          if (elenco.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  s.data!.isEmpty
                      ? 'Ancora nessun movimento.\nImporta un estratto conto Revolut dalla sezione Importa.'
                      : 'Nessun movimento trovato.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final righe = <Widget>[];
          DateTime? giorno;
          for (final m in elenco) {
            if (giorno == null || !DateUtils.isSameDay(giorno, m.data)) {
              giorno = m.data;
              final t = _giorno.format(m.data);
              righe.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('${t[0].toUpperCase()}${t.substring(1)}', style: Theme.of(context).textTheme.labelLarge),
              ));
            }
            righe.add(RigaVoce(m));
          }
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: righe);
        },
      ),
    );
  }
}

class RigaVoce extends StatelessWidget {
  const RigaVoce(this.m, {super.key});
  final VoceMovimento m;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final giroconto = m.tipo == 'giroconto';
    final colore = giroconto ? schema.onSurfaceVariant : (m.importoCent < 0 ? schema.error : schema.primary);
    final dettagli = [
      if (giroconto) 'Giroconto' else if (m.categorie.isNotEmpty) m.categorie,
      m.conto,
    ].join(' · ');
    return ListTile(
      dense: true,
      leading: Icon(
        giroconto
            ? Icons.swap_horiz
            : m.importoCent < 0
                ? Icons.arrow_upward
                : Icons.arrow_downward,
        color: colore,
      ),
      title: Text(m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(dettagli, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(euro(m.importoCent),
          style: TextStyle(color: colore, fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}
