import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/settori.dart';
import '../dati/archivio.dart';
import '../dati/scadenze.dart';
import '../dati/servizi.dart';
import 'abbonamenti.dart';
import 'rate.dart';
import 'calendario.dart';
import 'cruscotto.dart' show Riquadro;
import 'letture.dart';
import '../comune/fab.dart';

/// Abbonamenti, bollette, affitto, bollo: cosa sta per arrivare e quanto
/// pesano ogni mese.
class Scadenze extends StatefulWidget {
  const Scadenze({super.key, this.incorporata = false});

  /// Dentro l'area Pianifica: niente barra del titolo, le azioni stanno in
  /// cima all'elenco.
  final bool incorporata;

  @override
  State<Scadenze> createState() => _ScadenzeState();
}

class _ScadenzeState extends State<Scadenze> {
  Stream<List<Scadenza>>? _scadenze;
  Future<List<RicorrenzaProposta>>? _proposte;
  Future<List<ProposteMensilita>>? _mensilita;
  Future<List<PianoRateProposto>>? _rate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _scadenze ??= archivio.scadenze.scadenze();
    _proposte ??= archivio.scadenze.proposte();
    _mensilita ??= archivio.scadenze.proposteMensilita();
    _rate ??= archivio.rate.proposte();
  }

  void _aggiornaProposte() {
    final archivio = Servizi.of(context).archivio;
    final proposte = archivio.scadenze.proposte();
    final mensilita = archivio.scadenze.proposteMensilita();
    final rate = archivio.rate.proposte();
    setState(() {
      _proposte = proposte;
      _mensilita = mensilita;
      _rate = rate;
    });
  }

  Future<void> _apri({Scadenza? esistente, RicorrenzaProposta? proposta}) async {
    final salvata = await apriEditorScadenza(context, esistente: esistente, proposta: proposta);
    if (salvata && mounted) _aggiornaProposte();
  }

  @override
  Widget build(BuildContext context) {
    final incorporata = widget.incorporata;
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        appBar: incorporata
            ? null
            : AppBar(
                title: const Text('Scadenze'),
                actions: [
                  IconButton(
                    tooltip: 'Calendario con il saldo previsto',
                    onPressed: () => apriCalendario(context),
                    icon: const Icon(Icons.calendar_month_outlined),
                  ),
                  IconButton(
                    tooltip: 'Cerca abbonamenti nei movimenti',
                    onPressed: _aggiornaProposte,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
        floatingActionButton: nascosto
            ? null
            : BottoneNuovo(
                heroTag: incorporata ? 'scadenze' : null,
                onPressed: () => _apri(),
                testo: 'Nuova scadenza',
              ),
        body: StreamBuilder<List<Scadenza>>(
          stream: _scadenze,
          builder: (context, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final elenco = s.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                if (incorporata)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Tooltip(
                          message: 'Calendario con il saldo previsto',
                          child: FilledButton.tonalIcon(
                            onPressed: () => apriCalendario(context),
                            icon: const Icon(Icons.calendar_month_outlined),
                            label: const Text('Calendario'),
                          ),
                        ),
                        Tooltip(
                          message: 'Cerca abbonamenti nei movimenti',
                          child: OutlinedButton.icon(
                            onPressed: _aggiornaProposte,
                            icon: const Icon(Icons.manage_search),
                            label: const Text('Cerca abbonamenti'),
                          ),
                        ),
                      ],
                    ),
                  ),
                _Riepilogo(elenco),
                const RiquadroAbbonamenti(),
                const RiquadroRate(),
                _PerSettore(elenco),
                FutureBuilder<List<ProposteMensilita>>(
                  future: _mensilita,
                  builder: (context, p) => p.data == null || p.data!.isEmpty
                      ? const SizedBox.shrink()
                      : _ProposteMensilita(
                          p.data!,
                          onAggiungi: (x) => _apri(proposta: x),
                          onScarta: (x) async {
                            await Servizi.of(context).archivio.scadenze
                                .scartaMensilita(x.stipendioId, x.mensilita.tipo);
                            if (mounted) _aggiornaProposte();
                          },
                        ),
                ),
                FutureBuilder<List<RicorrenzaProposta>>(
                  future: _proposte,
                  builder: (context, p) => p.data == null || p.data!.isEmpty
                      ? const SizedBox.shrink()
                      : _Proposte(p.data!, onAggiungi: (x) => _apri(proposta: x)),
                ),
                FutureBuilder<List<PianoRateProposto>>(
                  future: _rate,
                  builder: (context, p) => p.data == null || p.data!.isEmpty
                      ? const SizedBox.shrink()
                      : ProposteRate(
                          p.data!,
                          onAggiungi: (x) async {
                            if (await apriPianoRate(context, proposta: x) && mounted) _aggiornaProposte();
                          },
                        ),
                ),
                if (elenco.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nessuna scadenza ancora.\nAggiungi affitto, bollette, bollo e abbonamenti: '
                      'l\'app ti mostra quando arrivano e quanto pesano ogni mese.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  _InArrivo(elenco, onTap: (x) => _apri(esistente: x)),
                  _Tutte(elenco, onTap: (x) => _apri(esistente: x)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Riepilogo extends StatelessWidget {
  const _Riepilogo(this.elenco);
  final List<Scadenza> elenco;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final oggi = DateTime.now();
    final tra30 = DateTime(oggi.year, oggi.month, oggi.day + 30);
    final uscite = elenco.where((x) => !x.entrata);
    final fisseMese = uscite.fold<int>(0, (t, x) => t + x.mensileCent);
    final entrateMese = elenco.where((x) => x.entrata).fold<int>(0, (t, x) => t + x.mensileCent);
    final prossime = uscite
        .where((x) => x.stato.prossima != null && !x.stato.prossima!.isAfter(tra30))
        .fold<int>(0, (t, x) => t + x.importoCent);
    final stretto = schermoStretto(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Riquadro(stretto ? 'Fisse al mese' : 'Spese fisse al mese', fisseMese, schema.error)),
        const SizedBox(width: 8),
        Expanded(
          child: Riquadro(
            stretto ? 'Nei prossimi 30 giorni' : 'Da pagare nei prossimi 30 giorni',
            prossime,
            schema.tertiary,
          ),
        ),
        if (entrateMese != 0) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Riquadro(stretto ? 'Entrate fisse' : 'Entrate fisse al mese', entrateMese, schema.primary),
          ),
        ],
      ],
    );
  }
}

class _Proposte extends StatelessWidget {
  const _Proposte(this.proposte, {required this.onAggiungi});
  final List<RicorrenzaProposta> proposte;
  final ValueChanged<RicorrenzaProposta> onAggiungi;

  @override
  Widget build(BuildContext context) {
    // sul telefono l'importo sta nella descrizione, a destra resta solo "Aggiungi"
    final stretto = schermoStretto(context);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: Text('Trovati ${proposte.length} pagamenti ricorrenti nei movimenti'),
              subtitle: const Text(
                'Aggiungili come scadenze per vederli arrivare e tenerli sotto controllo.',
              ),
            ),
            for (final (p, voce) in [
              for (final p in proposte)
                (p, riconosciFornitore('${p.testo} ${p.nome}', importoCent: p.importoCent)?.voce),
            ])
              ListTile(
                dense: true,
                leading: Icon(iconaSettore(voce?.settore ?? (p.entrata ? 'entrate' : 'altro'))),
                title: Text(p.nome),
                subtitle: Text(
                  [
                    if (stretto) euro(p.importoCent),
                    ?voce?.nome,
                    descriviFrequenza(p.frequenza, p.inizio),
                    if (p.prossima != null) 'prossimo ${data(p.prossima!)}',
                    if (p.importoVariabile) 'importo variabile',
                  ].join(' · '),
                ),
                trailing: stretto
                    ? TextButton(onPressed: () => onAggiungi(p), child: const Text('Aggiungi'))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(euro(p.importoCent)),
                          const SizedBox(width: 8),
                          TextButton(onPressed: () => onAggiungi(p), child: const Text('Aggiungi')),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tredicesima e quattordicesima da aggiungere alle entrate previste.
class _ProposteMensilita extends StatelessWidget {
  const _ProposteMensilita(this.proposte, {required this.onAggiungi, required this.onScarta});
  final List<ProposteMensilita> proposte;
  final ValueChanged<RicorrenzaProposta> onAggiungi;
  final ValueChanged<ProposteMensilita> onScarta;

  Widget _bottoni(ProposteMensilita x) => Wrap(
    spacing: 4,
    children: [
      TextButton(onPressed: () => onScarta(x), child: const Text('Non ce l\'ho')),
      TextButton(onPressed: () => onAggiungi(x.proposta), child: const Text('Aggiungi')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final stretto = schermoStretto(context);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ListTile(
              leading: Icon(Icons.card_giftcard_outlined),
              title: Text('Tredicesima e quattordicesima'),
              subtitle: Text(
                'Aggiungile alle entrate previste: la previsione e il calendario del saldo ne terranno conto.',
              ),
            ),
            for (final x in proposte) ...[
              ListTile(
                dense: true,
                leading: const Icon(Icons.payments_outlined),
                title: Text('${x.mensilita.tipo.nome}: circa ${euro(x.mensilita.importoCent)}'),
                subtitle: Text(switch (x.mensilita) {
                  PropostaMensilita(trovata: false) =>
                    'Non trovata nei movimenti: stimata come uno stipendio, a dicembre',
                  PropostaMensilita(insiemeAlloStipendio: true, data: final giorno) =>
                    'Arrivata insieme allo stipendio il ${data(giorno)}',
                  PropostaMensilita(data: final giorno) => 'Arrivata il ${data(giorno)}',
                }),
                // sul telefono i due bottoni vanno sotto, di fianco non ci stanno
                trailing: stretto ? null : _bottoni(x),
              ),
              if (stretto)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Align(alignment: Alignment.centerRight, child: _bottoni(x)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String _quando(DateTime d) {
  final oggi = DateTime.now();
  final giorni = giorniTra(oggi, d);
  return switch (giorni) {
    0 => 'oggi',
    1 => 'domani',
    -1 => 'ieri',
    > 1 => 'tra $giorni giorni',
    _ => '${-giorni} giorni fa',
  };
}

class _InArrivo extends StatelessWidget {
  const _InArrivo(this.elenco, {required this.onTap});
  final List<Scadenza> elenco;
  final ValueChanged<Scadenza> onTap;

  @override
  Widget build(BuildContext context) {
    final oggi = DateTime.now();
    final tra30 = DateTime(oggi.year, oggi.month, oggi.day + 30);
    final vicine = [
      for (final x in elenco)
        if (x.stato.prossima != null && !x.stato.prossima!.isAfter(tra30)) x,
    ];
    if (vicine.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text('Nei prossimi 30 giorni', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final x in vicine) _RigaScadenza(x, onTap: () => onTap(x), mostraQuando: true),
      ],
    );
  }
}

/// Quanto pesa ogni settore sulle spese fisse del mese.
class _PerSettore extends StatelessWidget {
  const _PerSettore(this.elenco);
  final List<Scadenza> elenco;

  @override
  Widget build(BuildContext context) {
    final perSettore = <String, int>{};
    for (final x in elenco.where((x) => !x.entrata && !x.unaTantum)) {
      perSettore.update(
        x.settore.chiave,
        (v) => v + x.mensileCent.abs(),
        ifAbsent: () => x.mensileCent.abs(),
      );
    }
    if (perSettore.length < 2) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Spese fisse al mese per settore', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            BarreOrdinate(
              altre: (n) => 'Altri $n settori',
              voci: [
                for (final e in perSettore.entries)
                  VoceBarra(etichetta: settore(e.key).nome, valoreCent: e.value, icona: iconaSettore(e.key)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tutte extends StatelessWidget {
  const _Tutte(this.elenco, {required this.onTap});
  final List<Scadenza> elenco;
  final ValueChanged<Scadenza> onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final perSettore = <String, List<Scadenza>>{};
    for (final x in elenco) {
      if (!x.unaTantum) (perSettore[x.settore.chiave] ??= []).add(x);
    }
    // quelle una volta sola, finche' non sono passate
    final previste = [
      for (final x in elenco)
        if (x.unaTantum && x.stato.prossima != null) x,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (previste.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Spese previste una volta sola', style: testo.titleMedium),
          const SizedBox(height: 4),
          for (final x in previste) _RigaScadenza(x, onTap: () => onTap(x), mostraQuando: true),
        ],
        const SizedBox(height: 20),
        Text('Tutte le scadenze', style: testo.titleMedium),
        for (final s in settori)
          if (perSettore[s.chiave] case final gruppo?) ...[
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Row(
                children: [
                  Icon(iconaSettore(s.chiave), size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.nome, style: testo.labelLarge)),
                  Text(
                    '${euro(gruppo.fold<int>(0, (t, x) => t + x.mensileCent).abs())} al mese',
                    style: testo.labelLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ),
            for (final x in gruppo) _RigaScadenza(x, onTap: () => onTap(x)),
          ],
      ],
    );
  }
}

class _RigaScadenza extends StatelessWidget {
  const _RigaScadenza(this.x, {required this.onTap, this.mostraQuando = false});
  final Scadenza x;
  final VoidCallback onTap;
  final bool mostraQuando;

  static final _giornoMese = DateFormat('d MMM', 'it_IT');

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final prossima = x.stato.prossima;
    final daVerificare = x.stato.stato == StatoPagamento.daVerificare;
    final dettagli = [
      if (daVerificare)
        'pagamento del ${data(x.stato.scadenzaAperta!)} non ancora tra i movimenti'
      else if (prossima != null && mostraQuando)
        _quando(prossima)
      else
        x.descrizioneFrequenza,
      if (x.conto != null) x.conto!,
      if (x.importoStimato) 'importo stimato',
    ].join(' · ');
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: SizedBox(
          width: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (daVerificare)
                Icon(Icons.warning_amber_rounded, color: schema.error)
              else
                Text(
                  prossima == null ? '—' : _giornoMese.format(prossima),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
            ],
          ),
        ),
        title: Text(x.nome),
        subtitle: Text(dettagli),
        trailing: Text(
          '${x.importoStimato ? '~' : ''}${euro(x.importoCent)}',
          style: TextStyle(
            color: x.entrata ? schema.primary : schema.error,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Crea o modifica una scadenza. Restituisce true se e' stata salvata o eliminata.
/// Con [unaTantum] parte da una spesa prevista una volta sola (vacanza, regali).
Future<bool> apriEditorScadenza(
  BuildContext context, {
  Scadenza? esistente,
  RicorrenzaProposta? proposta,
  bool unaTantum = false,
}) async {
  final stretto = MediaQuery.sizeOf(context).width < 600;
  final editor = _Editor(esistente: esistente, proposta: proposta, unaTantum: unaTantum);
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => stretto
        ? Dialog.fullscreen(child: editor)
        : Dialog(child: SizedBox(width: 560, height: 760, child: editor)),
  );
  return esito ?? false;
}

class _Editor extends StatefulWidget {
  const _Editor({this.esistente, this.proposta, this.unaTantum = false});
  final Scadenza? esistente;
  final RicorrenzaProposta? proposta;
  final bool unaTantum;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final Scadenza? e = widget.esistente;
  late final RicorrenzaProposta? p = widget.proposta;
  late final _nome = TextEditingController(text: e?.nome ?? p?.nome ?? '');
  late final _importo = TextEditingController(
    text: (e?.importoCent ?? p?.importoCent) == null
        ? ''
        : formattaEuro((e?.importoCent ?? p!.importoCent).abs(), simbolo: '').trim(),
  );
  late final _testo = TextEditingController(text: e?.testo ?? p?.testo ?? '');
  late final _note = TextEditingController(text: e?.note ?? '');

  /// Voce del catalogo: scelta, riconosciuta dal fornitore o dalla categoria.
  late VoceSettore? _voce = e != null
      ? voceDaCategoria(e!.chiaveCategoria)
      : p == null || p!.categoryId != null
      ? null
      : riconosciFornitore('${p!.testo} ${p!.nome}', importoCent: p!.importoCent)?.voce;
  late String _tipo = e?.tipo ?? _voce?.tipo ?? 'altro';
  late bool _entrata = e?.entrata ?? p?.entrata ?? false;
  late bool _stimato = e?.importoStimato ?? ((p?.importoVariabile ?? false) || (_voce?.stimato ?? false));
  late Frequenza _frequenza = _base(e?.frequenza ?? p?.frequenza ?? Frequenza.mensile);
  late bool _unaVolta = e?.unaTantum ?? (p == null && widget.unaTantum);
  late DateTime _data = e?.stato.prossima ?? e?.inizio ?? p?.prossima ?? DateTime.now();
  late String? _conto = e?.accountId ?? p?.accountId;
  late String? _categoria = e?.categoryId ?? p?.categoryId ?? _idCategoria(_voce?.categoria);
  late final Set<int> _preavviso = {...(e?.giorniPreavviso ?? preavvisoPredefinito)};
  Stream<List<Conto>>? _conti;
  StreamSubscription<AlberoCategorie>? _ascoltoAlbero;
  AlberoCategorie? _albero;
  String? _errore;
  bool _salvando = false;

  /// Frequenza senza giorno/mese fissi: li prende dalla data scelta.
  static Frequenza _base(Frequenza f) => Frequenza(f.unita, intervallo: f.intervallo);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _conti ??= archivio.conti();
    // ascoltato qui e non con uno StreamBuilder: la riga della categoria sta in
    // una ListView e puo' essere ricreata, ascoltando due volte lo stesso flusso
    _ascoltoAlbero ??= archivio.categorie().listen((a) => setState(() => _albero = a));
  }

  @override
  void dispose() {
    _ascoltoAlbero?.cancel();
    super.dispose();
  }

  /// Id della categoria [chiave], o del ramo sopra se non e' ancora tra quelle
  /// sincronizzate (es. sottocategorie aggiunte di recente al catalogo).
  String? _idCategoria(String? chiave) {
    final albero = _albero;
    var k = chiave;
    while (k != null) {
      final id = idCategoria(k);
      if (albero == null || albero.perId.containsKey(id)) return id;
      final punto = k.lastIndexOf('.');
      k = punto < 0 ? null : k.substring(0, punto);
    }
    return null;
  }

  /// Chiave di sistema della categoria scelta (o del ramo da cui discende).
  String? get _chiaveCategoria {
    final albero = _albero;
    if (_categoria == null || albero == null) return null;
    for (final c in albero.percorso(_categoria!).reversed) {
      if (c.chiave != null) return c.chiave;
    }
    return null;
  }

  void _usaVoce(VoceSettore v) {
    setState(() {
      _voce = v;
      _tipo = v.tipo;
      _entrata = v.entrata;
      _stimato = v.stimato || (p?.importoVariabile ?? false) || (e?.importoStimato ?? false);
      // per una scadenza nuova la frequenza tipica; per le altre resta quella vera
      if (e == null && p == null && !_unaVolta) _frequenza = _base(v.frequenza);
      _categoria = _idCategoria(v.categoria) ?? _categoria;
      if (_nome.text.trim().isEmpty) _nome.text = v.nome;
    });
  }

  Future<void> _scegliVoce() async {
    final v = await scegliVoceSettore(context, attuale: _voce);
    if (v != null) _usaVoce(v);
  }

  Future<void> _salva(List<Conto> contiCaricati) async {
    final archivio = Servizi.of(context).archivio;
    // i conti possono non essere ancora arrivati dal database: si aspettano
    final conti = contiCaricati.isNotEmpty ? contiCaricati : await archivio.conti().first;
    if (!mounted) return;
    final int cent;
    try {
      cent = centesimiDaTesto(_importo.text).abs();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    if (_nome.text.trim().isEmpty) return setState(() => _errore = 'Scrivi un nome');
    final conto = conti.where((c) => c.id == _conto).firstOrNull;
    if (conto == null) {
      return setState(() => _errore = 'Scegli il conto da cui parte (o arriva) il pagamento');
    }
    setState(() {
      _salvando = true;
      _errore = null;
    });
    // la categoria proposta puo' non esistere ancora tra quelle sincronizzate (voce di
    // terzo livello): si ripiega sul ramo piu' vicino, aspettando l'albero se non e' arrivato
    final albero = _albero ??= await archivio.categorie().first;
    if (!mounted) return;
    if (_categoria != null && !albero.perId.containsKey(_categoria)) {
      _categoria = _idCategoria(_voce?.categoria);
    }
    // una volta sola: annuale che finisce il giorno stesso
    final base = _unaVolta ? Frequenza.annuale : _frequenza;
    final frequenza = Frequenza(
      base.unita,
      intervallo: base.intervallo,
      giorno: base.unita == UnitaFrequenza.settimana ? null : _data.day,
      mese: base.unita == UnitaFrequenza.anno ? _data.month : null,
    );
    final inizio = DateTime(_data.year, _data.month, _data.day);
    final (_, collegati) = await archivio.scadenze.salva(
      id: e?.id,
      spaceId: conto.spaceId,
      tipo: (_voce ?? voceDaCategoria(_chiaveCategoria))?.tipo ?? _tipo,
      nome: _nome.text,
      importoCent: _entrata || (_chiaveCategoria?.startsWith('entrata.') ?? false) ? cent : -cent,
      importoStimato: _stimato,
      frequenza: frequenza,
      inizio: inizio,
      fine: _unaVolta ? inizio : null,
      accountId: conto.id,
      categoryId: _categoria,
      testo: _testo.text,
      note: _note.text,
      giorniPreavviso: _preavviso.toList(),
      movimentiDaCollegare: p?.movimenti ?? const [],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          collegati == 0
              ? (_unaVolta ? 'Spesa prevista salvata' : 'Scadenza salvata')
              : '${_unaVolta ? 'Spesa prevista salvata' : 'Scadenza salvata'}, '
                    'con $collegati pagamenti già presenti tra i movimenti',
        ),
      ),
    );
    Navigator.pop(context, true);
  }

  Future<void> _elimina() async {
    final archivio = Servizi.of(context).archivio;
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare "${e!.nome}"?'),
        content: const Text(
          'I movimenti già registrati restano, ma non saranno più collegati a questa scadenza.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (conferma != true) return;
    await archivio.scadenze.elimina(e!.id);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _scegliData() async {
    final scelta = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: _unaVolta ? 'Quando arriva la spesa' : 'Data della prossima scadenza',
    );
    if (scelta != null) setState(() => _data = scelta);
  }

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(context, tipo: _entrata ? 'entrata' : 'spesa', attuale: _categoria);
    if (c != null) setState(() => _categoria = c.id);
  }

  @override
  Widget build(BuildContext context) {
    final voce = _voce ?? voceDaCategoria(_chiaveCategoria);
    final settoreAttuale = voce != null
        ? settore(voce.settore)
        : settorePer(chiaveCategoria: _chiaveCategoria, tipo: _tipo, entrata: _entrata);
    // mentre scrive il nome di una scadenza nuova, propone la voce del fornitore
    final suggerita = _voce == null && e == null
        ? riconosciFornitore(_nome.text, entrata: _entrata)?.voce
        : null;
    final frequenzaScelta = frequenzeComuni.entries
        .where((x) => x.value.unita == _frequenza.unita && x.value.intervallo == _frequenza.intervallo)
        .firstOrNull
        ?.key;
    return StreamBuilder<List<Conto>>(
      stream: _conti,
      builder: (context, s) {
        final conti = s.data ?? const <Conto>[];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              _unaVolta
                  ? (e == null ? 'Nuova spesa prevista' : 'Modifica spesa prevista')
                  : (e == null ? 'Nuova scadenza' : 'Modifica scadenza'),
            ),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context, false),
            ),
            actions: [
              if (e != null)
                IconButton(tooltip: 'Elimina', onPressed: _elimina, icon: const Icon(Icons.delete_outline)),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _salvando ? null : () => _salva(conti),
                  child: const Text('Salva'),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              InkWell(
                onTap: _scegliVoce,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Settore e voce',
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Row(
                    children: [
                      Icon(iconaSettore(settoreAttuale.chiave), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          voce != null
                              ? '${settoreAttuale.nome} › ${voce.nome}'
                              : e == null && _categoria == null
                              ? 'Scegli (luce, affitto, bollo, Netflix, palestra…)'
                              : settoreAttuale.nome,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nome,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nome',
                  hintText: 'es. Affitto, Enel luce, Netflix, Bollo auto',
                ),
              ),
              if (suggerita != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: Icon(iconaSettore(suggerita.settore)),
                      label: Text('È ${suggerita.nome}? (${settore(suggerita.settore).nome})'),
                      onPressed: () => _usaVoce(suggerita),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Uscita')),
                  ButtonSegment(value: true, label: Text('Entrata')),
                ],
                selected: {_entrata},
                onSelectionChanged: (v) => setState(() {
                  _entrata = v.first;
                  // una voce di spesa non vale per un'entrata (e viceversa)
                  if (_voce != null && _voce!.entrata != _entrata) {
                    _voce = null;
                    _categoria = null;
                    _tipo = 'altro';
                  }
                }),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _importo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Importo (€)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CheckboxListTile(
                      value: _stimato,
                      onChanged: (v) => setState(() => _stimato = v ?? false),
                      title: const Text('Importo variabile'),
                      subtitle: const Text('es. bollette'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _unaVolta ? unaVoltaSola : frequenzaScelta,
                      decoration: const InputDecoration(labelText: 'Ogni quanto'),
                      items: [
                        for (final f in [unaVoltaSola, ...frequenzeComuni.keys])
                          DropdownMenuItem(value: f, child: Text(f)),
                      ],
                      onChanged: (v) => setState(() {
                        _unaVolta = v == unaVoltaSola;
                        _frequenza = frequenzeComuni[v] ?? _frequenza;
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: _scegliData,
                      child: InputDecorator(
                        decoration: InputDecoration(labelText: _unaVolta ? 'Quando' : 'Prossima scadenza'),
                        child: Text(data(_data)),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _unaVolta
                      ? 'Una volta sola: entra nel calendario, nella previsione del saldo e in quanto '
                            'mettere da parte ogni mese (Pianifica)'
                      : descriviFrequenza(
                          Frequenza(_frequenza.unita, intervallo: _frequenza.intervallo, giorno: _data.day),
                          _data,
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: conti.any((c) => c.id == _conto) ? _conto : null,
                decoration: const InputDecoration(labelText: 'Conto'),
                items: [
                  for (final c in conti)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text('${c.nome} · ${c.spazioCondiviso ? 'condiviso' : 'personale'}'),
                    ),
                ],
                onChanged: (v) => setState(() => _conto = v),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _scegliCategoria,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  child: Text(
                    _categoria == null || _albero == null || _albero!.nomeCompleto(_categoria!).isEmpty
                        ? 'Scegli…'
                        : _albero!.nomeCompleto(_categoria!),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _testo,
                decoration: const InputDecoration(
                  labelText: 'Come compare nei movimenti',
                  hintText: 'es. enel, netflix, nome del proprietario',
                  helperText: 'Serve a riconoscere da solo i pagamenti quando importi l\'estratto conto.',
                ),
              ),
              if (!_entrata) ...[
                const SizedBox(height: 16),
                Text('Avvisami', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in {...preavvisiComuni, ..._preavviso}.toList()..sort())
                      FilterChip(
                        label: Text(descriviPreavviso(g)),
                        selected: _preavviso.contains(g),
                        onSelected: (s) => setState(() => s ? _preavviso.add(g) : _preavviso.remove(g)),
                      ),
                  ],
                ),
                if (_preavviso.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Nessun promemoria per questa scadenza.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'es. numero contratto, scadenza disdetta',
                ),
              ),
              if (e != null && _tipo == 'bolletta') ...[
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.speed_outlined),
                    title: const Text('Letture del contatore e consumi'),
                    subtitle: const Text('Quanto consumi, prezzo per unità, confronto con l\'anno scorso'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => apriLetture(context, e!),
                  ),
                ),
              ],
              if (e != null && e!.numeroPagamenti > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    '${e!.numeroPagamenti} pagamenti collegati'
                    '${e!.stato.ultimoPagamento != null ? ', l\'ultimo il ${data(e!.stato.ultimoPagamento!)}' : ''}.',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
