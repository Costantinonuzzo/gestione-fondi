import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto, apriInteressiDeposito;
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/moduli.dart';
import '../dati/interessi_deposito.dart';
import '../dati/servizi.dart';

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
