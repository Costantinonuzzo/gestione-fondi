import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Restituisce nome e contenuto del file scelto, o null se l'utente annulla.
typedef CaricaFile = Future<({String nome, String testo})?> Function();

Future<({String nome, String testo})?> _scegliCsv() async {
  final file = await FilePicker.pickFile(
    dialogTitle: 'Scegli l\'estratto conto Revolut (CSV)',
    type: FileType.custom,
    allowedExtensions: const ['csv'],
  );
  if (file == null) return null;
  final byte = await file.readAsBytes();
  return (nome: file.name, testo: utf8.decode(byte, allowMalformed: true));
}

/// Anteprima e salvataggio dell'import di un estratto conto Revolut.
class ImportaRevolut extends StatefulWidget {
  const ImportaRevolut({super.key, this.caricaFile = _scegliCsv});
  final CaricaFile caricaFile;

  @override
  State<ImportaRevolut> createState() => _ImportaRevolutState();
}

class _ImportaRevolutState extends State<ImportaRevolut> {
  String? _nomeFile;
  String? _testo;
  String? _errore;
  String? _cointestato;
  bool _girocontiCointestato = true;
  EsitoImportRevolut? _esito;

  Future<void> _apri() async {
    final scelto = await widget.caricaFile();
    if (scelto == null) return;
    setState(() {
      _nomeFile = scelto.nome;
      _testo = scelto.testo;
      _cointestato = null;
      _analizza();
    });
  }

  void _analizza() {
    try {
      _errore = null;
      final grezzo = leggiEstrattoRevolut(_testo!);
      _cointestato ??= RiepilogoImport.da(grezzo).cointestatoSuggerito;
      _esito = (_cointestato != null && _girocontiCointestato)
          ? leggiEstrattoRevolut(_testo!, contiPropri: [_cointestato!])
          : grezzo;
    } on FormatoRevolutNonRiconosciuto catch (e) {
      _esito = null;
      _errore = e.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final esito = _esito;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Importa estratto conto Revolut'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _apri,
              icon: const Icon(Icons.upload_file),
              label: Text(_nomeFile == null ? 'Scegli file CSV' : 'Cambia file'),
            ),
          ),
        ],
      ),
      body: _errore != null
          ? _Messaggio(icona: Icons.error_outline, testo: _errore!)
          : esito == null
          ? const _Messaggio(
              icona: Icons.upload_file,
              testo:
                  'Dall\'app Revolut: conto > Estratto conto > Excel/CSV.\n'
                  'Scegli il file per vedere l\'anteprima dei movimenti.',
            )
          : _Anteprima(
              nomeFile: _nomeFile!,
              esito: esito,
              cointestato: _cointestato,
              girocontiCointestato: _girocontiCointestato,
              onGirocontiCambiato: (v) => setState(() {
                _girocontiCointestato = v;
                _analizza();
              }),
            ),
    );
  }
}

class _Messaggio extends StatelessWidget {
  const _Messaggio({required this.icona, required this.testo});
  final IconData icona;
  final String testo;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icona, size: 48),
          const SizedBox(height: 12),
          Text(testo, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _Anteprima extends StatelessWidget {
  const _Anteprima({
    required this.nomeFile,
    required this.esito,
    required this.cointestato,
    required this.girocontiCointestato,
    required this.onGirocontiCambiato,
  });

  final String nomeFile;
  final EsitoImportRevolut esito;
  final String? cointestato;
  final bool girocontiCointestato;
  final ValueChanged<bool> onGirocontiCambiato;

  @override
  Widget build(BuildContext context) {
    final r = RiepilogoImport.da(esito);
    final schema = Theme.of(context).colorScheme;
    final movimenti = [...esito.movimenti]..sort((a, b) => b.data.compareTo(a.data));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '$nomeFile · ${esito.righeLette} righe · ${r.movimenti} movimenti'
          '${r.dal != null ? ' · dal ${data(r.dal!)} al ${data(r.al!)}' : ''}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Totale('Entrate', r.entrateCent, schema.primary),
            _Totale('Uscite', r.usciteCent, schema.error),
            _Totale('Giroconti netti', r.girocontiCent, schema.secondary),
            _Totale('Commissioni', r.commissioniCent, schema.tertiary),
          ],
        ),
        if (cointestato != null) ...[
          const SizedBox(height: 12),
          SwitchListTile(
            value: girocontiCointestato,
            onChanged: onGirocontiCambiato,
            title: Text('"$cointestato" è il nostro conto cointestato'),
            subtitle: const Text(
              'I trasferimenti con questo conto diventano giroconti: non contano come spese o entrate.',
            ),
          ),
        ],
        if (Servizi.maybeOf(context) != null) ...[
          const SizedBox(height: 12),
          _Salvataggio(
            key: ValueKey(esito),
            esito: esito,
            nomeFile: nomeFile,
            estrattoPersonale: cointestato != null,
          ),
        ],
        if (esito.scartate.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '${esito.scartate.length} righe non importate: '
            '${esito.scartate.map((s) => 'riga ${s.numeroRiga} (${s.dettaglio})').join(', ')}',
          ),
        ],
        const Divider(height: 32),
        for (final m in movimenti) _RigaMovimento(m),
      ],
    );
  }
}

const _nomiProdotto = {
  ProdottoRevolut.corrente: 'Conto (Attuale)',
  ProdottoRevolut.risparmi: 'Salvadanaio (Risparmi)',
  ProdottoRevolut.deposito: 'Deposito',
  ProdottoRevolut.altro: 'Altro prodotto',
};

/// Sceglie in quale conto dell'app finisce ogni prodotto dell'estratto e salva.
class _Salvataggio extends StatefulWidget {
  const _Salvataggio({
    super.key,
    required this.esito,
    required this.nomeFile,
    required this.estrattoPersonale,
  });

  final EsitoImportRevolut esito;
  final String nomeFile;

  /// L'estratto ha trasferimenti verso un conto cointestato: e' un conto personale.
  final bool estrattoPersonale;

  @override
  State<_Salvataggio> createState() => _SalvataggioState();
}

class _SalvataggioState extends State<_Salvataggio> {
  Stream<List<Conto>>? _conti;
  Stream<List<Spazio>>? _spazi;
  final _scelte = <ProdottoRevolut, String?>{};
  bool _salvando = false;
  String? _risultato;

  late final List<ProdottoRevolut> _prodotti = {
    for (final m in widget.esito.movimenti) m.riga.prodottoNormalizzato,
  }.toList()..sort((a, b) => a.index.compareTo(b.index));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _conti ??= archivio.conti();
    _spazi ??= archivio.spazi();
  }

  /// Proposta iniziale: conto corrente e salvadanaio dello spazio giusto.
  String? _proposta(ProdottoRevolut p, List<Conto> conti) {
    final tipo = switch (p) {
      ProdottoRevolut.corrente => 'corrente',
      ProdottoRevolut.risparmi => 'salvadanaio',
      _ => null,
    };
    if (tipo == null) return null;
    final adatti = conti.where((c) => c.tipo == tipo && c.spazioCondiviso != widget.estrattoPersonale);
    return adatti.length == 1 ? adatti.first.id : null;
  }

  Future<void> _salva() async {
    final archivio = Servizi.of(context).archivio;
    setState(() {
      _salvando = true;
      _risultato = null;
    });
    try {
      final esito = await archivio.importaRevolut(
        esito: widget.esito,
        contoPerProdotto: {
          for (final e in _scelte.entries)
            if (e.value != null) e.key: e.value!,
        },
        nomeFile: widget.nomeFile,
      );
      _risultato = [
        esito.importati == 1 ? 'Salvato 1 movimento' : 'Salvati ${esito.importati} movimenti',
        if (esito.giaPresenti > 0) '${esito.giaPresenti} erano già presenti',
        if (esito.senzaConto > 0) '${esito.senzaConto} non salvati perché senza conto',
        if (esito.categorizzati > 0) '${esito.categorizzati} già categorizzati con le tue regole',
        if (esito.collegatiScadenze > 0) '${esito.collegatiScadenze} pagamenti di scadenze riconosciuti',
        if (esito.saldiImpostati > 0) 'saldo di partenza preso dall\'estratto',
      ].join(' · ');
    } catch (e) {
      _risultato = 'Salvataggio non riuscito: $e';
    }
    if (mounted) setState(() => _salvando = false);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return StreamBuilder<List<Spazio>>(
      stream: _spazi,
      builder: (context, sp) => StreamBuilder<List<Conto>>(
        stream: _conti,
        builder: (context, s) {
          final conti = s.data;
          final spazi = sp.data ?? const <Spazio>[];
          if (conti == null) return const SizedBox.shrink();
          for (final p in _prodotti) {
            if (_scelte[p] != null && !conti.any((c) => c.id == _scelte[p])) _scelte.remove(p);
            _scelte.putIfAbsent(p, () => _proposta(p, conti));
          }
          final pronto = _scelte.values.any((v) => v != null);
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dove salvare i movimenti', style: testo.titleMedium),
                  const SizedBox(height: 4),
                  const Text('Importare di nuovo lo stesso estratto non crea doppioni.'),
                  const SizedBox(height: 12),
                  if (conti.isEmpty)
                    const Text('Non ci sono ancora conti: creali dal Cruscotto o con "Aggiungi conto".'),
                  for (final p in _prodotti)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DropdownButtonFormField<String?>(
                        isExpanded: true,
                        key: ValueKey('conto-${p.name}'),
                        initialValue: _scelte[p],
                        decoration: InputDecoration(labelText: _nomiProdotto[p]),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('Non importare')),
                          for (final c in conti)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text('${c.nome} · ${c.spazioCondiviso ? 'condiviso' : 'personale'}'),
                            ),
                        ],
                        onChanged: (v) => setState(() => _scelte[p] = v),
                      ),
                    ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: pronto && !_salvando ? _salva : null,
                        icon: const Icon(Icons.save_alt),
                        label: const Text('Salva movimenti'),
                      ),
                      if (spazi.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => aggiungiConto(context, spazi),
                          icon: const Icon(Icons.add),
                          label: const Text('Aggiungi conto'),
                        ),
                    ],
                  ),
                  if (_risultato != null) ...[
                    const SizedBox(height: 12),
                    Text(_risultato!, style: testo.bodyMedium),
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

class _Totale extends StatelessWidget {
  const _Totale(this.etichetta, this.centesimi, this.colore);
  final String etichetta;
  final int centesimi;
  final Color colore;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 180,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etichetta, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(euro(centesimi), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: colore)),
          ],
        ),
      ),
    ),
  );
}

class _RigaMovimento extends StatelessWidget {
  const _RigaMovimento(this.m);
  final MovimentoProposto m;

  static const _etichette = {
    TipoMovimento.uscita: 'Uscita',
    TipoMovimento.entrata: 'Entrata',
    TipoMovimento.giroconto: 'Giroconto',
    TipoMovimento.rimborso: 'Rimborso',
  };

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final colore = m.tipo == TipoMovimento.giroconto
        ? schema.onSurfaceVariant
        : (m.importoCent < 0 ? schema.error : schema.primary);
    final dettagli = [
      dataBreve(m.data),
      _etichette[m.tipo]!,
      if (m.riga.prodottoNormalizzato == ProdottoRevolut.risparmi) 'Salvadanaio',
      if (m.eCommissione) 'Commissione',
    ].join(' · ');
    return ListTile(
      dense: true,
      title: Text(m.controparte ?? m.descrizione, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(dettagli),
      trailing: Text(
        euro(m.importoCent),
        style: TextStyle(color: colore, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
