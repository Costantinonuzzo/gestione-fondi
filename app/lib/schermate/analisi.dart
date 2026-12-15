import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/sezione.dart';
import '../dati/analisi.dart';
import '../dati/servizi.dart';
import 'anno_in_breve.dart';
import 'stagionalita.dart';
import 'esporta.dart';
import 'flusso.dart';
import '../comune/fab.dart';
import '../comune/schede.dart';
import '../comune/blocchi.dart';
import '../comune/tema.dart';

Future<void> apriAnalisi(BuildContext context, {DateTime? oggi}) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => Analisi(oggi: oggi ?? DateTime.now())));

/// Confronti del mese (anno scorso, media), resoconto di un anno intero,
/// flusso dei soldi e calendario delle spese. E' una delle aree principali
/// (barra in basso) e si apre anche come pagina.
class Analisi extends StatelessWidget {
  const Analisi({super.key, this.oggi});

  /// Giorno di riferimento (nelle prove); di solito oggi.
  final DateTime? oggi;

  @override
  Widget build(BuildContext context) {
    final oggi = this.oggi ?? DateTime.now();
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Analisi'),
          // vale per tutte le schede
          actions: const [SceltaSezioneCompatta(), SizedBox(width: 8)],
          bottom: const BarraSchede(
            schede: [
              Tab(text: 'Mese'),
              Tab(text: 'Anno'),
              Tab(text: 'Flusso dei soldi'),
              Tab(text: 'Calendario'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Mese(oggi: oggi),
            _Anno(oggi: oggi),
            TabFlusso(oggi: oggi),
            TabCalendario(oggi: oggi),
          ],
        ),
      ),
    );
  }
}

/// "+12%" in rosso se una spesa cresce, in verde se cala (per le entrate il contrario).
Widget _variazione(BuildContext context, double? v, {bool piuEBene = false}) {
  final testo = percentuale(v);
  if (testo.isEmpty) return const SizedBox.shrink();
  final schema = Theme.of(context).colorScheme;
  final p = (v! * 100).round();
  final colore = p == 0
      ? schema.onSurfaceVariant
      : ((p > 0) == piuEBene ? ColoriApp.of(context).positivo : schema.error);
  return Text(testo, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: colore));
}

class _Selettore extends StatelessWidget {
  const _Selettore({required this.titolo, required this.indietro, required this.avanti});
  final String titolo;
  final VoidCallback indietro;
  final VoidCallback? avanti;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(onPressed: indietro, icon: const Icon(Icons.chevron_left), tooltip: 'Precedente'),
      Text(titolo, style: Theme.of(context).textTheme.titleMedium),
      IconButton(onPressed: avanti, icon: const Icon(Icons.chevron_right), tooltip: 'Successivo'),
    ],
  );
}

// ---------------------------------------------------------------------------
// Mese
// ---------------------------------------------------------------------------

class _Mese extends StatefulWidget {
  const _Mese({required this.oggi});
  final DateTime oggi;

  @override
  State<_Mese> createState() => _MeseState();
}

class _MeseState extends State<_Mese> with AutomaticKeepAliveClientMixin {
  static final _formato = DateFormat('MMMM yyyy', 'it_IT');
  late DateTime _mese = DateTime(widget.oggi.year, widget.oggi.month);
  Stream<DatiAnalisi>? _dati;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= _leggi();
  }

  Stream<DatiAnalisi> _leggi() =>
      Servizi.of(context).archivio.analisi(da: DateTime(_mese.year - 1, _mese.month), a: _mese);

  void _vai(int delta) => setState(() {
    _mese = DateTime(_mese.year, _mese.month + delta);
    _dati = _leggi();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ultimo = DateTime(widget.oggi.year, widget.oggi.month);
    final titolo = _formato.format(_mese);
    return StreamBuilder<DatiAnalisi>(
      stream: _dati,
      builder: (context, s) {
        final dati = s.data;
        final testo = Theme.of(context).textTheme;
        // nel mese in corso anno scorso e media sono riportati ai giorni passati, per un
        // confronto alla pari; il primo mese cominciato a meta' non fa media
        final c = dati == null
            ? null
            : confrontaMese(
                _mese,
                totali: dati.totali,
                categorie: dati.macro,
                giornoDiOggi: _mese == ultimo ? widget.oggi.day : null,
                esclusi: {if (dati.meseParziale != null) dati.meseParziale!},
              );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Selettore(
              titolo: '${titolo[0].toUpperCase()}${titolo.substring(1)}',
              indietro: () => _vai(-1),
              avanti: _mese.isBefore(ultimo) ? () => _vai(1) : null,
            ),
            if (dati == null || c == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _TabellaConfronto(c),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  [
                    if (c.mesiMedia == 0)
                      'Ancora nessun mese prima di questo da confrontare.'
                    else
                      'Media sui ${c.mesiMedia == 1 ? 'l\'unico mese' : '${c.mesiMedia} mesi'} con movimenti '
                          'prima di questo (al massimo 12).',
                    if (c.parziale && (c.mesiMedia > 0 || c.uscite.annoScorsoCent != null))
                      'Il mese non è finito: anno scorso e media sono riportati ai primi ${widget.oggi.day} '
                          'giorni, per un confronto alla pari.',
                    if (dati.meseParziale != null &&
                        dati.meseParziale != chiaveMese(_mese) &&
                        c.mesiMedia > 0)
                      'Il primo mese, cominciato a metà, non fa media.',
                  ].join(' '),
                  style: testo.bodySmall,
                ),
              ),
              const SizedBox(height: 16),
              Text('Categorie', style: testo.titleMedium),
              Text(
                'Prima quelle cresciute di più rispetto alla media. Tocca per l\'andamento.',
                style: testo.bodySmall,
              ),
              const SizedBox(height: 8),
              if (c.categorie.isEmpty)
                const StatoVuoto(icona: Icons.pie_chart_outline, testo: 'Nessuna spesa in questo periodo', compatto: true),
              for (final v in c.categorie)
                if (v.valore.attualeCent != 0 || (v.valore.mediaCent ?? 0) != 0)
                  _RigaCategoria(v, dati: dati, mese: _mese),
            ],
          ],
        );
      },
    );
  }
}

class _TabellaConfronto extends StatelessWidget {
  const _TabellaConfronto(this.c);
  final ConfrontoMese c;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    // sul telefono quattro colonne stanno strette: testi piu' piccoli e intestazioni corte
    // (che il confronto e' "a oggi" lo dice la nota sotto la tabella)
    final stretto = schermoStretto(context);
    final intestazione = stretto ? testo.labelSmall : testo.labelMedium;
    final forte = stretto ? testo.bodyMedium?.copyWith(fontWeight: FontWeight.w600) : testo.titleSmall;
    final spazio = EdgeInsets.symmetric(vertical: 6, horizontal: stretto ? 2 : 4);
    Widget cella(String t, {TextStyle? stile, TextAlign allinea = TextAlign.right, bool unaRiga = false}) =>
        Padding(
          padding: spazio,
          // nomi e importi su una riga sola: se non ci stanno si rimpiccioliscono un poco
          child: unaRiga
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: allinea == TextAlign.left ? Alignment.centerLeft : Alignment.centerRight,
                  child: Text(t, maxLines: 1, style: stile),
                )
              : Text(t, textAlign: allinea, style: stile),
        );
    Widget valore(int? cent, double? v, {bool piuEBene = false}) => Padding(
      padding: spazio,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(cent == null ? '—' : euro(cent), maxLines: 1, style: stretto ? testo.bodySmall : testo.bodyMedium),
          ),
          _variazione(context, v, piuEBene: piuEBene),
        ],
      ),
    );
    TableRow riga(String nome, Confronto x, {bool piuEBene = false}) => TableRow(
      children: [
        cella(nome, stile: forte, allinea: TextAlign.left, unaRiga: true),
        cella(euro(x.attualeCent), stile: forte, unaRiga: true),
        valore(x.annoScorsoCent, x.suAnnoScorso, piuEBene: piuEBene),
        valore(x.mediaCent, x.suMedia, piuEBene: piuEBene),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Table(
          columnWidths: {0: FlexColumnWidth(stretto ? 0.9 : 1.1), 1: FlexColumnWidth(stretto ? 1.25 : 1)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                cella(''),
                cella('Questo mese', stile: intestazione),
                cella(c.parziale && !stretto ? 'Anno scorso a oggi' : 'Anno scorso', stile: intestazione),
                cella(c.parziale && !stretto ? 'Media a oggi' : 'Media', stile: intestazione),
              ],
            ),
            riga('Uscite', c.uscite),
            riga('Entrate', c.entrate, piuEBene: true),
            riga('Risparmio', c.risparmio, piuEBene: true),
          ],
        ),
      ),
    );
  }
}

class _RigaCategoria extends StatelessWidget {
  const _RigaCategoria(this.v, {required this.dati, required this.mese});
  final ConfrontoCategoria v;
  final DatiAnalisi dati;
  final DateTime mese;

  @override
  Widget build(BuildContext context) {
    final x = v.valore;
    final senza = v.id == idSenzaCategoria;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(
        senza ? Icons.help_outline : iconaCategoria(dati.albero, v.id),
      ),
      title: Text(dati.nome(v.id)),
      subtitle: Text(
        [
          if (x.mediaCent != null) 'media ${euro(x.mediaCent!)}',
          if (x.annoScorsoCent != null) 'anno scorso ${euro(x.annoScorsoCent!)}',
        ].join(' · '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [Text(euro(x.attualeCent)), _variazione(context, x.suMedia)],
      ),
      onTap: () => apriAndamentoCategoria(context, id: v.id, nome: dati.nome(v.id), mese: mese),
    );
  }
}

/// Spesa di una categoria (con le sottocategorie) negli ultimi 12 mesi.
Future<void> apriAndamentoCategoria(
  BuildContext context, {
  required String id,
  required String nome,
  required DateTime mese,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _AndamentoCategoria(id: id, nome: nome, mese: mese),
);

class _AndamentoCategoria extends StatefulWidget {
  const _AndamentoCategoria({required this.id, required this.nome, required this.mese});
  final String id;
  final String nome;
  final DateTime mese;

  @override
  State<_AndamentoCategoria> createState() => _AndamentoCategoriaState();
}

class _AndamentoCategoriaState extends State<_AndamentoCategoria> {
  static final _formato = DateFormat('MMMM yyyy', 'it_IT');
  Stream<DatiAnalisi>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final m = widget.mese;
    _dati ??= Servizi.of(context).archivio.analisi(da: DateTime(m.year, m.month - 11), a: m);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return StreamBuilder<DatiAnalisi>(
      stream: _dati,
      builder: (context, s) {
        final dati = s.data;
        if (dati == null) {
          return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
        }
        final ramo = dati.ramo(widget.id);
        final m = widget.mese;
        final punti = [
          for (var i = 11; i >= 0; i--)
            if (DateTime(m.year, m.month - i) case final mm) PuntoMese(mm, 0, ramo[chiaveMese(mm)] ?? 0),
        ];
        final totale = punti.fold<int>(0, (t, p) => t + p.usciteCent);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.nome, style: testo.titleLarge),
                Text(
                  'Ultimi 12 mesi: ${euro(totale)}, in media ${euro((totale / 12).round())} al mese',
                  style: testo.bodyMedium,
                ),
                const SizedBox(height: 16),
                ColonneMensili(punti: punti, serieUnica: 'Spesa', altezza: 200),
                const SizedBox(height: 8),
                // gli stessi valori in tabella
                for (final p in punti.reversed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(child: Text(_formato.format(p.mese), style: testo.bodySmall)),
                        Text(euro(p.usciteCent), style: testo.bodySmall),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Anno
// ---------------------------------------------------------------------------

class _Anno extends StatefulWidget {
  const _Anno({required this.oggi});
  final DateTime oggi;

  @override
  State<_Anno> createState() => _AnnoState();
}

class _AnnoState extends State<_Anno> with AutomaticKeepAliveClientMixin {
  static final _formatoMese = DateFormat('MMMM', 'it_IT');
  late int _anno = widget.oggi.year;
  Stream<DatiAnalisi>? _dati;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= _leggi();
  }

  Stream<DatiAnalisi> _leggi() =>
      Servizi.of(context).archivio.analisi(da: DateTime(_anno - 1), a: DateTime(_anno, 12));

  void _vai(int delta) => setState(() {
    _anno += delta;
    _dati = _leggi();
  });

  Future<void> _esporta({bool pdf = false}) async {
    final archivio = Servizi.of(context).archivio;
    final sezione = await archivio.sezione().first;
    final spazio = sezione.tipoSpazio == null
        ? null
        : (await archivio.spazi().first).where((s) => s.tipo == sezione.tipoSpazio).firstOrNull;
    if (!mounted) return;
    final fine = DateTime(_anno, 12, 31);
    final oggi = widget.oggi;
    await esportaResoconto(
      context,
      da: DateTime(_anno),
      a: fine.isAfter(oggi) ? oggi : fine,
      spazio: spazio,
      pdf: pdf,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    return StreamBuilder<DatiAnalisi>(
      stream: _dati,
      builder: (context, s) {
        final dati = s.data;
        final r = dati == null ? null : resocontoAnno(_anno, totali: dati.totali, categorie: dati.macro);
        // sul telefono due riquadri per riga, invece di tre colonne da 180
        final larghezzaRiquadro = schermoStretto(context)
            ? (MediaQuery.sizeOf(context).width - 44) / 2
            : 180.0;
        Widget riquadro(String nome, Confronto x, Color colore, {bool piuEBene = false}) => SizedBox(
          width: larghezzaRiquadro,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nome, style: testo.labelMedium),
                  const SizedBox(height: 4),
                  Text(euro(x.attualeCent), style: testo.titleLarge?.copyWith(color: colore)),
                  if (x.annoScorsoCent != null)
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('sul ${_anno - 1}', style: testo.bodySmall),
                        _variazione(context, x.suAnnoScorso, piuEBene: piuEBene),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // sul telefono i bottoni vanno a capo sotto l'anno
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Selettore(
                  titolo: '$_anno',
                  indietro: () => _vai(-1),
                  avanti: _anno < widget.oggi.year ? () => _vai(1) : null,
                ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () => apriIlTuoAnno(context, _anno),
                      icon: const Icon(Icons.celebration_outlined),
                      label: const Text('In breve'),
                    ),
                    TextButton.icon(
                      onPressed: () => _esporta(pdf: true),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('PDF'),
                    ),
                    TextButton.icon(
                      onPressed: _esporta,
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('Excel'),
                    ),
                  ],
                ),
              ],
            ),
            if (r == null || dati == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  riquadro('Entrate', r.entrate, coloreImporto(context, 1), piuEBene: true),
                  riquadro('Uscite', r.uscite, schema.error),
                  riquadro(
                    'Risparmio',
                    r.risparmio,
                    coloreImporto(context, r.risparmio.attualeCent),
                    piuEBene: true,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                [
                  if (r.tassoRisparmio case final t?)
                    'Hai messo da parte il ${(t * 100).round()}% delle entrate',
                  if (r.meseCaro case final m?) 'mese più caro: ${_formatoMese.format(m)}',
                ].join(' · '),
                style: testo.bodyMedium,
              ),
              const SizedBox(height: 16),
              ColonneMensili(punti: [for (final (m, t) in r.mesi) PuntoMese(m, t.entrateCent, t.usciteCent)]),
              const SizedBox(height: 16),
              CardStagionalita(anno: _anno),
              const SizedBox(height: 16),
              Text('Spese dell\'anno per categoria', style: testo.titleMedium),
              const SizedBox(height: 8),
              if (r.categorie.isEmpty)
                const StatoVuoto(icona: Icons.pie_chart_outline, testo: 'Nessuna spesa in questo anno', compatto: true),
              for (final v in r.categorie)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(
                    v.id == idSenzaCategoria ? Icons.help_outline : iconaCategoria(dati.albero, v.id),
                  ),
                  title: Text(dati.nome(v.id)),
                  subtitle: Text(
                    [
                      if (r.uscite.attualeCent > 0)
                        '${(v.valore.attualeCent * 100 / r.uscite.attualeCent).round()}% delle uscite',
                      if (v.valore.annoScorsoCent != null) '${_anno - 1}: ${euro(v.valore.annoScorsoCent!)}',
                    ].join(' · '),
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [Text(euro(v.valore.attualeCent)), _variazione(context, v.valore.suAnnoScorso)],
                  ),
                  onTap: () => apriAndamentoCategoria(
                    context,
                    id: v.id,
                    nome: dati.nome(v.id),
                    mese: _anno == widget.oggi.year
                        ? DateTime(_anno, widget.oggi.month)
                        : DateTime(_anno, 12),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
