import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/consigli.dart';
import '../dati/servizi.dart';
import 'fondo_emergenza.dart';
import 'piani.dart' show apriEditorObiettivo;

/// Livello mostrato con icona e parola, non solo col colore.
(IconData, String, Color) statoSalute(BuildContext context, LivelloSalute l) {
  final schema = Theme.of(context).colorScheme;
  return switch (l) {
    LivelloSalute.buono => (Icons.check_circle_outline, 'Buono', schema.primary),
    LivelloSalute.discreto => (Icons.remove_circle_outline, 'Discreto', schema.tertiary),
    LivelloSalute.attenzione => (Icons.warning_amber_rounded, 'Da migliorare', schema.error),
  };
}

String _mesi(double m) =>
    '${m.toStringAsFixed(1).replaceAll('.', ',')} ${m >= 0.95 && m < 1.05 ? 'mese' : 'mesi'}';

/// Riquadro del cruscotto: punteggio e fondo emergenza in una riga.
class RiquadroSalute extends StatefulWidget {
  const RiquadroSalute({super.key});

  @override
  State<RiquadroSalute> createState() => _RiquadroSaluteState();
}

class _RiquadroSaluteState extends State<RiquadroSalute> {
  Stream<SaluteFinanziaria>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.consigli.osservaSalute();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SaluteFinanziaria>(
      stream: _dati,
      builder: (context, s) {
        final salute = s.data;
        if (salute == null || !salute.datiSufficienti) return const SizedBox.shrink();
        final (icona, _, colore) = statoSalute(context, salute.livello);
        final risparmio = salute.indicatori.firstWhere((i) => i.chiave == 'risparmio');
        return RigaModulo(
          icona: icona,
          colore: colore,
          titolo: 'Salute finanziaria: ${salute.punteggio}/100 · ${salute.giudizio}',
          sottotitolo: 'Fondo emergenza ${_mesi(salute.fondo.mesiCoperti)} · risparmi il ${risparmio.valore}',
          onTap: () => apriSalute(context),
        );
      },
    );
  }
}

Future<void> apriSalute(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaSalute()));

/// Salute finanziaria: punteggio, fondo emergenza e indicatori con spiegazione.
class PaginaSalute extends StatefulWidget {
  const PaginaSalute({super.key});

  @override
  State<PaginaSalute> createState() => _PaginaSaluteState();
}

class _PaginaSaluteState extends State<PaginaSalute> {
  Stream<SaluteConStorico>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.consigli.osservaSaluteConStorico();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Salute finanziaria')),
      body: StreamBuilder<SaluteConStorico>(
        stream: _dati,
        builder: (context, s) {
          final conStorico = s.data;
          final salute = conStorico?.salute;
          if (conStorico == null || salute == null) return const Center(child: CircularProgressIndicator());
          if (!salute.datiSufficienti) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Servono almeno un mese intero di entrate e uscite.\n'
                  'Importa l\'estratto conto o collega la banca e torna qui.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _Punteggio(salute, rispettoAlMeseScorso: conStorico.rispettoAlMeseScorso),
              if (conStorico.perMese.length > 1) _Storico(conStorico),
              _Fondo(salute.fondo, variabilita: salute.variabilitaEntrate),
              if (salute.autonomia case final a?) _Autonomia(a),
              if (salute.regola case final r?) _Regola(r),
              const SizedBox(height: 8),
              for (final i in salute.indicatori) _Indicatore(i),
            ],
          );
        },
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.quota, this.colore);
  final double quota;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1).toDouble(),
        minHeight: 8,
        color: colore,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        semanticsLabel: 'Quota raggiunta',
      ),
    );
  }
}

class _Punteggio extends StatelessWidget {
  const _Punteggio(this.s, {this.rispettoAlMeseScorso});
  final SaluteFinanziaria s;

  /// Punti in piu' o in meno rispetto al mese scorso (null se non c'e').
  final int? rispettoAlMeseScorso;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final (icona, _, colore) = statoSalute(context, s.livello);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${s.punteggio}', style: testo.displaySmall),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text('/100', style: testo.titleMedium),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Icon(icona, color: colore),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(s.giudizio, style: testo.titleMedium, textAlign: TextAlign.end),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _Barra(s.punteggio / 100, colore),
            if (rispettoAlMeseScorso case final d?) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    d > 0
                        ? Icons.trending_up
                        : d < 0
                        ? Icons.trending_down
                        : Icons.trending_flat,
                    size: 16,
                    color: testo.bodySmall?.color,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      d == 0
                          ? 'Come il mese scorso'
                          : '${d > 0 ? '+' : ''}$d ${d.abs() == 1 ? 'punto' : 'punti'} dal mese scorso',
                      style: testo.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Sugli ultimi ${s.mesiAnalizzati == 1 ? 'mese intero' : '${s.mesiAnalizzati} mesi interi'}, '
              'tutti i conti: ${euro(s.entrateMensiliCent)} di entrate in un mese normale (come nel piano '
              'di risparmio) e in media ${euro(s.usciteMensiliCent)} di uscite al mese.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Fondo extends StatelessWidget {
  const _Fondo(this.f, {this.variabilita});
  final FondoEmergenza f;

  /// Quanto cambiano le entrate da un mese all'altro (per le domande del fondo su misura).
  final double? variabilita;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final mesi = f.mesiCoperti;
    Widget riga(String etichetta, int cent) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(child: Text(etichetta)),
          Text(euro(cent), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
    final obiettivo = f.mesiObiettivo;
    final meta = obiettivo <= 6 ? 3 : (obiettivo / 2).ceil();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fondo emergenza', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Copre ${_mesi(mesi)} di ${f.soloEssenziali ? 'spese essenziali' : 'spese'}. '
              '${f.suMisura ? 'Per la tua situazione l\'ideale sono $obiettivo mesi.' : 'L\'ideale è tra 3 e 6 mesi.'}',
            ),
            const SizedBox(height: 8),
            _Barra(mesi / obiettivo, mesi >= meta ? schema.primary : schema.tertiary),
            Row(
              children: [
                const Text('0'),
                const Spacer(),
                // il punto di mezzo della barra, solo se cade su un numero intero di mesi
                if (obiettivo.isEven)
                  Text('${obiettivo ~/ 2} mesi', style: testo.bodySmall)
                else
                  const SizedBox.shrink(),
                const Spacer(),
                Text('$obiettivo mesi', style: testo.bodySmall),
              ],
            ),
            const SizedBox(height: 4),
            riga('Soldi sui conti', f.liquidiCent),
            // "essenziali" = casa, utenze, spesa, salute, trasporti; qui sotto "necessarie"
            // conta anche le importanti: due cifre diverse, quindi due nomi diversi
            riga(f.soloEssenziali ? 'Spese essenziali al mese (casa, utenze, spesa...)' : 'Spese al mese', f.speseMensiliCent),
            if (f.suMisura)
              riga('Obiettivo su misura: $obiettivo mesi', f.obiettivoCent)
            else ...[
              riga('Obiettivo 3 mesi', f.treMesiCent),
              riga('Obiettivo 6 mesi', f.seiMesiCent),
            ],
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => apriFondoSuMisura(context, variabilita: variabilita),
                    icon: const Icon(Icons.tune),
                    label: Text(f.suMisura ? 'Cambia le risposte' : 'Quanti mesi servono a te?'),
                  ),
                  if (f.mancantePer(obiettivo) > 0)
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          apriEditorObiettivo(context, nome: 'Fondo emergenze', importoCent: f.obiettivoCent),
                      icon: const Icon(Icons.savings_outlined),
                      label: const Text('Crea l\'obiettivo Fondo emergenze'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Indicatore extends StatelessWidget {
  const _Indicatore(this.i);
  final IndicatoreSalute i;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final (icona, parola, colore) = statoSalute(context, i.livello);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icona, color: colore),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(i.nome, style: testo.titleSmall)),
                      Text(i.valore, style: testo.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('$parola · ${i.punti} punti su ${i.massimo}', style: testo.bodySmall),
                  const SizedBox(height: 4),
                  Text(i.spiegazione),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _percentoIntero(double x) => '${(x * 100).round()}%';

/// Fin quando bastano i soldi se le entrate si fermassero oggi.
class _Autonomia extends StatelessWidget {
  const _Autonomia(this.a);
  final Autonomia a;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    String quando(DateTime? d, double? mesi) => d == null || mesi == null
        ? 'oltre 50 anni'
        : '${_mesi(mesi)}, fino a ${nomeMese(d.month).toLowerCase()} ${d.year}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Se le entrate si fermassero oggi', style: testo.titleMedium),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.hourglass_bottom_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Con le spese di adesso: ${quando(a.finoAl, a.mesi)}'),
                      const SizedBox(height: 4),
                      Text(
                        'Tagliando il superfluo (solo essenziali e importanti): '
                        '${quando(a.finoAlSoloNecessita, a.mesiSoloNecessita)}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${euro(a.liquidiCent)} sui conti e nei risparmi, contro ${euro(a.speseMensiliCent)} di spese '
              'al mese (${euro(a.necessitaMensiliCent)} tra essenziali e importanti), in media negli ultimi mesi.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Regola 50/30/20: necessita', desideri, risparmio.
class _Regola extends StatelessWidget {
  const _Regola(this.r);
  final Regola503020 r;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    Widget parte(
      String nome,
      String spiegazione,
      double quota,
      int cent,
      double limite, {
      bool minimo = false,
    }) {
      final ok = minimo ? quota >= limite : quota <= limite;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                  size: 18,
                  color: ok ? schema.primary : schema.tertiary,
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(nome, style: testo.titleSmall)),
                Text('${_percentoIntero(quota)} · ${euro(cent)}', style: testo.titleSmall),
              ],
            ),
            const SizedBox(height: 4),
            _Barra(quota, ok ? schema.primary : schema.tertiary),
            const SizedBox(height: 2),
            Text(
              '$spiegazione: ${minimo ? 'almeno' : 'al massimo'} il ${_percentoIntero(limite)}',
              style: testo.bodySmall,
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Regola 50/30/20', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Come si dividono le entrate di un mese normale (${euro(r.entrateCent)}) negli ultimi mesi interi.',
              style: testo.bodySmall,
            ),
            parte(
              'Necessità',
              'Casa, utenze, spesa, salute, trasporti',
              r.quotaNecessita,
              r.necessitaCent,
              0.5,
            ),
            parte(
              'Desideri',
              'Svago, ristoranti, viaggi, shopping${r.nonClassificateCent > 0 ? ' e spese senza categoria' : ''}',
              r.quotaDesideri,
              r.desideriCent + r.nonClassificateCent,
              0.3,
            ),
            parte('Risparmio', 'Quello che resta', r.quotaRisparmio, r.risparmioCent, 0.2, minimo: true),
            const SizedBox(height: 10),
            Text(r.consiglio),
          ],
        ),
      ),
    );
  }
}

/// Il punteggio mese per mese, per vedere la strada fatta.
class _Storico extends StatelessWidget {
  const _Storico(this.c);
  final SaluteConStorico c;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final mesi = c.perMese;
    final ultimi = mesi.length > 12 ? mesi.sublist(mesi.length - 12) : mesi;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Il punteggio negli ultimi mesi', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text('L\'ultimo valore calcolato in ogni mese, su questo dispositivo.', style: testo.bodySmall),
            const SizedBox(height: 12),
            ColonneMensili(
              punti: [for (final (m, p) in ultimi) PuntoMese(m, 0, p * 100)],
              serieUnica: 'Punteggio',
              altezza: 160,
              formatoAsse: (c) => '${c ~/ 100}',
              formatoValore: (c) => '${c ~/ 100}/100',
            ),
          ],
        ),
      ),
    );
  }
}
