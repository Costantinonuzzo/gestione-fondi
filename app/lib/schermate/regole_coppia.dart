import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/scadenze.dart';
import '../dati/servizi.dart';

final _giorno = DateFormat('d MMM yyyy', 'it_IT');

enum _Tipo { categoria, scadenza, testo }

/// Spese di coppia automatiche: le regole con cui le spese pagate con un conto
/// personale diventano da sole spese di coppia.
class RegoleCoppia extends StatefulWidget {
  const RegoleCoppia({super.key, required this.spaceId});
  final String spaceId;

  @override
  State<RegoleCoppia> createState() => _RegoleCoppiaState();
}

class _RegoleCoppiaState extends State<RegoleCoppia> {
  StreamSubscription<List<RegolaCoppia>>? _ascolto;
  StreamSubscription<AlberoCategorie>? _ascoltoAlbero;
  List<RegolaCoppia> _regole = const [];
  AlberoCategorie? _albero;
  Map<String, String> _scadenze = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _ascolto ??= archivio.coppia.osservaRegole().listen((r) {
      final mie = [
        for (final x in r)
          if (x.spaceId == widget.spaceId) x,
      ];
      if (mounted) setState(() => _regole = mie);
    });
    _ascoltoAlbero ??= archivio.categorie().listen((a) {
      if (mounted) setState(() => _albero = a);
    });
    unawaited(
      archivio.scadenze.elenco().then((e) {
        if (mounted) setState(() => _scadenze = {for (final s in e) s.id: s.nome});
      }),
    );
  }

  @override
  void dispose() {
    _ascolto?.cancel();
    _ascoltoAlbero?.cancel();
    super.dispose();
  }

  String _descrivi(RegolaCoppia r) {
    if (r.categoryId != null) {
      final nome = _albero?.nomeCompleto(r.categoryId!) ?? '';
      return 'Categoria: ${nome.isEmpty ? 'categoria tolta' : nome}';
    }
    if (r.recurrenceId != null) return 'Scadenza: ${_scadenze[r.recurrenceId] ?? 'scadenza tolta'}';
    return 'Descrizione con "${r.testo}"';
  }

  Future<void> _aggiungi() async {
    final archivio = Servizi.of(context).archivio;
    final scadenze = [
      for (final s in await archivio.scadenze.elenco())
        if (!s.entrata) s,
    ];
    if (!mounted) return;
    final nuova = await showDialog<bool>(
      context: context,
      builder: (_) => _NuovaRegola(spaceId: widget.spaceId, scadenze: scadenze),
    );
    if (nuova == true && mounted) {
      final aggiunte = await Servizi.of(context).archivio.coppia.applicaRegole();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            aggiunte == 0
                ? 'Regola salvata'
                : 'Regola salvata: $aggiunte ${aggiunte == 1 ? 'spesa segnata' : 'spese segnate'} come di coppia',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Spese di coppia automatiche', style: testo.titleMedium),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                'Quando paghi col tuo conto personale una spesa che rientra in queste regole (es. affitto, '
                'bollette, spesa al supermercato), diventa da sola una spesa di coppia, divisa con le vostre '
                'quote. Le regole valgono per tutti e due, ognuno sui suoi conti.',
                style: testo.bodyMedium,
              ),
            ),
            for (final r in _regole)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (r) {
                  RegolaCoppia(categoryId: _?) => Icons.category_outlined,
                  RegolaCoppia(recurrenceId: _?) => Icons.event_repeat_outlined,
                  _ => Icons.text_fields,
                }),
                title: Text(_descrivi(r)),
                subtitle: Text('Dal ${_giorno.format(r.dal)}'),
                trailing: IconButton(
                  tooltip: 'Togli la regola',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => Servizi.of(context).archivio.coppia.eliminaRegola(r.id),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _aggiungi,
                icon: const Icon(Icons.add),
                label: const Text('Aggiungi regola'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NuovaRegola extends StatefulWidget {
  const _NuovaRegola({required this.spaceId, required this.scadenze});
  final String spaceId;
  final List<Scadenza> scadenze;

  @override
  State<_NuovaRegola> createState() => _NuovaRegolaState();
}

class _NuovaRegolaState extends State<_NuovaRegola> {
  var _tipo = _Tipo.categoria;
  Categoria? _categoria;
  String? _scadenza;
  final _testo = TextEditingController();
  late DateTime _dal = () {
    final o = DateTime.now();
    return DateTime(o.year, o.month);
  }();
  String? _errore;

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(context, tipo: 'spesa', attuale: _categoria?.id, gruppi: true);
    if (c != null) setState(() => _categoria = c);
  }

  Future<void> _scegliData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _dal,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Vale per le spese da questo giorno',
    );
    if (d != null) setState(() => _dal = d);
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    final String nome;
    switch (_tipo) {
      case _Tipo.categoria:
        if (_categoria == null) return setState(() => _errore = 'Scegli la categoria');
        nome = _categoria!.nome;
      case _Tipo.scadenza:
        if (_scadenza == null) return setState(() => _errore = 'Scegli la scadenza');
        nome = widget.scadenze.firstWhere((s) => s.id == _scadenza).nome;
      case _Tipo.testo:
        if (_testo.text.trim().length < 3) return setState(() => _errore = 'Scrivi almeno 3 lettere');
        nome = _testo.text.trim();
    }
    await archivio.coppia.salvaRegola(
      spaceId: widget.spaceId,
      nome: 'Spese di coppia: $nome',
      categoryId: _tipo == _Tipo.categoria ? _categoria!.id : null,
      recurrenceId: _tipo == _Tipo.scadenza ? _scadenza : null,
      testo: _tipo == _Tipo.testo ? _testo.text.trim() : null,
      dal: _dal,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nuova regola'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_errore != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            SegmentedButton<_Tipo>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _Tipo.categoria, label: Text('Categoria')),
                ButtonSegment(value: _Tipo.scadenza, label: Text('Scadenza')),
                ButtonSegment(value: _Tipo.testo, label: Text('Testo')),
              ],
              selected: {_tipo},
              onSelectionChanged: (v) => setState(() {
                _tipo = v.first;
                _errore = null;
              }),
            ),
            const SizedBox(height: 12),
            switch (_tipo) {
              _Tipo.categoria => InkWell(
                onTap: _scegliCategoria,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Categoria (con le sottocategorie)',
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Text(_categoria?.nome ?? 'Scegli… (es. Casa, Utenze, Spesa)'),
                ),
              ),
              _Tipo.scadenza => DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _scadenza,
                decoration: const InputDecoration(labelText: 'Scadenza'),
                items: [
                  for (final s in widget.scadenze)
                    DropdownMenuItem(value: s.id, child: Text('${s.nome} · ${euro(s.importoCent)}')),
                ],
                onChanged: (v) => setState(() => _scadenza = v),
              ),
              _Tipo.testo => TextField(
                controller: _testo,
                decoration: const InputDecoration(
                  labelText: 'La descrizione contiene',
                  hintText: 'es. esselunga, enel, ikea',
                ),
              ),
            },
            const SizedBox(height: 12),
            InkWell(
              onTap: _scegliData,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Vale per le spese dal'),
                child: Text(_giorno.format(_dal)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}
