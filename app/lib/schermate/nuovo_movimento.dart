import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/conti.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

enum TipoInserimento { spesa, entrata, trasferimento }

/// Apre la scheda per inserire a mano una spesa, un'entrata o un trasferimento.
Future<void> apriNuovoMovimento(BuildContext context, {TipoInserimento tipo = TipoInserimento.spesa}) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => SchedaMovimento(tipo: tipo)));

/// Apre la modifica di un movimento inserito a mano.
Future<void> apriModificaMovimento(BuildContext context, VoceMovimento m) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => SchedaMovimento(modifica: m)));

/// Inserimento o modifica di un movimento a mano.
class SchedaMovimento extends StatefulWidget {
  const SchedaMovimento({super.key, this.tipo = TipoInserimento.spesa, this.modifica});
  final TipoInserimento tipo;
  final VoceMovimento? modifica;

  @override
  State<SchedaMovimento> createState() => _SchedaMovimentoState();
}

class _SchedaMovimentoState extends State<SchedaMovimento> {
  late TipoInserimento _tipo = widget.modifica == null
      ? widget.tipo
      : widget.modifica!.giroconto
      ? TipoInserimento.trasferimento
      : (widget.modifica!.importoCent > 0 ? TipoInserimento.entrata : TipoInserimento.spesa);
  late final _importo = TextEditingController(
    text: widget.modifica == null ? '' : euroSenzaSimbolo(widget.modifica!.importoCent.abs()),
  );
  late final _descrizione = TextEditingController(text: widget.modifica?.descrizione ?? '');
  late final _note = TextEditingController(text: widget.modifica?.note ?? '');
  late DateTime _data = widget.modifica?.data ?? _oggi();
  String? _conto;
  String? _verso;
  Categoria? _categoria;
  String? _errore;
  bool _salvataggio = false;
  Stream<List<Conto>>? _conti;

  static DateTime _oggi() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool get _modifica => widget.modifica != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conti ??= Servizi.of(context).archivio.conti();
  }

  @override
  void dispose() {
    _importo.dispose();
    _descrizione.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Conto proposto: i contanti per le spese, se ci sono.
  String? _predefinito(List<Conto> conti, {String? diverso}) {
    final validi = [
      for (final c in conti)
        if (c.id != diverso) c,
    ];
    if (validi.isEmpty) return null;
    if (_tipo == TipoInserimento.spesa) {
      final contanti = validi.where((c) => c.tipo == 'contanti').firstOrNull;
      if (contanti != null) return contanti.id;
    }
    if (diverso != null && _tipo == TipoInserimento.trasferimento) {
      final contanti = validi.where((c) => c.tipo == 'contanti').firstOrNull;
      if (contanti != null) return contanti.id;
    }
    return validi.first.id;
  }

  Future<void> _scegliData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(_oggi().year + 1, 12, 31),
      helpText: 'Data del movimento',
    );
    if (d != null) setState(() => _data = d);
  }

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(
      context,
      tipo: _tipo == TipoInserimento.entrata ? 'entrata' : 'spesa',
      attuale: _categoria?.id,
    );
    if (c != null) setState(() => _categoria = c);
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    final int importo;
    try {
      importo = centesimiDaTesto(_importo.text).abs();
    } on FormatException {
      setState(() => _errore = 'Scrivi un importo valido, es. 12,50');
      return;
    }
    if (importo == 0) {
      setState(() => _errore = 'L\'importo non può essere zero');
      return;
    }
    final descrizione = _descrizione.text.trim();
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    setState(() {
      _errore = null;
      _salvataggio = true;
    });
    final navigatore = Navigator.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    try {
      if (_modifica) {
        await archivio.modificaMovimento(
          widget.modifica!,
          importoCent: importo,
          data: _data,
          descrizione: descrizione.isEmpty ? widget.modifica!.descrizione : descrizione,
          note: note,
        );
      } else if (_tipo == TipoInserimento.trasferimento) {
        if (_conto == null || _verso == null || _conto == _verso) {
          setState(() {
            _errore = 'Scegli due conti diversi';
            _salvataggio = false;
          });
          return;
        }
        await archivio.creaTrasferimento(
          daContoId: _conto!,
          aContoId: _verso!,
          importoCent: importo,
          data: _data,
          descrizione: descrizione,
        );
      } else {
        if (_conto == null) {
          setState(() {
            _errore = 'Crea prima un conto dal Cruscotto';
            _salvataggio = false;
          });
          return;
        }
        await archivio.creaMovimento(
          accountId: _conto!,
          entrata: _tipo == TipoInserimento.entrata,
          importoCent: importo,
          data: _data,
          descrizione: descrizione.isEmpty
              ? (_categoria?.nome ?? (_tipo == TipoInserimento.entrata ? 'Entrata' : 'Spesa'))
              : descrizione,
          categoryId: _categoria?.id,
          note: note,
        );
      }
    } catch (e) {
      setState(() {
        _errore = e is ArgumentError ? '${e.message}' : (e is StateError ? e.message : '$e');
        _salvataggio = false;
      });
      return;
    }
    navigatore.pop();
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          _modifica
              ? 'Movimento aggiornato'
              : switch (_tipo) {
                  TipoInserimento.spesa => 'Spesa di ${euro(importo)} salvata',
                  TipoInserimento.entrata => 'Entrata di ${euro(importo)} salvata',
                  TipoInserimento.trasferimento => 'Trasferimento di ${euro(importo)} salvato',
                },
        ),
      ),
    );
  }

  Future<void> _elimina() async {
    final m = widget.modifica!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare il movimento?'),
        content: Text(
          m.giroconto
              ? 'Viene eliminato anche l\'altro lato del trasferimento.'
              : '${m.descrizione} · ${euro(m.importoCent)}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigatore = Navigator.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    await Servizi.of(context).archivio.eliminaMovimento(m);
    navigatore.pop();
    messaggi.showSnackBar(const SnackBar(content: Text('Movimento eliminato')));
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_modifica ? 'Modifica movimento' : 'Nuovo movimento'),
        actions: [
          if (_modifica)
            IconButton(tooltip: 'Elimina', onPressed: _elimina, icon: const Icon(Icons.delete_outline)),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _salvataggio ? null : _salva, child: const Text('Salva')),
          ),
        ],
      ),
      body: StreamBuilder<List<Conto>>(
        stream: _conti,
        builder: (context, s) {
          final conti = s.data;
          if (conti == null) return const Center(child: CircularProgressIndicator());
          if (!_modifica) {
            if (_conto == null || !conti.any((c) => c.id == _conto)) _conto = _predefinito(conti);
            if (_tipo == TipoInserimento.trasferimento &&
                (_verso == null || _verso == _conto || !conti.any((c) => c.id == _verso))) {
              _verso = _predefinito(conti, diverso: _conto);
            }
          }
          DropdownMenuItem<String> voce(Conto c) => DropdownMenuItem(
            value: c.id,
            child: Row(
              children: [
                Icon(iconaConto(c.tipo), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c.nome} · ${c.spazioCondiviso ? 'condiviso' : 'personale'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!_modifica) ...[
                    SegmentedButton<TipoInserimento>(
                      segments: const [
                        ButtonSegment(
                          value: TipoInserimento.spesa,
                          icon: Icon(Icons.arrow_upward),
                          label: Text('Spesa'),
                        ),
                        ButtonSegment(
                          value: TipoInserimento.entrata,
                          icon: Icon(Icons.arrow_downward),
                          label: Text('Entrata'),
                        ),
                        ButtonSegment(
                          value: TipoInserimento.trasferimento,
                          icon: Icon(Icons.swap_horiz),
                          label: Text('Trasferimento'),
                        ),
                      ],
                      selected: {_tipo},
                      onSelectionChanged: (v) => setState(() {
                        _tipo = v.first;
                        _categoria = null;
                        _conto = _predefinito(conti);
                        _verso = _tipo == TipoInserimento.trasferimento
                            ? _predefinito(conti, diverso: _conto)
                            : null;
                      }),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _importo,
                    autofocus: !_modifica,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: testo.headlineSmall,
                    decoration: InputDecoration(labelText: 'Importo', suffixText: '€', errorText: _errore),
                    onSubmitted: (_) => _salva(),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: const Text('Data'),
                    subtitle: Text(data(_data)),
                    trailing: TextButton(onPressed: _scegliData, child: const Text('Cambia')),
                  ),
                  if (_modifica)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.account_balance_wallet_outlined),
                      title: const Text('Conto'),
                      subtitle: Text(widget.modifica!.conto),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey('da-$_tipo'),
                      isExpanded: true,
                      initialValue: _conto,
                      decoration: InputDecoration(
                        labelText: _tipo == TipoInserimento.trasferimento ? 'Dal conto' : 'Conto',
                      ),
                      items: [for (final c in conti) voce(c)],
                      onChanged: (v) => setState(() {
                        _conto = v;
                        if (_verso == v) _verso = _predefinito(conti, diverso: v);
                      }),
                    ),
                    if (_tipo == TipoInserimento.trasferimento) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('a-$_conto'),
                        isExpanded: true,
                        initialValue: _verso,
                        decoration: const InputDecoration(labelText: 'Al conto'),
                        items: [
                          for (final c in conti)
                            if (c.id != _conto) voce(c),
                        ],
                        onChanged: (v) => setState(() => _verso = v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Un prelievo al bancomat è un trasferimento dal conto ai Contanti: '
                        'non conta come spesa. Le spese le segni poi dai Contanti.',
                        style: testo.bodySmall,
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _descrizione,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Descrizione',
                      hintText: switch (_tipo) {
                        TipoInserimento.spesa => 'es. Mercato, Caffè',
                        TipoInserimento.entrata => 'es. Regalo, Vendita',
                        TipoInserimento.trasferimento => 'es. Prelievo, Ricarica',
                      },
                    ),
                  ),
                  if (!_modifica && _tipo != TipoInserimento.trasferimento) ...[
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.label_outline),
                      title: Text(_categoria?.nome ?? 'Categoria'),
                      subtitle: Text(
                        _categoria == null
                            ? (_tipo == TipoInserimento.entrata ? 'Altre entrate' : 'Da categorizzare')
                            : 'Tocca Scegli per cambiarla',
                      ),
                      trailing: FilledButton.tonal(onPressed: _scegliCategoria, child: const Text('Scegli')),
                    ),
                  ],
                  if (_tipo != TipoInserimento.trasferimento) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _note,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Note (facoltative)'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Importo senza simbolo, nel formato che si scrive a mano (es. 12,50).
String euroSenzaSimbolo(int centesimi) =>
    '${centesimi ~/ 100},${(centesimi % 100).toString().padLeft(2, '0')}';
