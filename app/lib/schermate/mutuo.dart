import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto;
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/mutui.dart';
import '../dati/servizi.dart';

const _cifre = [FontFeature.tabularFigures()];

String _percento(double v, {int decimali = 2}) => '${v.toStringAsFixed(decimali).replaceAll('.', ',')}%';

String _meseAnno(DateTime d) => DateFormat('MMMM yyyy', 'it_IT').format(d);

String _testoImporto(int cent) => formattaEuro(cent, simbolo: '').trim();

/// Apre la pagina del mutuo o prestito [contoId] (un conto di tipo "prestito").
Future<void> apriMutuo(BuildContext context, String contoId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaMutuo(contoId: contoId)));

/// Il debito di oggi, il piano di ammortamento ricostruito dal contratto, la
/// prossima rata, il peso sulle entrate e se conviene estinguere prima.
class PaginaMutuo extends StatefulWidget {
  const PaginaMutuo({super.key, required this.contoId});
  final String contoId;

  @override
  State<PaginaMutuo> createState() => _PaginaMutuoState();
}

class _PaginaMutuoState extends State<PaginaMutuo> {
  Stream<QuadroMutuo?>? _dati;

  /// Quanto versare in piu' nel confronto dell'estinzione; null = proposta.
  int? _extraCent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.mutui.osservaQuadro(widget.contoId);
  }

  Future<void> _impostaPiano(QuadroMutuo q) async {
    final archivio = Servizi.of(context).archivio;
    final esito = await apriImpostazioniMutuo(
      context,
      nome: q.nome,
      attuali: q.impostazioni,
      debitoCent: q.debitoCent,
    );
    if (esito == null) return;
    await archivio.mutui.salva(q.contoId, esito.$1);
    if (mounted) setState(() => _extraCent = null);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuadroMutuo?>(
    stream: _dati,
    builder: (context, s) {
      final q = s.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(q?.nome ?? 'Prestito'),
          actions: [
            if (q != null)
              IconButton(
                tooltip: 'Piano del prestito',
                icon: const Icon(Icons.receipt_long_outlined),
                onPressed: () => _impostaPiano(q),
              ),
            if (q != null)
              IconButton(
                tooltip: 'Aggiorna valore',
                icon: const Icon(Icons.edit_note),
                onPressed: () =>
                    aggiornaValoreConto(context, accountId: q.contoId, nome: q.nome, saldoCent: q.saldoCent),
              ),
            if (q != null)
              IconButton(
                tooltip: 'Modifica conto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final archivio = Servizi.of(context).archivio;
                  final conto = (await archivio.conti().first).where((c) => c.id == q.contoId).firstOrNull;
                  if (conto != null && context.mounted) await apriConto(context, conto);
                },
              ),
          ],
        ),
        body: switch ((s.connectionState, q)) {
          (_, final q?) => Larghezza(
            massima: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: _contenuto(context, q),
            ),
          ),
          (ConnectionState.waiting, _) => const Center(child: CircularProgressIndicator()),
          _ => const Center(child: Text('Questo conto non c\'è più.')),
        },
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, QuadroMutuo q) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final piano = q.piano;
    final imp = q.impostazioni;
    return [
      Text('Quanto devi ancora', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
      Text(euro(q.debitoCent), style: testo.displaySmall?.copyWith(fontFeatures: _cifre)),
      if (q.saldoCent > 0)
        Text('Il conto è in positivo: sono soldi prestati da te, non un debito.', style: testo.bodySmall),
      const SizedBox(height: 12),
      if (piano == null || imp == null)
        Card(
          child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Il piano non è impostato'),
            subtitle: const Text(
              'Scrivi importo, tasso e durata del contratto: l\'app ricostruisce le rate, gli interessi '
              'e ti dice se conviene estinguere prima.',
            ),
            trailing: FilledButton(onPressed: () => _impostaPiano(q), child: const Text('Imposta')),
          ),
        )
      else ...[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Dato(
              titolo: 'Rata',
              valore: euro(piano.rataCent),
              nota: 'il giorno ${imp.primaRata.day} del mese',
            ),
            _Dato(
              titolo: 'Rate rimaste',
              valore: '${q.rateRimaste} su ${piano.mesi}',
              nota: piano.fine == null ? null : 'ultima il ${data(piano.fine!)}',
            ),
            _Dato(
              titolo: 'Interessi ancora da pagare',
              valore: euro(q.interessiRimastiCent),
              nota: 'su ${euro(piano.interessiCent)} in tutto il piano',
            ),
            _Dato(
              titolo: 'TAEG',
              valore: q.taeg == null ? '—' : _percento(q.taeg!),
              nota:
                  'TAN ${_percento(imp.tassoAnnuo)}'
                  '${imp.speseInizialiCent > 0 || imp.speseMensiliCent > 0 ? ', spese comprese' : ''}',
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (q.scostamentoCent case final scarto? when scarto.abs() >= 100)
          Card(
            child: ListTile(
              leading: Icon(Icons.info_outline, color: schema.tertiary),
              title: Text(
                'Il conto segna ${euro(q.debitoCent)}, il piano dice ${euro(q.residuoTeoricoCent!)}',
              ),
              subtitle: Text(
                scarto > 0
                    ? 'Il conto ha più debito del piano: forse manca una rata, o il piano è cambiato.'
                    : 'Il conto ha meno debito del piano: hai versato di più, o il piano è cambiato.',
              ),
              trailing: TextButton(
                onPressed: () => aggiornaValoreConto(
                  context,
                  accountId: q.contoId,
                  nome: q.nome,
                  saldoCent: q.saldoCent,
                  propostoCent: -q.residuoTeoricoCent!,
                ),
                child: const Text('Allinea'),
              ),
            ),
          ),
        _Sezione(
          titolo: 'La prossima rata',
          child: switch (q.prossimaRata) {
            null => const Text('Il piano è finito: non ci sono altre rate.'),
            final r => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Riga('Il ${data(r.data)}', euro(r.rataCent), forte: true),
                _Riga('Interessi', euro(r.interessiCent)),
                _Riga('Capitale restituito', euro(r.capitaleCent)),
                _Riga('Debito dopo questa rata', euro(r.residuoCent)),
              ],
            ),
          },
        ),
        if (q.pesoRata case final quota?) _PesoRata(quota: quota, entrateCent: q.entrateMensiliCent),
        _Estinzione(quadro: q, extraCent: _extraCent, onCambia: (v) => setState(() => _extraCent = v)),
        _PerAnno(piano: piano, oggi: q.oggi),
        const SizedBox(height: 8),
        Text(
          'Piano alla francese, a rata costante: le prime rate sono quasi tutte interessi, le ultime quasi tutto '
          'capitale. Le rate le registri come spese normali; il debito segnato sul conto lo aggiorni tu, o lo '
          'allinei al piano con "Aggiorna valore". Il piano resta su questo dispositivo.',
          style: testo.bodySmall,
        ),
      ],
    ];
  }
}

class _Sezione extends StatelessWidget {
  const _Sezione({required this.titolo, required this.child, this.nota});
  final String titolo;
  final Widget child;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(titolo, style: testo.titleMedium)),
            const SizedBox(height: 10),
            child,
            if (nota != null) ...[const SizedBox(height: 8), Text(nota!, style: testo.bodySmall)],
          ],
        ),
      ),
    );
  }
}

class _Riga extends StatelessWidget {
  const _Riga(this.nome, this.valore, {this.forte = false});
  final String nome;
  final String valore;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: _cifre);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(nome, style: forte ? testo.titleSmall : null)),
          Text(valore, style: forte ? cifre?.copyWith(fontWeight: FontWeight.w600) : cifre),
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.titolo, required this.valore, this.nota});
  final String titolo;
  final String valore;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titolo, style: testo.labelMedium?.copyWith(color: schema.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(valore, style: testo.titleMedium?.copyWith(fontFeatures: _cifre)),
              if (nota != null) Text(nota!, style: testo.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quanto pesa la rata sulle entrate di un mese normale.
class _PesoRata extends StatelessWidget {
  const _PesoRata({required this.quota, required this.entrateCent});
  final double quota;
  final int entrateCent;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final testo = Theme.of(context).textTheme;
    final livello = livelloRata(quota);
    final (colore, spiegazione) = switch (livello) {
      LivelloRata.leggera => (
        colori.positivo,
        'Sotto il ${quotaRataPrudente.round()}%: la soglia che le banche considerano sostenibile.',
      ),
      LivelloRata.pesante => (
        colori.ambra,
        'Fra il ${quotaRataPrudente.round()} e il ${quotaRataMassima.round()}%: il massimo che le banche '
            'di solito concedono. Un imprevisto si sente.',
      ),
      LivelloRata.eccessiva => (
        schema.error,
        'Oltre il ${quotaRataMassima.round()}% delle entrate: più di quanto le banche concedono. '
            'Se puoi, allunga la durata o estingui una parte.',
      ),
    };
    return _Sezione(
      titolo: 'La rata sulle entrate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_percento(quota, decimali: 1), style: testo.headlineSmall?.copyWith(fontFeatures: _cifre)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${livello.nome} · delle entrate di un mese normale (${euro(entrateCent)})',
                  style: testo.bodyMedium?.copyWith(color: colore, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (quota / 50).clamp(0, 1),
              minHeight: 8,
              color: colore,
              backgroundColor: schema.surfaceContainerHighest,
              semanticsLabel: 'Quota della rata sulle entrate',
            ),
          ),
          const SizedBox(height: 8),
          Text(spiegazione, style: testo.bodySmall),
        ],
      ),
    );
  }
}

/// Versare di piu' oggi: interessi risparmiati e mesi in meno, contro il
/// tenere gli stessi soldi sul miglior conto deposito.
class _Estinzione extends StatelessWidget {
  const _Estinzione({required this.quadro, required this.extraCent, required this.onCambia});
  final QuadroMutuo quadro;
  final int? extraCent;
  final ValueChanged<int> onCambia;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final q = quadro;
    final residuo = q.residuoTeoricoCent ?? 0;
    if (residuo <= 0) return const SizedBox.shrink();
    // passi da 500 €, o piu' fini sui debiti piccoli
    final passo = residuo >= 5000000 ? 100000 : (residuo >= 500000 ? 50000 : 10000);
    final massimo = residuo;
    final proposta = ((residuo * 0.1) / passo).round() * passo;
    final extra = (extraCent ?? (proposta > 0 ? proposta : massimo)).clamp(0, massimo);
    final e = q.estinzione(extra);
    if (e == null) return const SizedBox.shrink();
    final (tassoDeposito, nomeDeposito) = q.depositoMigliore;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: _cifre);
    return _Sezione(
      titolo: 'Estinguere prima conviene?',
      nota: tassoDeposito > 0
          ? 'Confronto semplice: stessa rata di oggi, e gli stessi soldi fermi sul deposito fino alla fine '
                'originaria del piano, interessi al netto della ritenuta del 26%.'
          : 'Nessun conto deposito con gli interessi calcolati: il confronto è con soldi che non rendono nulla.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Se oggi versi in più')),
              Text(euro(extra), style: cifre?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          Slider(
            value: extra.toDouble(),
            min: 0,
            max: massimo.toDouble(),
            divisions: (massimo / passo).ceil().clamp(1, 400),
            label: euro(extra),
            onChanged: (v) => onCambia(((v / passo).round() * passo).clamp(0, massimo)),
          ),
          if (extra == 0)
            const Text('Sposta il cursore per vedere cosa cambia.')
          else ...[
            _Riga('Interessi che non paghi più', euro(e.interessiRisparmiatiCent)),
            if (e.penaleCent > 0) _Riga('Penale di estinzione', '-${euro(e.penaleCent)}'),
            _Riga(
              e.totale ? 'Il debito si chiude oggi' : 'Rate in meno',
              e.totale ? '${e.mesiInMeno} rate' : '${e.mesiInMeno}, finisci a ${_meseAnno(e.nuovaFine!)}',
            ),
            _Riga(
              tassoDeposito > 0
                  ? 'Gli stessi soldi sul $nomeDeposito al ${_percento(tassoDeposito)} lordo'
                  : 'Gli stessi soldi lasciati fermi',
              euro(e.rendimentoDepositoCent),
            ),
            const Divider(height: 16),
            Row(
              children: [
                Icon(
                  e.conviene ? Icons.check_circle_outline : Icons.savings_outlined,
                  color: e.conviene ? colori.positivo : colori.ambra,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    e.conviene
                        ? 'Conviene estinguere: risparmi ${euro(e.guadagnoCent)} netti rispetto al deposito.'
                        : 'Conviene tenere i soldi sul deposito: rendono ${euro(-e.guadagnoCent)} più di '
                              'quanto risparmieresti di interessi.',
                    style: testo.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Interessi e capitale pagati ogni anno, con il debito a fine anno.
class _PerAnno extends StatelessWidget {
  const _PerAnno({required this.piano, required this.oggi});
  final PianoAmmortamento piano;
  final DateTime oggi;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final anni = piano.perAnno();
    final stile = testo.bodySmall?.copyWith(fontFeatures: _cifre);
    final intestazione = testo.labelSmall?.copyWith(color: schema.onSurfaceVariant);
    Widget cella(String t, {TextStyle? s, bool destra = true}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Text(t, style: s ?? stile, textAlign: destra ? TextAlign.right : TextAlign.left),
    );
    return _Sezione(
      titolo: 'Il piano anno per anno',
      nota:
          'In tutto restituisci ${euro(piano.totaleCent)}: ${euro(piano.capitaleCent)} di capitale e '
          '${euro(piano.interessiCent)} di interessi '
          '(${_percento(piano.interessiCent / piano.capitaleCent * 100, decimali: 1)} del prestito).',
      child: Table(
        columnWidths: const {0: IntrinsicColumnWidth()},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              cella('Anno', s: intestazione, destra: false),
              cella('Rate', s: intestazione),
              cella('Interessi', s: intestazione),
              cella('Capitale', s: intestazione),
              cella('Resta', s: intestazione),
            ],
          ),
          for (final a in anni)
            TableRow(
              decoration: a.anno == oggi.year
                  ? BoxDecoration(color: schema.primaryContainer.withValues(alpha: 0.35))
                  : null,
              children: [
                cella(
                  '${a.anno}',
                  s: stile?.copyWith(fontWeight: a.anno == oggi.year ? FontWeight.w600 : null),
                  destra: false,
                ),
                cella(_testoImporto(a.rateCent)),
                cella(_testoImporto(a.interessiCent)),
                cella(_testoImporto(a.capitaleCent)),
                cella(_testoImporto(a.residuoCent)),
              ],
            ),
        ],
      ),
    );
  }
}

/// Scrive o cambia il contratto del prestito [nome]. Restituisce null se
/// chiuso, (impostazioni,) con "Salva" e (null,) con "Togli il piano".
Future<(ImpostazioniMutuo?,)?> apriImpostazioniMutuo(
  BuildContext context, {
  required String nome,
  ImpostazioniMutuo? attuali,
  int debitoCent = 0,
}) => showDialog<(ImpostazioniMutuo?,)>(
  context: context,
  builder: (_) => _DialogoPiano(nome: nome, attuali: attuali, debitoCent: debitoCent),
);

class _DialogoPiano extends StatefulWidget {
  const _DialogoPiano({required this.nome, this.attuali, required this.debitoCent});
  final String nome;
  final ImpostazioniMutuo? attuali;
  final int debitoCent;

  @override
  State<_DialogoPiano> createState() => _DialogoPianoState();
}

class _DialogoPianoState extends State<_DialogoPiano> {
  late final _importo = TextEditingController(
    text: widget.attuali != null
        ? _importo_(widget.attuali!.importoCent)
        : widget.debitoCent > 0
        ? _importo_(widget.debitoCent)
        : '',
  );
  late final _tasso = TextEditingController(
    text: widget.attuali == null ? '' : widget.attuali!.tassoAnnuo.toString().replaceAll('.', ','),
  );
  late final _mesi = TextEditingController(text: widget.attuali?.mesi?.toString() ?? '');
  late final _rata = TextEditingController(
    text: widget.attuali?.rataCent == null ? '' : _importo_(widget.attuali!.rataCent!),
  );
  late final _speseIniziali = TextEditingController(
    text: (widget.attuali?.speseInizialiCent ?? 0) == 0 ? '' : _importo_(widget.attuali!.speseInizialiCent),
  );
  late final _speseRata = TextEditingController(
    text: (widget.attuali?.speseMensiliCent ?? 0) == 0 ? '' : _importo_(widget.attuali!.speseMensiliCent),
  );
  late final _penale = TextEditingController(
    text: (widget.attuali?.penalePercento ?? 0) == 0
        ? ''
        : widget.attuali!.penalePercento.toString().replaceAll('.', ','),
  );
  late bool _conDurata = widget.attuali == null || widget.attuali!.mesi != null;
  late DateTime _primaRata = widget.attuali?.primaRata ?? _primoDelProssimoMese();
  bool _altro = false;
  String? _errore;

  static String _importo_(int cent) => _testoImporto(cent);

  static DateTime _primoDelProssimoMese() {
    final oggi = DateTime.now();
    return DateTime(oggi.year, oggi.month + 1, 1);
  }

  @override
  void dispose() {
    for (final c in [_importo, _tasso, _mesi, _rata, _speseIniziali, _speseRata, _penale]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _cent(TextEditingController c, {bool obbligatorio = false}) {
    if (c.text.trim().isEmpty) return obbligatorio ? null : 0;
    try {
      return centesimiDaTesto(c.text).abs();
    } on FormatException {
      return null;
    }
  }

  double? _numero(TextEditingController c, {bool obbligatorio = false}) {
    if (c.text.trim().isEmpty) return obbligatorio ? null : 0;
    return double.tryParse(c.text.trim().replaceAll(',', '.'));
  }

  /// Le impostazioni per quello che e' scritto, o il motivo per cui non vanno.
  (ImpostazioniMutuo?, String?) get _lettura {
    final importo = _cent(_importo, obbligatorio: true);
    if (importo == null || importo == 0) return (null, 'Scrivi l\'importo del prestito.');
    final tasso = _numero(_tasso, obbligatorio: true);
    if (tasso == null || tasso < 0 || tasso > 50) {
      return (null, 'Scrivi il tasso annuo (TAN), per esempio 3,2.');
    }
    int? mesi;
    int? rata;
    if (_conDurata) {
      mesi = int.tryParse(_mesi.text.trim());
      if (mesi == null || mesi <= 0 || mesi > 600) {
        return (null, 'Scrivi la durata in mesi (12 mesi = 1 anno).');
      }
      if (_rata.text.trim().isNotEmpty) {
        rata = _cent(_rata);
        if (rata == null || rata == 0) return (null, 'La rata non è un importo valido.');
        if (mesiPerEstinguere(importo, tasso, rata) == null) {
          return (
            null,
            'Con questa rata non si copre nemmeno l\'interesse del mese: controlla rata e tasso.',
          );
        }
      }
    } else {
      rata = _cent(_rata, obbligatorio: true);
      if (rata == null || rata == 0) return (null, 'Scrivi la rata del contratto.');
      if (mesiPerEstinguere(importo, tasso, rata) == null) {
        return (null, 'Con questa rata non si copre nemmeno l\'interesse del mese: controlla rata e tasso.');
      }
    }
    final speseIniziali = _cent(_speseIniziali);
    final speseRata = _cent(_speseRata);
    final penale = _numero(_penale);
    if (speseIniziali == null || speseRata == null || penale == null || penale < 0 || penale > 10) {
      return (null, 'Controlla spese e penale.');
    }
    return (
      ImpostazioniMutuo(
        importoCent: importo,
        tassoAnnuo: tasso,
        primaRata: _primaRata,
        mesi: mesi,
        rataCent: rata,
        speseInizialiCent: speseIniziali,
        speseMensiliCent: speseRata,
        penalePercento: penale,
      ),
      null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final (imp, motivo) = _lettura;
    final piano = imp?.piano();
    final taeg = piano == null ? null : imp!.taeg(piano);
    return AlertDialog(
      title: Text('Il piano di ${widget.nome}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _importo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Importo preso in prestito',
                  suffixText: '€',
                  helperText: 'Il capitale all\'inizio, non quello che resta oggi',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tasso,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Tasso annuo (TAN)',
                  suffixText: '%',
                  helperText: 'Sul contratto; per il variabile, quello di oggi',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Conosco la durata')),
                  ButtonSegment(value: false, label: Text('Conosco la rata')),
                ],
                selected: {_conDurata},
                onSelectionChanged: (s) => setState(() => _conDurata = s.first),
              ),
              const SizedBox(height: 12),
              if (_conDurata)
                TextField(
                  controller: _mesi,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Durata',
                    suffixText: 'mesi',
                    helperText: '20 anni = 240 mesi',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
              if (_conDurata) const SizedBox(height: 12),
              TextField(
                controller: _rata,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _conDurata
                      ? 'Rata del contratto (se diversa da quella calcolata)'
                      : 'Rata del contratto',
                  suffixText: '€',
                ),
                onChanged: (_) => setState(() => _errore = null),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('Prima rata il ${data(_primaRata)}')),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _primaRata,
                        firstDate: DateTime(1990),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setState(() => _primaRata = d);
                    },
                    child: const Text('Cambia data'),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: () => setState(() => _altro = !_altro),
                icon: Icon(_altro ? Icons.expand_less : Icons.expand_more),
                label: const Text('Spese e penale'),
              ),
              if (_altro) ...[
                TextField(
                  controller: _speseIniziali,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Spese iniziali',
                    suffixText: '€',
                    helperText: 'Istruttoria, perizia, imposta sostitutiva',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _speseRata,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Spese su ogni rata',
                    suffixText: '€',
                    helperText: 'Incasso rata, assicurazione',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _penale,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Penale di estinzione anticipata',
                    suffixText: '%',
                    helperText: 'Zero per i mutui prima casa dal 2007; al massimo 1% sui prestiti',
                  ),
                  onChanged: (_) => setState(() => _errore = null),
                ),
              ],
              const SizedBox(height: 12),
              if (piano != null && imp != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: schema.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${euro(piano.rataCent)} al mese per ${piano.mesi} rate',
                        style: testo.titleSmall?.copyWith(fontFeatures: _cifre),
                      ),
                      Text(
                        'Interessi in tutto ${euro(piano.interessiCent)}'
                        '${taeg == null ? '' : ' · TAEG ${_percento(taeg)}'}'
                        '${piano.fine == null ? '' : ' · ultima rata ${_meseAnno(piano.fine!)}'}',
                        style: testo.bodySmall,
                      ),
                    ],
                  ),
                )
              else
                Text(
                  _errore ?? motivo ?? '',
                  style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.attuali != null)
          TextButton(onPressed: () => Navigator.pop(context, (null,)), child: const Text('Togli il piano')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () {
            final (imp, motivo) = _lettura;
            if (imp == null) {
              setState(() => _errore = motivo);
              return;
            }
            Navigator.pop(context, (imp,));
          },
          child: const Text('Salva'),
        ),
      ],
    );
  }
}

/// Quanto costa un mutuo o un prestito nuovo: rata, interessi, TAEG e peso
/// sulle entrate. Restituisce la rata (in centesimi) con "Usa questa rata".
Future<int?> apriSimulatoreMutuo(BuildContext context, {required int entrateMensiliCent}) => showDialog<int>(
  context: context,
  builder: (_) => _DialogoSimulatore(entrateMensiliCent: entrateMensiliCent),
);

class _DialogoSimulatore extends StatefulWidget {
  const _DialogoSimulatore({required this.entrateMensiliCent});
  final int entrateMensiliCent;

  @override
  State<_DialogoSimulatore> createState() => _DialogoSimulatoreState();
}

class _DialogoSimulatoreState extends State<_DialogoSimulatore> {
  final _importo = TextEditingController(text: '150.000');
  final _tasso = TextEditingController(text: '3,2');
  final _spese = TextEditingController();
  int _anni = 25;

  @override
  void dispose() {
    _importo.dispose();
    _tasso.dispose();
    _spese.dispose();
    super.dispose();
  }

  (int, double, int)? get _valori {
    try {
      final importo = _importo.text.trim().isEmpty ? 0 : centesimiDaTesto(_importo.text).abs();
      final tasso = double.tryParse(_tasso.text.trim().replaceAll(',', '.'));
      final spese = _spese.text.trim().isEmpty ? 0 : centesimiDaTesto(_spese.text).abs();
      if (importo <= 0 || tasso == null || tasso < 0 || tasso > 50) return null;
      return (importo, tasso, spese);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final v = _valori;
    PianoAmmortamento? piano;
    double? taeg;
    if (v != null) {
      final oggi = DateTime.now();
      piano = pianoAmmortamento(
        capitaleCent: v.$1,
        tassoAnnuo: v.$2,
        mesi: _anni * 12,
        primaRata: giornoDopoMesi(oggi, 1),
      );
      taeg = taegPrestito(piano, erogazione: oggi, speseInizialiCent: v.$3);
    }
    final quota = piano == null ? null : quotaRata(piano.rataCent, widget.entrateMensiliCent);
    final sostenibile = v == null || widget.entrateMensiliCent <= 0
        ? null
        : capitaleSostenibile(widget.entrateMensiliCent, v.$2, _anni * 12);
    return AlertDialog(
      title: const Text('Un mutuo o un prestito: quanto costa?'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _importo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Importo', suffixText: '€'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tasso,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Tasso annuo (TAN)', suffixText: '%'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(child: Text('Durata')),
                  Text('$_anni anni', style: testo.bodyMedium?.copyWith(fontFeatures: _cifre)),
                ],
              ),
              Slider(
                value: _anni.toDouble(),
                min: 1,
                max: 40,
                divisions: 39,
                label: '$_anni anni',
                onChanged: (x) => setState(() => _anni = x.round()),
              ),
              TextField(
                controller: _spese,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Spese iniziali (facoltative)',
                  suffixText: '€',
                  helperText: 'Istruttoria, perizia, imposta sostitutiva: alzano il TAEG',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              if (piano == null)
                Text(
                  'Scrivi importo e tasso.',
                  style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                )
              else ...[
                _Riga('Rata al mese', euro(piano.rataCent), forte: true),
                _Riga('Interessi in tutto', euro(piano.interessiCent)),
                _Riga('Restituisci in tutto', euro(piano.totaleCent + (v?.$3 ?? 0))),
                if (taeg != null) _Riga('TAEG', _percento(taeg)),
                if (quota != null) ...[
                  const Divider(height: 16),
                  Text(
                    'La rata è il ${_percento(quota, decimali: 1)} delle tue entrate di un mese normale '
                    '(${euro(widget.entrateMensiliCent)}): ${livelloRata(quota).nome.toLowerCase()}.',
                    style: testo.bodyMedium?.copyWith(
                      color: switch (livelloRata(quota)) {
                        LivelloRata.leggera => colori.positivo,
                        LivelloRata.pesante => colori.ambra,
                        LivelloRata.eccessiva => schema.error,
                      },
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (sostenibile != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Con una rata al ${quotaRataPrudente.round()}% delle entrate, a questo tasso e durata, '
                        'potresti chiedere fino a ${euro(sostenibile)}.',
                        style: testo.bodySmall,
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        FilledButton(
          onPressed: piano == null ? null : () => Navigator.pop(context, piano!.rataCent),
          child: const Text('Usa questa rata'),
        ),
      ],
    );
  }
}
