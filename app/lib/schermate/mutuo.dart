import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto;
import '../comune/blocchi.dart';
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/mutui.dart';
import '../dati/servizi.dart';

part 'mutuo/dialoghi.dart';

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
      Text(euro(q.debitoCent), style: testo.displaySmall?.copyWith(fontFeatures: cifreTabellari)),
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
            RiquadroDato(
              titolo: 'Rata',
              valore: euro(piano.rataCent),
              nota: 'il giorno ${imp.primaRata.day} del mese',
            ),
            RiquadroDato(
              titolo: 'Rate rimaste',
              valore: '${q.rateRimaste} su ${piano.mesi}',
              nota: piano.fine == null ? null : 'ultima il ${data(piano.fine!)}',
            ),
            RiquadroDato(
              titolo: 'Interessi ancora da pagare',
              valore: euro(q.interessiRimastiCent),
              nota: 'su ${euro(piano.interessiCent)} in tutto il piano',
            ),
            RiquadroDato(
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
        SchedaSezione(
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

class _Riga extends StatelessWidget {
  const _Riga(this.nome, this.valore, {this.forte = false});
  final String nome;
  final String valore;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: cifreTabellari);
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
    return SchedaSezione(
      titolo: 'La rata sulle entrate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_percento(quota, decimali: 1), style: testo.headlineSmall?.copyWith(fontFeatures: cifreTabellari)),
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
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: cifreTabellari);
    return SchedaSezione(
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
    final stile = testo.bodySmall?.copyWith(fontFeatures: cifreTabellari);
    final intestazione = testo.labelSmall?.copyWith(color: schema.onSurfaceVariant);
    Widget cella(String t, {TextStyle? s, bool destra = true}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Text(t, style: s ?? stile, textAlign: destra ? TextAlign.right : TextAlign.left),
    );
    return SchedaSezione(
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
