import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto, apriInteressiDeposito;
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/moduli.dart';
import '../dati/interessi_deposito.dart';
import '../dati/servizi.dart';
import 'proiezione.dart';

/// Apre la pagina del conto deposito (o salvadanaio) [contoId].
Future<void> apriContoDeposito(BuildContext context, String contoId) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => PaginaContoDeposito(contoId: contoId)));

/// Saldo del conto deposito giorno per giorno, dove arriva in un anno se lo
/// si lascia cosi', e interessi mese per mese.
class PaginaContoDeposito extends StatefulWidget {
  const PaginaContoDeposito({super.key, required this.contoId});
  final String contoId;

  @override
  State<PaginaContoDeposito> createState() => _PaginaContoDepositoState();
}

class _PaginaContoDepositoState extends State<PaginaContoDeposito> {
  Stream<AndamentoDeposito?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.interessiDeposito.osservaAndamento(widget.contoId);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AndamentoDeposito?>(
    stream: _dati,
    builder: (context, s) {
      final a = s.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(a?.nome ?? 'Conto deposito'),
          actions: [
            if (a != null)
              IconButton(
                tooltip: 'Aggiorna saldo',
                icon: const Icon(Icons.edit_note),
                onPressed: () => aggiornaValoreConto(
                  context,
                  accountId: a.contoId,
                  nome: a.nome,
                  saldoCent: a.saldoCent,
                  deposito: true,
                  interessiAutomatici: a.impostazioni != null,
                ),
              ),
            if (a != null && a.tipo == 'risparmio')
              IconButton(
                tooltip: 'Interessi',
                icon: const Icon(Icons.percent),
                onPressed: () => apriInteressiDeposito(
                  context,
                  contoId: a.contoId,
                  nome: a.nome,
                  cointestato: a.cointestato,
                ),
              ),
            if (a != null)
              IconButton(
                tooltip: 'Modifica conto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final archivio = Servizi.of(context).archivio;
                  final conto = (await archivio.conti().first).where((c) => c.id == a.contoId).firstOrNull;
                  if (conto != null && context.mounted) await apriConto(context, conto);
                },
              ),
          ],
        ),
        body: switch ((s.connectionState, a)) {
          (_, final a?) => Larghezza(
            massima: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: _contenuto(context, a),
            ),
          ),
          (ConnectionState.waiting, _) => const Center(child: CircularProgressIndicator()),
          _ => const Center(child: Text('Questo conto non c\'è più.')),
        },
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, AndamentoDeposito a) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final grafici = ColoriGrafici.of(context);
    const cifre = [FontFeature.tabularFigures()];
    final imp = a.impostazioni;
    final deposito = a.tipo == 'risparmio';
    final anno = DateTime.now().year;

    return [
      Text('Saldo di oggi', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
      Text(euro(a.saldoCent), style: testo.displaySmall?.copyWith(fontFeatures: cifre)),
      const SizedBox(height: 12),
      if (imp != null)
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Dato(titolo: 'Interessi netti nel $anno', valore: euro(a.nettiAnnoCent)),
            if (a.nettiInUnAnnoCent case final netti?)
              _Dato(
                titolo: 'In un anno con questo saldo',
                valore: euro(netti),
                nota: 'circa ${euro(netti ~/ 12)} al mese',
              ),
            _Dato(
              titolo: 'Tasso',
              valore: imp.descrizione(cointestato: a.cointestato),
            ),
          ],
        )
      else if (deposito)
        Card(
          child: ListTile(
            leading: const Icon(Icons.percent),
            title: const Text('Gli interessi non sono calcolati'),
            subtitle: const Text('Scegli il tuo piano Revolut: l\'app li calcola ogni giorno come la banca.'),
            trailing: FilledButton(
              onPressed: () => apriInteressiDeposito(
                context,
                contoId: a.contoId,
                nome: a.nome,
                cointestato: a.cointestato,
              ),
              child: const Text('Calcola'),
            ),
          ),
        ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Andamento del saldo', style: testo.titleMedium),
              const SizedBox(height: 12),
              LineeSaldi(
                giorni: a.giorni,
                serie: [
                  SerieLinea('Saldo', a.saldi, grafici.serie1, area: a.previsti.isEmpty),
                  if (a.previsti.isNotEmpty) SerieLinea('Se lo lasci così', a.previsti, grafici.serie2),
                ],
                altezza: 220,
              ),
              if (a.previsti.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '"Se lo lasci così": il saldo dei prossimi 12 mesi senza altri versamenti né prelievi, '
                  'con gli interessi che si sommano ogni giorno.',
                  style: testo.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      if (deposito || a.mesi.isNotEmpty) _Interessi(a),
      if (deposito && imp != null && imp.tassoLordo == null) _ConfrontoPiani(a),
      if (deposito)
        CardProiezione(
          capitaleCent: a.saldoCent,
          tassoLordo: imp == null ? 0 : imp.tassoOggi(a.saldoCent, cointestato: a.cointestato),
          notaTasso: imp == null ? 'interessi non calcolati' : 'il tasso di oggi di questo conto',
          titolo: 'Fra 1, 3, 5 e 10 anni',
        ),
      if (imp != null) ...[
        const SizedBox(height: 8),
        Text(
          'Come Revolut: gli interessi maturano ogni giorno sul saldo di fine giornata (tasso lordo diviso i '
          'giorni dell\'anno), arrivano il giorno dopo al netto della ritenuta del 26% e solo da 0,01 €. '
          'Tassi del foglio informativo del $tassiRevolutAggiornatiAl: se Revolut li cambia, scrivi il nuovo '
          'tasso in Interessi.',
          style: testo.bodySmall,
        ),
      ],
    ];
  }
}

/// Il piano Revolut conviene? Solo per gli interessi del deposito con questo
/// saldo: interessi in piu' rispetto a Standard contro il canone.
class _ConfrontoPiani extends StatelessWidget {
  const _ConfrontoPiani(this.a);
  final AndamentoDeposito a;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final piano = a.impostazioni!.piano;
    final confronti = confrontaPianiRevolut(a.saldoCent, cointestato: a.cointestato);
    final mio = confronti.singleWhere((c) => c.piano == piano);
    final pareggio = saldoDiPareggioRevolut(piano, cointestato: a.cointestato);
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final intestazione = testo.labelMedium?.copyWith(color: schema.onSurfaceVariant);
    final reale2 = rendimentoReale(mio.tassoMedio, inflazione: inflazioneObiettivoBce);
    final realeOggi = rendimentoReale(mio.tassoMedio, inflazione: inflazioneUltimaIstat);
    final String giudizio;
    if (piano == PianoRevolut.standard) {
      giudizio = 'Con Standard non paghi canone: gli interessi sono tutti tuoi.';
    } else if (mio.siRipaga) {
      giudizio =
          'Con ${euro(a.saldoCent)} sul deposito, ${piano.nome} rende ${euro(mio.inPiuDiStandardCent)} netti l\'anno '
          'in più di Standard e costa ${euro(mio.canoneAnnoCent)}: il canone si ripaga con i soli interessi.';
    } else if (pareggio == null) {
      giudizio =
          '${piano.nome} ha gli stessi tassi di Standard sul deposito: il canone di ${euro(mio.canoneAnnoCent)} '
          'l\'anno va giustificato con gli altri vantaggi del piano.';
    } else {
      giudizio =
          'Con ${euro(a.saldoCent)} sul deposito, ${piano.nome} rende ${euro(mio.inPiuDiStandardCent)} netti l\'anno '
          'in più di Standard ma costa ${euro(mio.canoneAnnoCent)}: per ripagarlo con i soli interessi '
          'servono almeno ${euro(pareggio)} sul deposito.';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Il piano ${piano.nome} conviene?', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(giudizio),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      _cella(Text('Piano', style: intestazione)),
                      _cella(Text('Tasso medio', style: intestazione)),
                      _cella(Text('Interessi netti', style: intestazione)),
                      _cella(Text('Canone', style: intestazione)),
                      _cella(Text('Resta', style: intestazione)),
                    ],
                  ),
                  for (final c in confronti)
                    TableRow(
                      decoration: c.piano == piano
                          ? BoxDecoration(color: schema.primaryContainer.withValues(alpha: 0.4))
                          : null,
                      children: [
                        _cella(
                          Text(c.piano == piano ? '${c.piano.nome} (il tuo)' : c.piano.nome, style: cifre),
                        ),
                        _cella(
                          Text('${c.tassoMedio.toStringAsFixed(2).replaceAll('.', ',')}%', style: cifre),
                        ),
                        _cella(Text(euro(c.nettiAnnoCent), style: cifre)),
                        _cella(
                          Text(c.canoneAnnoCent == 0 ? '—' : '-${euro(c.canoneAnnoCent)}', style: cifre),
                        ),
                        _cella(
                          Text(
                            euro(c.risultatoCent),
                            style: cifre?.copyWith(color: c.risultatoCent < 0 ? schema.error : null),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Rendimento reale del tuo deposito: ${_conSegno(reale2)} l\'anno con l\'inflazione al 2% '
              '(obiettivo BCE), ${_conSegno(realeOggi)} con il ${inflazioneUltimaIstat.toStringAsFixed(1).replaceAll('.', ',')}% '
              'di $inflazioneIstatAggiornataAl (ISTAT). Interessi di un anno con il saldo di oggi fermo, al netto '
              'della ritenuta del 26%; canoni del listino di $canoniRevolutAggiornatiAl, pagamento mensile. '
              'Conta solo il deposito: assicurazioni, cambi, prelievi e gli altri vantaggi del piano non sono in questo conto.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  static Widget _cella(Widget w) => Padding(padding: const EdgeInsets.fromLTRB(0, 4, 16, 4), child: w);
}

String _conSegno(double x) => '${x >= 0 ? '+' : '-'}${x.abs().toStringAsFixed(2).replaceAll('.', ',')}%';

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
              Text(
                valore,
                style: testo.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (nota != null) Text(nota!, style: testo.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interessi arrivati mese per mese: colonne degli ultimi 12 mesi e tabella.
class _Interessi extends StatelessWidget {
  const _Interessi(this.a);
  final AndamentoDeposito a;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final ultimi = <PuntoMese>[];
    if (a.mesi.isNotEmpty) {
      final perMese = {for (final m in a.mesi) m.mese: m.nettiCent};
      final ultimo = a.mesi.last.mese;
      final primo = a.mesi.first.mese;
      for (var i = 11; i >= 0; i--) {
        final m = DateTime(ultimo.year, ultimo.month - i);
        if (m.isBefore(primo)) continue;
        ultimi.add(PuntoMese(m, 0, perMese[m] ?? 0));
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Interessi mese per mese', style: testo.titleMedium),
            const SizedBox(height: 12),
            if (a.mesi.isEmpty)
              Text(
                a.impostazioni == null
                    ? 'Nessun interesse registrato su questo conto.'
                    : 'Ancora nessun interesse: quelli di oggi arrivano domani, al netto della ritenuta.',
              )
            else ...[
              ColonneMensili(punti: ultimi, serieUnica: 'Interessi netti', altezza: 180),
              const SizedBox(height: 8),
              for (final m in a.mesi.reversed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${_maiuscola(nomeMese(m.mese.month))} ${m.mese.year}'),
                  subtitle: m.lordiCent == null
                      ? null
                      : Text('Lordi ${euro(m.lordiCent!)} · ritenuta 26% ${euro(m.ritenutaCent ?? 0)}'),
                  trailing: Text('+${euro(m.nettiCent)}', style: cifre),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String _maiuscola(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
