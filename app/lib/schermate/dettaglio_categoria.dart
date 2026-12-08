import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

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

class _DettaglioCategoriaState extends State<DettaglioCategoria> {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  final _ascolti = <StreamSubscription<Object?>>[];
  AlberoCategorie? _albero;
  Map<String?, int> _spese = const {};
  List<VoceMovimento> _movimenti = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolti.isNotEmpty) return;
    final archivio = Servizi.of(context).archivio;
    _ascolti
      ..add(archivio.categorie().listen((a) => setState(() => _albero = a)))
      ..add(archivio.spesePerCategoria(widget.mese).listen((s) => setState(() => _spese = s)))
      ..add(archivio.movimenti(limite: 5000).listen((m) => setState(() => _movimenti = m)));
  }

  @override
  void dispose() {
    for (final a in _ascolti) {
      a.cancel();
    }
    super.dispose();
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
                        coloreIcona: albero == null ? null : coloreCategoria(albero, e.key),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text('Movimenti', style: testo.titleSmall),
          if (movimenti.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('Nessun movimento.'))
          else
            for (final m in movimenti)
              RigaVoce(m, albero: albero, onTap: () => apriMovimento(context, m, albero)),
        ],
      ),
    );
  }
}
