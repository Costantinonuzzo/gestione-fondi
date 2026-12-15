import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/ascolti.dart';
import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import 'dettaglio_movimento.dart';
import 'movimenti.dart' show RigaVoce;

/// Spese di una macro-categoria in un mese: sottocategorie e movimenti.
class DettaglioCategoria extends StatefulWidget {
  const DettaglioCategoria({super.key, required this.macroId, required this.nome, required this.mese});

  /// Id della macro-categoria, o null per i movimenti senza categoria nota.
  final String? macroId;
  final String nome;
  final DateTime mese;

  @override
  State<DettaglioCategoria> createState() => _DettaglioCategoriaState();
}

class _DettaglioCategoriaState extends State<DettaglioCategoria> with Ascolti {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  AlberoCategorie? _albero;
  Map<String?, int> _spese = const {};
  List<VoceMovimento> _movimenti = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    ascolta('categorie', archivio.categorie, (a) => _albero = a);
    ascolta('spese', () => archivio.spesePerCategoria(widget.mese), (s) => _spese = s);
    ascolta('movimenti', () => archivio.movimenti(limite: 5000), (m) => _movimenti = m);
  }

  String? _macroDi(String? categoria) {
    if (categoria == null || _albero == null) return null;
    final p = _albero!.percorso(categoria);
    return p.isEmpty ? null : p.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final albero = _albero;
    final testo = Theme.of(context).textTheme;
    final titoloMese = _formatoMese.format(widget.mese);

    // spese raggruppate per categoria di secondo livello
    final perCategoria = <String?, int>{};
    for (final e in _spese.entries) {
      if (_macroDi(e.key) != widget.macroId) continue;
      final p = e.key == null || albero == null ? const <Categoria>[] : albero.percorso(e.key!);
      final chiave = p.length >= 2 ? p[1].id : e.key;
      perCategoria[chiave] = (perCategoria[chiave] ?? 0) + e.value;
    }
    final totale = perCategoria.values.fold<int>(0, (t, v) => t + v);

    final inizio = DateTime(widget.mese.year, widget.mese.month);
    final fine = DateTime(widget.mese.year, widget.mese.month + 1);
    final movimenti = [
      for (final m in _movimenti)
        if (!m.giroconto &&
            !m.data.isBefore(inizio) &&
            m.data.isBefore(fine) &&
            (m.tipo == 'uscita' || m.tipo == 'rimborso') &&
            _macroDi(m.categoryId) == widget.macroId)
          m,
    ];

    return Scaffold(
      appBar: AppBar(title: Text(widget.nome)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${titoloMese[0].toUpperCase()}${titoloMese.substring(1)} · ${euro(totale)}',
            style: testo.titleMedium,
          ),
          const SizedBox(height: 12),
          if (perCategoria.length > 1)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: BarreOrdinate(
                  voci: [
                    for (final e in perCategoria.entries)
                      VoceBarra(
                        etichetta: e.key == null || albero == null
                            ? 'Senza categoria'
                            : (albero.perId[e.key]?.nome ?? 'Senza categoria'),
                        valoreCent: e.value,
                        icona: albero == null ? null : iconaCategoria(albero, e.key),
                        colorePallino: albero == null ? null : coloreCategoria(albero, e.key),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text('Movimenti', style: testo.titleSmall),
          if (movimenti.isEmpty)
            const StatoVuoto(icona: Icons.receipt_long_outlined, testo: 'Nessun movimento', compatto: true)
          else
            for (final m in movimenti)
              RigaVoce(m, albero: albero, onTap: () => apriMovimento(context, m, albero)),
        ],
      ),
    );
  }
}
