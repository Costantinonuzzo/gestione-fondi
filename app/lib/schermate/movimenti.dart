import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/sezione.dart';
import '../dati/archivio.dart';
import '../dati/interessi_deposito.dart' show ArchivioInteressiDeposito;
import '../dati/ricerca.dart';
import '../dati/servizi.dart';
import 'amici.dart';
import 'garanzie.dart';
import 'banca.dart';
import 'dettaglio_movimento.dart';
import 'etichette.dart';
import 'filtri_movimenti.dart';
import 'importa_estratto.dart';
import 'nuovo_movimento.dart';
import '../comune/fab.dart';

/// Elenco dei movimenti della sezione scelta (tutti, personali o di coppia),
/// raggruppati per giorno, con ricerca e filtri (periodo, importo, tipo, conto,
/// categoria, etichetta, scontrino).
class Movimenti extends StatefulWidget {
  const Movimenti({super.key});

  @override
  State<Movimenti> createState() => _MovimentiState();
}

class _MovimentiState extends State<Movimenti> {
  static final _giorno = DateFormat('EEEE d MMMM yyyy', 'it_IT');
  Stream<List<VoceMovimento>>? _movimenti;
  Stream<AlberoCategorie>? _categorie;
  var _filtro = const FiltroMovimenti();
  final _ricerca = TextEditingController();
  Stream<List<FiltroSalvato>>? _salvati;

  @override
  void dispose() {
    _ricerca.dispose();
    super.dispose();
  }

  void _usa(FiltroMovimenti f) => setState(() {
    _filtro = f;
    _ricerca.text = f.testo;
  });

  Future<void> _salvaRicerca() async {
    final filtri = ArchivioFiltri(Servizi.of(context).archivio);
    final nome = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Salva la ricerca'),
        content: TextField(
          controller: nome,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'es. Spese auto, Cene fuori'),
          onSubmitted: (_) => Navigator.pop(context, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salva')),
        ],
      ),
    );
    if (ok != true || nome.text.trim().isEmpty) return;
    await filtri.salva(nome.text, _filtro);
    if (mounted) _avvisa('Ricerca "${nome.text.trim()}" salvata: la trovi tra i filtri');
  }

  Future<void> _eliminaRicerca(FiltroSalvato f) async {
    final filtri = ArchivioFiltri(Servizi.of(context).archivio);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare la ricerca "${f.nome}"?'),
        content: const Text('I movimenti non cambiano: sparisce solo la scorciatoia.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok == true) await filtri.elimina(f.nome);
  }

  /// Movimenti scelti per una modifica multipla (vuoto = nessuna selezione).
  final _scelti = <String>{};
  List<VoceMovimento> _visibili = const [];

  List<VoceMovimento> get _selezionati => [
    for (final m in _visibili)
      if (_scelti.contains(m.id)) m,
  ];

  void _scegli(VoceMovimento m) => setState(() {
    if (!_scelti.remove(m.id)) _scelti.add(m.id);
  });

  void _avvisa(String testo) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));

  Future<void> _categoriaATutti() async {
    final scelti = _selezionati;
    if (scelti.isEmpty) return;
    final archivio = Servizi.of(context).archivio;
    final tipo = tipoCategoriaPer(scelti.first);
    final c = await scegliCategoria(context, tipo: tipo);
    if (c == null || !mounted) return;
    final adatti = [
      for (final m in scelti)
        if (tipoCategoriaPer(m) == tipo) m,
    ];
    final n = await archivio.assegnaCategoriaATutti(adatti, c.id);
    if (!mounted) return;
    setState(_scelti.clear);
    final saltati = scelti.length - n;
    _avvisa(
      'Categoria "${c.nome}" a $n movimenti'
      '${saltati > 0 ? ' ($saltati saltati: trasferimenti, divisi o di altro tipo)' : ''}',
    );
  }

  Future<void> _etichettaATutti() async {
    final scelti = _selezionati;
    if (scelti.isEmpty) return;
    final etichette = Servizi.of(context).archivio.etichette;
    final spazi = {for (final m in scelti) m.spaceId};
    String? nome;
    if (spazi.length == 1) {
      final e = await scegliEtichetta(context, spaceId: spazi.single);
      nome = e?.nome;
    } else {
      nome = await _chiediNome();
    }
    if (nome == null || nome.trim().isEmpty || !mounted) return;
    final perSpazio = {for (final s in spazi) s: await etichette.trovaOCrea(s, nome)};
    for (final m in scelti) {
      await etichette.aggiungi(transactionId: m.id, etichetta: perSpazio[m.spaceId]!);
    }
    if (!mounted) return;
    setState(_scelti.clear);
    _avvisa('Etichetta #${perSpazio.values.first.nome} a ${scelti.length} movimenti');
  }

  Future<String?> _chiediNome() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Etichetta'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'es. vacanze'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Aggiungi')),
        ],
      ),
    );
  }

  Future<void> _trasferimentoATutti() async {
    final scelti = _selezionati;
    if (scelti.isEmpty) return;
    final n = await Servizi.of(context).archivio.segnaTrasferimentoATutti(scelti, trasferimento: true);
    if (!mounted) return;
    setState(_scelti.clear);
    _avvisa('$n movimenti segnati come trasferimento interno');
  }

  PreferredSizeWidget _barraSelezione() => AppBar(
    leading: IconButton(
      tooltip: 'Annulla la selezione',
      onPressed: () => setState(_scelti.clear),
      icon: const Icon(Icons.close),
    ),
    title: Text(_scelti.length == 1 ? '1 selezionato' : '${_scelti.length} selezionati'),
    actions: [
      IconButton(
        tooltip: 'Seleziona tutti quelli in elenco',
        onPressed: () => setState(() => _scelti.addAll(_visibili.map((m) => m.id))),
        icon: const Icon(Icons.select_all),
      ),
      TextButton.icon(
        onPressed: _categoriaATutti,
        icon: const Icon(Icons.label_outline),
        label: const Text('Categoria'),
      ),
      TextButton.icon(
        onPressed: _etichettaATutti,
        icon: const Icon(Icons.sell_outlined),
        label: const Text('Etichetta'),
      ),
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: TextButton.icon(
          onPressed: _trasferimentoATutti,
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Trasferimento'),
        ),
      ),
    ],
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _movimenti ??= archivio.movimenti(limite: 5000);
    _categorie ??= archivio.categorie();
    _salvati ??= ArchivioFiltri(archivio).salvati();
  }

  Future<void> _apriFiltri(List<VoceMovimento> movimenti, AlberoCategorie? albero) async {
    final f = await apriFiltri(context, filtro: _filtro, movimenti: movimenti, albero: albero);
    if (f != null && mounted) _usa(f);
  }

  @override
  Widget build(BuildContext context) {
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        floatingActionButton: nascosto
            ? null
            : _scelti.isNotEmpty
            ? null
            : BottoneNuovo(
                heroTag: 'nuovo-dai-movimenti',
                onPressed: () => apriNuovoMovimento(context),
                testo: 'Nuovo movimento',
              ),
        appBar: _scelti.isNotEmpty
            ? _barraSelezione()
            : AppBar(
                title: const Text('Movimenti'),
                actions: [
                  IconButton(
                    tooltip: 'Amici e rimborsi',
                    onPressed: () => apriAmici(context),
                    icon: const Icon(Icons.people_alt_outlined),
                  ),
                  IconButton(
                    tooltip: 'Garanzie',
                    onPressed: () => apriGaranzie(context),
                    icon: const Icon(Icons.verified_user_outlined),
                  ),
                  if (Servizi.of(context).banca != null)
                    IconButton(
                      tooltip: 'Banca: collegamento e aggiornamento',
                      onPressed: () => apriBanca(context),
                      icon: const Icon(Icons.account_balance_outlined),
                    ),
                  IconButton(
                    tooltip: 'Importa estratto conto',
                    onPressed: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const ImportaEstratto())),
                    icon: const Icon(Icons.upload_file_outlined),
                  ),
                  const SizedBox(width: 4),
                ],
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(64),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: SearchBar(
                      controller: _ricerca,
                      hintText: schermoStretto(context)
                          ? 'Cerca movimenti…'
                          : 'Cerca movimenti, categorie, importi…',
                      leading: const Icon(Icons.search),
                      onChanged: (v) => setState(() => _filtro = _filtro.copia(testo: v.trim())),
                    ),
                  ),
                ),
              ),
        body: StreamBuilder<List<FiltroSalvato>>(
          stream: _salvati,
          builder: (context, salvati) => StreamBuilder<AlberoCategorie>(
            stream: _categorie,
            builder: (context, cat) => StreamBuilder<List<VoceMovimento>>(
              stream: _movimenti,
              builder: (context, s) {
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final albero = cat.data;
                final tutti = s.data!;
                final daFare = tutti.where((m) => m.daCategorizzare).length;
                final conti = <String, String>{for (final m in tutti) m.accountId: m.conto};
                final elenco = tutti.where((m) => _filtro.corrisponde(m, albero: albero)).toList();
                _visibili = elenco;
                final filtri = Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        avatar: const Icon(Icons.tune, size: 18),
                        label: Text(_filtro.avanzati == 0 ? 'Filtri' : 'Filtri (${_filtro.avanzati})'),
                        selected: _filtro.avanzati > 0,
                        showCheckmark: false,
                        onSelected: (_) => _apriFiltri(tutti, albero),
                      ),
                      ...?salvati.data?.map(
                        (f) => GestureDetector(
                          onLongPress: () => _eliminaRicerca(f),
                          onSecondaryTap: () => _eliminaRicerca(f),
                          child: ActionChip(
                            avatar: const Icon(Icons.bookmark_outline, size: 18),
                            label: Text(f.nome),
                            tooltip: 'Ricerca salvata: tieni premuto per eliminarla',
                            onPressed: () => _usa(f.filtro),
                          ),
                        ),
                      ),
                      if (!_filtro.vuoto)
                        ActionChip(
                          avatar: const Icon(Icons.bookmark_add_outlined, size: 18),
                          label: const Text('Salva ricerca'),
                          onPressed: _salvaRicerca,
                        ),
                      if (_scelti.isEmpty)
                        ActionChip(
                          avatar: const Icon(Icons.checklist, size: 18),
                          label: const Text('Seleziona'),
                          tooltip: 'Scegli più movimenti per cambiarli insieme',
                          onPressed: elenco.isEmpty
                              ? null
                              : () => setState(() => _scelti.add(elenco.first.id)),
                        ),
                      FilterChip(
                        label: Text('Da categorizzare ($daFare)'),
                        selected: _filtro.soloDaCategorizzare,
                        onSelected: (v) => setState(() => _filtro = _filtro.copia(soloDaCategorizzare: v)),
                      ),
                      for (final (nome, senza) in filtriAttivi(_filtro, conti: conti, albero: albero))
                        InputChip(
                          label: Text(nome),
                          onPressed: () => _apriFiltri(tutti, albero),
                          onDeleted: () => setState(() => _filtro = senza),
                        ),
                    ],
                  ),
                );
                const sezione = SceltaSezione(padding: EdgeInsets.fromLTRB(16, 8, 16, 0));
                if (elenco.isEmpty) {
                  return ListView(
                    children: [
                      sezione,
                      if (tutti.isNotEmpty) filtri,
                      if (_filtro.vuoto) const InAttesa(),
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          tutti.isEmpty
                              ? 'Ancora nessun movimento.\nImporta un estratto conto (Revolut o un\'altra banca) con il pulsante in alto.'
                              : _filtro.soloDaCategorizzare && _filtro.testo.isEmpty && _filtro.avanzati == 0
                              ? 'Tutti i movimenti hanno una categoria.'
                              : 'Nessun movimento trovato.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  );
                }
                final righe = <Widget>[sezione, filtri];
                if (_filtro.vuoto) righe.add(const InAttesa());
                if (!_filtro.vuoto) {
                  final totali = TotaliRicerca(elenco);
                  righe.add(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        [
                          totali.numero == 1 ? '1 movimento' : '${totali.numero} movimenti',
                          if (totali.usciteCent != 0) 'uscite ${euro(totali.usciteCent)}',
                          if (totali.entrateCent != 0) 'entrate ${euro(totali.entrateCent)}',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  );
                }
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
                  righe.add(
                    RigaVoce(
                      m,
                      albero: albero,
                      selezionato: _scelti.isEmpty ? null : _scelti.contains(m.id),
                      onTap: () => _scelti.isEmpty ? apriMovimento(context, m, albero) : _scegli(m),
                      onLongPress: () => _scegli(m),
                    ),
                  );
                }
                return ListView(padding: const EdgeInsets.only(bottom: 88), children: righe);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Movimenti che la banca mostra ma non ha ancora contabilizzato: si vedono
/// in cima, in grigio, e diventano movimenti veri quando la banca li registra.
class InAttesa extends StatefulWidget {
  const InAttesa({super.key});

  @override
  State<InAttesa> createState() => _InAttesaState();
}

class _InAttesaState extends State<InAttesa> {
  Stream<List<VoceInAttesa>>? _stream;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream ??= Servizi.of(context).archivio.inAttesa();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<VoceInAttesa>>(
      stream: _stream,
      builder: (context, s) {
        final elenco = s.data ?? const <VoceInAttesa>[];
        if (elenco.isEmpty) return const SizedBox.shrink();
        final schema = Theme.of(context).colorScheme;
        final totale = elenco.fold<int>(0, (t, m) => t + m.importoCent);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Tooltip(
                message:
                    'La banca li ha già visti ma non li ha ancora registrati: possono cambiare. '
                    'Non contano nei totali finché non diventano movimenti.',
                child: Text('In attesa · ${euro(totale)}', style: Theme.of(context).textTheme.labelLarge),
              ),
            ),
            for (final m in elenco)
              ListTile(
                dense: true,
                leading: Icon(Icons.hourglass_top, color: schema.onSurfaceVariant),
                title: Text(
                  m.descrizione,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: schema.onSurfaceVariant),
                ),
                subtitle: Text('${dataBreve(m.data)} · ${m.conto} · non ancora contabilizzato'),
                trailing: Text(
                  euro(m.importoCent),
                  style: TextStyle(
                    color: schema.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class RigaVoce extends StatelessWidget {
  const RigaVoce(this.m, {super.key, this.albero, this.onTap, this.onLongPress, this.selezionato});
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// null = nessuna selezione in corso; altrimenti la riga mostra la casella.
  final bool? selezionato;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final giroconto = m.tipo == 'giroconto';
    // una correzione del saldo (valore aggiornato a mano, allineamento alla banca)
    // non sposta soldi fra due conti: non e' un giroconto vero
    final correzione =
        giroconto &&
        (m.descrizione == descrizioneAggiornamentoValore ||
            m.descrizione == ArchivioInteressiDeposito.descrizioneAllineamento);
    final colore = giroconto ? schema.onSurfaceVariant : (m.importoCent < 0 ? schema.error : schema.primary);
    final dettagli = [
      if (correzione)
        'Correzione del saldo'
      else if (giroconto)
        'Giroconto'
      else if (m.categorie.isNotEmpty)
        m.categorie,
      m.conto,
      if (m.etichette.isNotEmpty) m.etichette.map((e) => '#$e').join(' '),
    ].join(' · ');
    final conCategoria = !giroconto && albero != null && m.categoryId != null && !m.daCategorizzare;
    return ListTile(
      dense: true,
      onTap: onTap,
      onLongPress: onLongPress,
      selected: selezionato ?? false,
      leading: selezionato != null
          ? Checkbox(value: selezionato, onChanged: (_) => onTap?.call())
          : conCategoria
          ? IconaModulo(
              iconaCategoria(albero!, m.categoryId),
              colore: coloreCategoria(albero!, m.categoryId),
              dimensione: 36,
            )
          : IconaModulo(
              giroconto
                  ? Icons.swap_horiz
                  : m.daCategorizzare
                  ? Icons.help_outline
                  : m.importoCent < 0
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
              colore: m.daCategorizzare && !giroconto ? schema.tertiary : colore,
              dimensione: 36,
            ),
      title: Text(
        m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(dettagli, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.numeroScontrini > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: 'Con scontrino',
                child: Icon(Icons.receipt_outlined, size: 16, color: schema.onSurfaceVariant),
              ),
            ),
          Text(euro(m.importoCent), style: Theme.of(context).textTheme.titleSmall?.copyWith(color: colore)),
        ],
      ),
    );
  }
}
