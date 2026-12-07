import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';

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

/// Anteprima dell'import di un estratto conto Revolut.
/// Il salvataggio nel database arriva con la sincronizzazione (Fase 0, passo successivo).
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
                  testo: 'Dall\'app Revolut: conto > Estratto conto > Excel/CSV.\n'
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
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icona, size: 48),
            const SizedBox(height: 12),
            Text(testo, textAlign: TextAlign.center),
          ]),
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
        Wrap(spacing: 12, runSpacing: 12, children: [
          _Totale('Entrate', r.entrateCent, schema.primary),
          _Totale('Uscite', r.usciteCent, schema.error),
          _Totale('Giroconti netti', r.girocontiCent, schema.secondary),
          _Totale('Commissioni', r.commissioniCent, schema.tertiary),
        ]),
        if (cointestato != null) ...[
          const SizedBox(height: 12),
          SwitchListTile(
            value: girocontiCointestato,
            onChanged: onGirocontiCambiato,
            title: Text('"$cointestato" è il nostro conto cointestato'),
            subtitle: const Text(
                'I trasferimenti con questo conto diventano giroconti: non contano come spese o entrate.'),
          ),
        ],
        if (esito.scartate.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${esito.scartate.length} righe non importate: '
              '${esito.scartate.map((s) => 'riga ${s.numeroRiga} (${s.dettaglio})').join(', ')}'),
        ],
        const Divider(height: 32),
        for (final m in movimenti) _RigaMovimento(m),
      ],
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(etichetta, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              Text(euro(centesimi),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: colore)),
            ]),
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
      trailing: Text(euro(m.importoCent),
          style: TextStyle(color: colore, fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}
