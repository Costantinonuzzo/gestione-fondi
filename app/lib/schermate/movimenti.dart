import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/blocchi.dart';
import '../comune/intestazione.dart';
import '../comune/moduli.dart';
import '../comune/ricerca.dart';
import '../comune/sezione.dart';
import '../dati/archivio.dart';
import '../dati/interessi_deposito.dart' show ArchivioInteressiDeposito;
import '../dati/ricerca.dart';
import '../dati/servizi.dart';
import 'aggiungi.dart';
import 'amici.dart';
import 'garanzie.dart';
import 'banca.dart';
import 'dettaglio_movimento.dart';
import 'elenco_giorni.dart';
import 'etichette.dart';
import 'filtri_movimenti.dart';
import 'importa_estratto.dart';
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
  Stream<List<VoceMovimento>>? _movimenti;
  Stream<AlberoCategorie>? _categorie;
  var _filtro = const FiltroMovimenti();
  final _ricerca = TextEditingController();
  Stream<List<FiltroSalvato>>? _salvati;

  /// Il movimento aperto nel riquadro a destra (solo sul PC largo).
  String? _aperto;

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
    if (mounted) _avvisa('Ricerca "${nome.text.trim()}" salvata: la ritrovi nel segnalibro della ricerca');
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

  /// "1 movimento", "3 movimenti".
  static String _nMovimenti(int n) => n == 1 ? '1 movimento' : '$n movimenti';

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
      'Categoria "${c.nome}" a ${_nMovimenti(n)}'
      '${saltati > 0 ? ' (${saltati == 1 ? '1 saltato' : '$saltati saltati'}: trasferimenti, divisi o di altro tipo)' : ''}',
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
    _avvisa('Etichetta #${perSpazio.values.first.nome} a ${_nMovimenti(scelti.length)}');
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
    _avvisa(n == 1 ? '1 movimento segnato come trasferimento interno' : '$n movimenti segnati come trasferimento interno');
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

  /// Ultimi movimenti e categorie arrivati: servono ai filtri, che si aprono
  /// dalla barra in alto.
  List<VoceMovimento> _tutti = const [];
  AlberoCategorie? _albero;

  Future<void> _apriFiltri() async {
    final f = await apriFiltri(context, filtro: _filtro, movimenti: _tutti, albero: _albero);
    if (f != null && mounted) _usa(f);
  }

  /// Le ricerche salvate, da riprendere con un tocco, e quella di adesso da salvare.
  Future<void> _apriRicercheSalvate(List<FiltroSalvato> salvati) async {
    final scelta = await showModalBottomSheet<FiltroSalvato>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Ricerche salvate', style: Theme.of(context).textTheme.titleLarge),
            ),
            if (!_filtro.vuoto)
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Salva questa ricerca'),
                subtitle: const Text('Testo e filtri di adesso, da riprendere con un tocco'),
                onTap: () {
                  Navigator.pop(context);
                  _salvaRicerca();
                },
              ),
            if (salvati.isEmpty)
              const ListTile(title: Text('Nessuna ricerca salvata per ora.'))
            else
              for (final f in salvati)
                ListTile(
                  leading: const Icon(Icons.bookmark_outline),
                  title: Text(f.nome),
                  onTap: () => Navigator.pop(context, f),
                  trailing: IconButton(
                    tooltip: 'Elimina la ricerca "${f.nome}"',
                    onPressed: () {
                      Navigator.pop(context);
                      _eliminaRicerca(f);
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
          ],
        ),
      ),
    );
    if (scelta != null && mounted) _usa(scelta.filtro);
  }

  void _iniziaSelezione() {
    if (_visibili.isEmpty) return;
    setState(() => _scelti.add(_visibili.first.id));
  }

  /// Titolo, scelta della sezione e un menu con le scritte; sotto, la ricerca
  /// con i filtri dentro la casella.
  PreferredSizeWidget _barra(List<FiltroSalvato> salvati) => AppBar(
    title: const Text('Movimenti'),
    actions: [
      AzioniPagina(
        prima: const [SceltaSezioneCompatta()],
        altre: [
          if (Servizi.of(context).banca != null)
            AzionePagina('Banca: collega e aggiorna', Icons.account_balance_outlined, () => apriBanca(context)),
          AzionePagina(
            'Importa estratto conto',
            Icons.upload_file_outlined,
            () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportaEstratto())),
          ),
          AzionePagina('Seleziona più movimenti', Icons.checklist, _iniziaSelezione),
          AzionePagina('Amici e rimborsi', Icons.people_alt_outlined, () => apriAmici(context)),
          AzionePagina('Garanzie', Icons.verified_user_outlined, () => apriGaranzie(context)),
        ],
      ),
    ],
    bottom: BarraRicerca(
      controller: _ricerca,
      suggerimento: schermoStretto(context) ? 'Cerca movimenti…' : 'Cerca movimenti, categorie, importi…',
      onChanged: (v) => setState(() => _filtro = _filtro.copia(testo: v.trim())),
      filtriAttivi: _filtro.avanzati,
      onFiltri: _apriFiltri,
      azioni: [
        if (salvati.isNotEmpty || !_filtro.vuoto)
          IconButton(
            tooltip: 'Ricerche salvate',
            onPressed: () => _apriRicercheSalvate(salvati),
            icon: const Icon(Icons.bookmark_border),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return NascondiScorrendo(
      builder: (context, nascosto) => StreamBuilder<List<FiltroSalvato>>(
        stream: _salvati,
        builder: (context, salvati) => Scaffold(
          floatingActionButton: nascosto || _scelti.isNotEmpty
              ? null
              : BottoneNuovo(
                  heroTag: 'nuovo-dai-movimenti',
                  onPressed: () => apriAggiungi(context),
                  testo: 'Aggiungi',
                ),
          appBar: _scelti.isNotEmpty ? _barraSelezione() : _barra(salvati.data ?? const []),
          body: LayoutBuilder(
            // sul PC largo: elenco a sinistra, dettaglio del movimento scelto a destra
            builder: (context, spazio) => _corpo(due: spazio.maxWidth >= 960),
          ),
        ),
      ),
    );
  }

  Widget _corpo({required bool due}) => StreamBuilder<AlberoCategorie>(
    stream: _categorie,
    builder: (context, cat) => StreamBuilder<List<VoceMovimento>>(
      stream: _movimenti,
      builder: (context, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final albero = cat.data;
        final tutti = s.data!;
        _tutti = tutti;
        _albero = albero;
        final daFare = tutti.where((m) => m.daCategorizzare).length;
        final conti = <String, String>{for (final m in tutti) m.accountId: m.conto};
        final elenco = tutti.where((m) => _filtro.corrisponde(m, albero: albero)).toList();
        _visibili = elenco;
        final sopra = <Widget>[
          // solo quando c'e' qualcosa da fare
          if (daFare > 0 && !_filtro.soloDaCategorizzare)
            StrisciaDaFare(
              testo: daFare == 1 ? '1 movimento da categorizzare' : '$daFare movimenti da categorizzare',
              azione: 'Mostra',
              onTap: () => setState(() => _filtro = _filtro.copia(soloDaCategorizzare: true)),
            ),
          PastiglieFiltri(
            filtri: [
              if (_filtro.soloDaCategorizzare)
                FiltroAttivo(
                  'Da categorizzare ($daFare)',
                  icona: Icons.label_important_outline,
                  togli: () => setState(() => _filtro = _filtro.copia(soloDaCategorizzare: false)),
                ),
              for (final (nome, senza) in filtriAttivi(_filtro, conti: conti, albero: albero))
                FiltroAttivo(nome, apri: _apriFiltri, togli: () => setState(() => _filtro = senza)),
            ],
          ),
        ];
        final Widget lista;
        if (elenco.isEmpty) {
          lista = ListView(
            children: [
              ...sopra,
              if (tutti.isEmpty)
                StatoVuoto(
                  icona: Icons.receipt_long_outlined,
                  testo: 'Ancora nessun movimento',
                  spiegazione: 'Aggiungine uno a mano, oppure importa un estratto conto (Revolut o un\'altra banca).',
                  azione: 'Aggiungi un movimento',
                  onAzione: () => apriAggiungi(context),
                )
              else if (_filtro.soloDaCategorizzare && _filtro.testo.isEmpty && _filtro.avanzati == 0)
                const StatoVuoto(icona: Icons.task_alt, testo: 'Tutti i movimenti hanno una categoria')
              else
                StatoVuoto(
                  icona: Icons.search_off,
                  testo: 'Nessun movimento trovato',
                  azione: 'Togli ricerca e filtri',
                  onAzione: () => _usa(const FiltroMovimenti()),
                ),
            ],
          );
        } else {
          if (!_filtro.vuoto) {
            final totali = TotaliRicerca(elenco);
            sopra.add(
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
          lista = ElencoAGiorni(
            sopra: sopra,
            voci: elenco,
            // sul PC il clic destro seleziona, come tenere premuto sul telefono
            riga: (m) => GestureDetector(
              excludeFromSemantics: true,
              onSecondaryTap: () => _scegli(m),
              child: RigaVoce(
                m,
                albero: albero,
                selezionato: _scelti.isEmpty ? null : _scelti.contains(m.id),
                evidenziato: due && _scelti.isEmpty && m.id == _aperto,
                onTap: () => _scelti.isEmpty
                    ? due
                          ? setState(() => _aperto = m.id)
                          : apriMovimento(context, m, albero)
                    : _scegli(m),
                onLongPress: () => _scegli(m),
              ),
            ),
          );
        }
        if (!due) return Larghezza(massima: 900, child: lista);
        final aperto = tutti.where((m) => m.id == _aperto).firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 3, child: lista),
            const VerticalDivider(width: 1),
            Expanded(
              flex: 2,
              child: aperto == null
                  ? const StatoVuoto(
                      icona: Icons.touch_app_outlined,
                      testo: 'Scegli un movimento',
                      spiegazione: 'Qui vedi i suoi dettagli e cambi categoria, etichette e scontrini.',
                    )
                  : PannelloMovimento(m: aperto, albero: albero, onChiudi: () => setState(() => _aperto = null)),
            ),
          ],
        );
      },
    ),
  );
}

/// Spiegazione dei movimenti in attesa, uguale in elenco e nella scheda.
const testoInAttesa =
    'In attesa: la banca non l\'ha ancora contabilizzato, ma è già scalato dal saldo come su Revolut. '
    'Se il pagamento non va a buon fine sparisce e i soldi rientrano.';

class RigaVoce extends StatelessWidget {
  const RigaVoce(
    this.m, {
    super.key,
    this.albero,
    this.onTap,
    this.onLongPress,
    this.selezionato,
    this.evidenziato = false,
  });
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// null = nessuna selezione in corso; altrimenti la riga mostra la casella.
  final bool? selezionato;

  /// E' il movimento aperto nel riquadro a destra (PC).
  final bool evidenziato;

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
    final colore = coloreImporto(context, m.importoCent, neutro: giroconto);
    final dettagli = [
      if (m.inAttesa) 'In attesa',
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
      // righe basse: piu' movimenti in uno schermo (il tocco resta sopra i 48 punti)
      visualDensity: const VisualDensity(vertical: -2),
      onTap: onTap,
      onLongPress: onLongPress,
      selected: selezionato ?? evidenziato,
      selectedTileColor: evidenziato ? schema.secondaryContainer.withValues(alpha: 0.55) : null,
      leading: selezionato != null
          ? Checkbox(value: selezionato, onChanged: (_) => onTap?.call())
          : conCategoria
          ? IconaModulo(iconaCategoria(albero!, m.categoryId), dimensione: 32)
          : IconaModulo(
              giroconto
                  ? Icons.swap_horiz
                  : m.daCategorizzare
                  ? Icons.help_outline
                  : m.importoCent < 0
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
              // ambra solo per quello da fare; entrate e uscite le dice gia' l'importo
              colore: m.daCategorizzare && !giroconto ? schema.tertiary : null,
              dimensione: 32,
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
          if (m.inAttesa)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: testoInAttesa,
                child: Icon(
                  Icons.hourglass_top,
                  size: 16,
                  color: schema.onSurfaceVariant,
                  semanticLabel: 'In attesa',
                ),
              ),
            ),
          if (m.numeroScontrini > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: 'Con scontrino',
                child: Icon(Icons.receipt_outlined, size: 16, color: schema.onSurfaceVariant),
              ),
            ),
          Text(
            euro(m.importoCent),
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: colore, fontStyle: m.inAttesa ? FontStyle.italic : null),
          ),
        ],
      ),
    );
  }
}
