import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import 'dettaglio_movimento.dart' show tipoCategoriaPer;
import 'nuovo_movimento.dart' show euroSenzaSimbolo;

/// Divide un movimento su piu' categorie (es. una spesa al supermercato con
/// una parte di casa). Restituisce true se ha salvato.
Future<bool?> apriDivisione(BuildContext context, VoceMovimento m, AlberoCategorie albero) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _Divisione(m: m, albero: albero),
      ),
    );

class _Riga {
  _Riga(this.categoria, int centesimi) : importo = TextEditingController(text: euroSenzaSimbolo(centesimi));
  Categoria? categoria;
  final TextEditingController importo;
}

class _Divisione extends StatefulWidget {
  const _Divisione({required this.m, required this.albero});
  final VoceMovimento m;
  final AlberoCategorie albero;

  @override
  State<_Divisione> createState() => _DivisioneState();
}

class _DivisioneState extends State<_Divisione> {
  final _righe = <_Riga>[];
  String? _errore;
  bool _pronto = false;

  int get _totale => widget.m.importoCent.abs();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pronto || _righe.isNotEmpty) return;
    Servizi.of(context).archivio.righeDi(widget.m.id).then((righe) {
      if (!mounted) return;
      setState(() {
        for (final r in righe) {
          _righe.add(_Riga(widget.albero.perId[r.categoryId], r.importoCent.abs()));
        }
        if (_righe.isEmpty) _righe.add(_Riga(null, _totale));
        _righe.add(_Riga(null, 0));
        _pronto = true;
      });
    });
  }

  @override
  void dispose() {
    for (final r in _righe) {
      r.importo.dispose();
    }
    super.dispose();
  }

  int _centesimi(_Riga r) {
    try {
      return centesimiDigitati(r.importo.text).abs();
    } on FormatException {
      return 0;
    }
  }

  int get _assegnato => _righe.fold(0, (t, r) => t + _centesimi(r));

  Future<void> _scegli(_Riga r) async {
    final c = await scegliCategoriaPer(context, widget.m, r.categoria?.id);
    if (c != null) setState(() => r.categoria = c);
  }

  Future<void> _salva() async {
    final valide = [
      for (final r in _righe)
        if (_centesimi(r) > 0) r,
    ];
    if (valide.any((r) => r.categoria == null)) {
      setState(() => _errore = 'Scegli la categoria di ogni riga con un importo');
      return;
    }
    if (_assegnato != _totale) {
      setState(() => _errore = 'Mancano ${euro(_totale - _assegnato)} per arrivare al totale');
      return;
    }
    final segno = widget.m.importoCent.sign;
    final navigatore = Navigator.of(context);
    try {
      await Servizi.of(context).archivio.dividiMovimento(widget.m, [
        for (final r in valide) (categoryId: r.categoria!.id, importoCent: segno * _centesimi(r)),
      ]);
    } on ArgumentError catch (e) {
      setState(() => _errore = '${e.message}');
      return;
    }
    navigatore.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final resto = _totale - _assegnato;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dividi su più categorie'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _pronto ? _salva : null, child: const Text('Salva')),
          ),
        ],
      ),
      body: !_pronto
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(widget.m.descrizione, style: testo.titleMedium),
                    Text('Totale ${euro(widget.m.importoCent)}', style: testo.bodyMedium),
                    const SizedBox(height: 12),
                    for (final (i, r) in _righe.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _scegli(r),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    r.categoria == null
                                        ? 'Scegli la categoria'
                                        : widget.albero.nomeCompleto(r.categoria!.id),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 120,
                              child: TextField(
                                key: ValueKey('riga-$i'),
                                controller: r.importo,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(suffixText: '€', isDense: true),
                                onChanged: (_) => setState(() => _errore = null),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Togli la riga',
                              onPressed: _righe.length <= 1 ? null : () => setState(() => _righe.removeAt(i)),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _righe.add(_Riga(null, resto > 0 ? resto : 0))),
                        icon: const Icon(Icons.add),
                        label: const Text('Aggiungi una riga'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      resto == 0
                          ? 'Tutto assegnato'
                          : resto > 0
                          ? 'Da assegnare: ${euro(resto)}'
                          : 'Hai assegnato ${euro(-resto)} in più del totale',
                      style: testo.bodyMedium?.copyWith(color: resto == 0 ? schema.primary : schema.error),
                    ),
                    if (_errore != null) ...[
                      const SizedBox(height: 8),
                      Text(_errore!, style: testo.bodyMedium?.copyWith(color: schema.error)),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// Scelta della categoria adatta al tipo di movimento.
Future<Categoria?> scegliCategoriaPer(BuildContext context, VoceMovimento m, String? attuale) =>
    scegliCategoria(context, tipo: tipoCategoriaPer(m), attuale: attuale);
