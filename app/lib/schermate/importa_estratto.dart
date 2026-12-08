import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/estratti.dart';
import '../dati/servizi.dart';

/// Restituisce nome e contenuto del file scelto, o null se l'utente annulla.
typedef CaricaFile = Future<({String nome, Uint8List byte})?> Function();

Future<({String nome, Uint8List byte})?> _scegliFile() async {
  final file = await FilePicker.pickFile(
    dialogTitle: 'Scegli l\'estratto conto (CSV o Excel)',
    type: FileType.custom,
    allowedExtensions: const ['csv', 'txt', 'xlsx', 'xls'],
  );
  if (file == null) return null;
  return (nome: file.name, byte: await file.readAsBytes());
}

/// Anteprima e salvataggio dell'import di un estratto conto: Revolut o
/// un'altra banca (CSV, Excel), con le colonne riconosciute o scelte a mano.
class ImportaEstratto extends StatefulWidget {
  const ImportaEstratto({super.key, this.caricaFile = _scegliFile});
  final CaricaFile caricaFile;

  @override
  State<ImportaEstratto> createState() => _ImportaEstrattoState();
}

class _ImportaEstrattoState extends State<ImportaEstratto> {
  String? _nomeFile;
  List<List<String>>? _righe;
  String? _errore;
  String? _cointestato;
  bool _girocontiCointestato = true;
  EsitoImportRevolut? _esito;

  /// Estratto di un'altra banca: tabella, colonne scelte e conto ricordato.
  TabellaEstratto? _tabella;
  MappaturaEstratto? _mappatura;
  String? _contoRicordato;
  bool _formatoRicordato = false;

  bool get _generico => _tabella != null;

  Future<void> _apri() async {
    final scelto = await widget.caricaFile();
    if (scelto == null || !mounted) return;
    final archivio = Servizi.maybeOf(context)?.archivio;
    FileEstratto file;
    try {
      file = leggiFileEstratto(scelto.byte, decomprimi: ZLibDecoder(raw: true).convert);
    } on FileEstrattoNonLeggibile catch (e) {
      setState(() {
        _nomeFile = scelto.nome;
        _righe = null;
        _esito = null;
        _errore = e.messaggio;
      });
      return;
    }
    TabellaEstratto? tabella;
    MappaturaEstratto? mappatura;
    FormatoRicordato? ricordato;
    try {
      leggiRigheRevolut(file.righe);
    } on FormatoRevolutNonRiconosciuto {
      tabella = tabellaEstratto(file.righe);
      ricordato = archivio == null ? null : await archivio.formatoEstratto(tabella);
      mappatura = ricordato?.mappatura ?? indovinaMappatura(tabella);
    }
    if (!mounted) return;
    setState(() {
      _nomeFile = scelto.nome;
      _righe = file.righe;
      _tabella = tabella;
      _mappatura = mappatura;
      _contoRicordato = ricordato?.contoId;
      _formatoRicordato = ricordato != null;
      _cointestato = null;
      _analizza();
    });
  }

  void _analizza() {
    _errore = null;
    final righe = _righe;
    if (righe == null) return;
    final tabella = _tabella;
    if (tabella == null) {
      final grezzo = leggiRigheRevolut(righe);
      _cointestato ??= RiepilogoImport.da(grezzo).cointestatoSuggerito;
      _esito = (_cointestato != null && _girocontiCointestato)
          ? leggiRigheRevolut(righe, contiPropri: [_cointestato!])
          : grezzo;
      return;
    }
    final mappatura = _mappatura!;
    if (tabella.righe.isEmpty) {
      _esito = null;
      _errore = 'Nel file non ci sono movimenti.';
      return;
    }
    if (!mappatura.completa) {
      _esito = null;
      return;
    }
    final grezzo = leggiEstrattoGenerico(tabella, mappatura);
    _cointestato ??= RiepilogoImport.da(grezzo).cointestatoSuggerito;
    _esito = (_cointestato != null && _girocontiCointestato)
        ? leggiEstrattoGenerico(tabella, mappatura, contiPropri: [_cointestato!])
        : grezzo;
  }

  Future<void> _salvato(Map<ProdottoRevolut, String> conti) async {
    final archivio = Servizi.maybeOf(context)?.archivio;
    final tabella = _tabella, mappatura = _mappatura;
    if (archivio == null || tabella == null || mappatura == null) return;
    await archivio.ricordaFormatoEstratto(tabella, mappatura, contoId: conti[ProdottoRevolut.corrente]);
  }

  @override
  Widget build(BuildContext context) {
    final esito = _esito;
    final colonne = _generico
        ? _Colonne(
            tabella: _tabella!,
            mappatura: _mappatura!,
            ricordato: _formatoRicordato,
            onCambia: (m) => setState(() {
              _mappatura = m;
              _cointestato = null;
              _analizza();
            }),
          )
        : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Importa estratto conto'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _apri,
              icon: const Icon(Icons.upload_file),
              label: Text(_nomeFile == null ? 'Scegli file' : 'Cambia file'),
            ),
          ),
        ],
      ),
      body: _errore != null
          ? _Messaggio(icona: Icons.error_outline, testo: _errore!)
          : _righe == null
          ? const _Messaggio(
              icona: Icons.upload_file,
              testo:
                  'Revolut: dall\'app, conto > Estratto conto > Excel o CSV.\n'
                  'Altre banche: dall\'home banking scarica l\'elenco dei movimenti in CSV o Excel.\n'
                  'Scegli il file per vedere l\'anteprima dei movimenti.',
            )
          : esito == null
          ? ListView(padding: const EdgeInsets.all(16), children: [?colonne])
          : _Anteprima(
              nomeFile: _nomeFile!,
              esito: esito,
              sopra: colonne,
              generico: _generico,
              contoProposto: _contoRicordato,
              onSalvato: _salvato,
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

const _ordineCampi = [
  CampoEstratto.data,
  CampoEstratto.descrizione,
  CampoEstratto.dettagli,
  CampoEstratto.importo,
  CampoEstratto.entrate,
  CampoEstratto.uscite,
  CampoEstratto.segno,
  CampoEstratto.saldo,
  CampoEstratto.valuta,
  CampoEstratto.controparte,
];

/// Quale colonna del file contiene data, descrizione, importo, ...
class _Colonne extends StatelessWidget {
  const _Colonne({
    required this.tabella,
    required this.mappatura,
    required this.ricordato,
    required this.onCambia,
  });

  final TabellaEstratto tabella;
  final MappaturaEstratto mappatura;
  final bool ricordato;
  final ValueChanged<MappaturaEstratto> onCambia;

  String _etichetta(int i) {
    final esempio = tabella.esempi(i, quanti: 1);
    final nome = tabella.intestazione[i];
    if (esempio.isEmpty) return nome;
    final e = esempio.first;
    return '$nome · es. ${e.length > 28 ? '${e.substring(0, 27)}…' : e}';
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final usate = [
      for (final c in _ordineCampi)
        if (mappatura[c] case final i?) '${c.nome}: ${tabella.intestazione[i]}',
    ];
    final completa = mappatura.completa;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: !completa,
        shape: const Border(),
        leading: Icon(completa ? Icons.table_chart_outlined : Icons.warning_amber_outlined),
        title: Text(
          completa
              ? (ricordato ? 'Colonne del file (come l\'ultima volta)' : 'Colonne del file riconosciute')
              : 'Indica le colonne del file',
        ),
        subtitle: Text(
          completa ? usate.join(' · ') : 'Manca ${mappatura.mancanti.join(', ')}. Sceglila qui sotto.',
          maxLines: completa ? 2 : null,
          overflow: completa ? TextOverflow.ellipsis : null,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Per l\'importo basta una colonna con il segno, oppure le colonne Entrate e Uscite separate.',
            style: testo.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in _ordineCampi)
                SizedBox(
                  width: 300,
                  child: DropdownButtonFormField<int?>(
                    key: ValueKey('colonna-${c.name}-${mappatura[c]}'),
                    isExpanded: true,
                    initialValue: mappatura[c],
                    decoration: InputDecoration(labelText: c.nome),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Nessuna')),
                      for (var i = 0; i < tabella.colonne; i++)
                        DropdownMenuItem<int?>(
                          value: i,
                          child: Text(_etichetta(i), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (i) => onCambia(mappatura.con(c, i)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: mappatura.invertiSegno,
            onChanged: (v) => onCambia(mappatura.conSegnoInvertito(v)),
            title: const Text('Inverti il segno degli importi'),
            subtitle: const Text('Attivalo se nell\'anteprima le spese risultano entrate.'),
          ),
        ],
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
    this.sopra,
    this.generico = false,
    this.contoProposto,
    this.onSalvato,
    required this.cointestato,
    required this.girocontiCointestato,
    required this.onGirocontiCambiato,
  });

  final String nomeFile;
  final EsitoImportRevolut esito;

  /// La scelta delle colonne, per gli estratti di altre banche.
  final Widget? sopra;
  final bool generico;
  final String? contoProposto;
  final Future<void> Function(Map<ProdottoRevolut, String> conti)? onSalvato;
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
        if (sopra != null) ...[sopra!, const SizedBox(height: 12)],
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
            generico: generico,
            contoProposto: contoProposto,
            onSalvato: onSalvato,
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
    this.generico = false,
    this.contoProposto,
    this.onSalvato,
  });

  final EsitoImportRevolut esito;
  final String nomeFile;

  /// Estratto di un'altra banca: un solo conto, proposto quello dell'ultima volta.
  final bool generico;
  final String? contoProposto;
  final Future<void> Function(Map<ProdottoRevolut, String> conti)? onSalvato;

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
    if (widget.generico) {
      final ricordato = widget.contoProposto;
      return conti.any((c) => c.id == ricordato) ? ricordato : null;
    }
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
      final scelte = {
        for (final e in _scelte.entries)
          if (e.value != null) e.key: e.value!,
      };
      final esito = await archivio.importaRevolut(
        esito: widget.esito,
        contoPerProdotto: scelte,
        nomeFile: widget.nomeFile,
        formato: widget.generico ? 'csv_generico' : 'revolut_csv',
      );
      await widget.onSalvato?.call(scelte);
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
                        decoration: InputDecoration(
                          labelText: widget.generico ? 'Conto in cui salvarli' : _nomiProdotto[p],
                        ),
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
