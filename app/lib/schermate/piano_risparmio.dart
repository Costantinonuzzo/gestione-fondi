import 'package:flutter/services.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/archivio.dart';
import '../dati/piano_risparmio.dart';
import '../dati/servizi.dart';
import 'irpef.dart';
import 'proiezione.dart';
import 'simulatore.dart';

final _formatoMese = DateFormat('MMMM', 'it_IT');
String _nomeMese(DateTime m) {
  final s = _formatoMese.format(m);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

String _percento(double q) => '${(q * 100).round()}%';
const _cifre = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

Future<void> apriPianoRisparmio(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Piano di risparmio')),
      body: const PianoRisparmioVista(),
    ),
  ),
);

/// Riquadro del cruscotto: quanto mettere da parte questo mese e quanto manca.
class RiquadroPianoRisparmio extends StatefulWidget {
  const RiquadroPianoRisparmio({super.key});

  @override
  State<RiquadroPianoRisparmio> createState() => _RiquadroPianoRisparmioState();
}

class _RiquadroPianoRisparmioState extends State<RiquadroPianoRisparmio> {
  Stream<PianiRisparmio>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.pianoRisparmio.osserva();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PianiRisparmio>(
      stream: _dati,
      builder: (context, s) {
        final piani = s.data;
        if (piani == null || !piani.datiSufficienti) return const SizedBox.shrink();
        final p = piani.piano;
        final colori = ColoriApp.of(context);
        final messo = p.dati.messoDaParteCent;
        return RigaModulo(
          icona: p.raggiunto ? Icons.check_circle_outline : Icons.savings_outlined,
          colore: p.raggiunto ? colori.positivo : null,
          titolo: p.obiettivoCent <= 0
              ? 'Piano di risparmio: questo mese non c\'è margine'
              : p.raggiunto
              ? 'Piano di risparmio: fatto per questo mese'
              : 'Piano di risparmio: ${euro(p.obiettivoCent)} da mettere da parte',
          sottotitolo: p.raggiunto
              ? 'Hai già messo da parte ${euro(messo)} sui ${euro(p.obiettivoCent)} del piano'
              : p.obiettivoCent <= 0
              ? p.consiglio
              : 'Fatti ${euro(messo < 0 ? 0 : messo)} · mancano ${euro(p.mancanteCent)} · '
                    'intensità ${p.intensita.nome.toLowerCase()}',
          onTap: () => apriPianoRisparmio(context),
        );
      },
    );
  }
}

/// Il piano di risparmio del mese: quanto mettere da parte, dove, quanto
/// resta da spendere e come e' calcolato. Si sceglie l'intensita'.
class PianoRisparmioVista extends StatefulWidget {
  const PianoRisparmioVista({super.key});

  @override
  State<PianoRisparmioVista> createState() => _PianoRisparmioVistaState();
}

class _PianoRisparmioVistaState extends State<PianoRisparmioVista> {
  Stream<PianiRisparmio>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.pianoRisparmio.osserva();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PianiRisparmio>(
      stream: _dati,
      builder: (context, s) {
        final piani = s.data;
        if (piani == null) return const Center(child: CircularProgressIndicator());
        if (!piani.datiSufficienti) {
          return ListView(
            children: const [
              StatoVuoto(
                icona: Icons.savings_outlined,
                testo: 'Per il piano serve un mese intero di entrate e spese',
                spiegazione: 'Importa l\'estratto conto o collega la banca e torna qui.',
              ),
            ],
          );
        }
        final p = piani.piano;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Larghezza(
              massima: 760,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Obiettivo(p),
                  _Intensita(piani),
                  _Quote(p),
                  _DaSpendere(p),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.alt_route_rounded),
                      title: const Text('E se…'),
                      subtitle: const Text(
                        'Prova un aumento, un affitto nuovo, una rata o una spesa grande e guarda cosa cambia',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => apriSimulatore(context),
                    ),
                  ),
                  _Calcolo(p, manuali: piani.abitualiManuali),
                  _Proiezione(p),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.quota, this.colore, {this.sfondo});
  final double quota;
  final Color colore;
  final Color? sfondo;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1).toDouble(),
        minHeight: 8,
        color: colore,
        backgroundColor: sfondo ?? Theme.of(context).colorScheme.surfaceContainerHighest,
        semanticsLabel: 'Avanzamento',
      ),
    );
  }
}

/// Quanto mettere da parte nel mese, su sfondo a gradiente, con quanto e' gia' fatto.
class _Obiettivo extends StatelessWidget {
  const _Obiettivo(this.p);
  final PianoRisparmio p;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final inchiostro = colori.testoSuGradiente;
    final tenue = inchiostro.withValues(alpha: 0.8);
    final messo = p.dati.messoDaParteCent;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colori.gradiente,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.savings_outlined, size: 18, color: inchiostro),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Da mettere da parte a ${_nomeMese(p.dati.mese).toLowerCase()}',
                  style: testo.labelLarge?.copyWith(color: inchiostro),
                ),
              ),
              Text(
                'Intensità ${p.intensita.nome.toLowerCase()}',
                style: testo.labelMedium?.copyWith(color: tenue),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(p.obiettivoCent),
              style: testo.displaySmall?.copyWith(color: inchiostro, fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            p.entrateCent <= 0
                ? 'Nessuna entrata nel mese'
                : 'Il ${_percento(p.tasso)} delle entrate del mese (${euro(p.entrateCent)})',
            style: testo.bodyMedium?.copyWith(color: tenue),
          ),
          if (p.obiettivoCent > 0) ...[
            const SizedBox(height: 14),
            _Barra(
              p.avanzamento,
              p.raggiunto ? colori.positivo : Theme.of(context).colorScheme.primary,
              sfondo: colori.velo,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  p.raggiunto ? Icons.check_circle_outline : Icons.schedule,
                  size: 16,
                  color: p.raggiunto ? colori.positivo : inchiostro,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    p.raggiunto
                        ? 'Fatto: già messi da parte ${euro(messo)}'
                        : messo < 0
                        ? 'Questo mese hai prelevato ${euro(-messo)} dai risparmi: mancano ${euro(p.mancanteCent)}'
                        : 'Già messi da parte ${euro(messo)} · mancano ${euro(p.mancanteCent)}',
                    style: testo.bodyMedium?.copyWith(color: inchiostro),
                  ),
                ),
              ],
            ),
          ],
          if (!p.raggiunto && p.mancanteCent > 0) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => apriSpostaRisparmi(context, p.mancanteCent),
              icon: const Icon(Icons.move_down_rounded),
              label: Text('Sposta ${euro(p.mancanteCent)} sui risparmi'),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: colori.velo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline, size: 18, color: colori.ambra),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(p.consiglio, style: testo.bodyMedium?.copyWith(color: inchiostro)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Scelta dell'intensita', con quanto chiederebbe ciascuna questo mese.
class _Intensita extends StatelessWidget {
  const _Intensita(this.piani);
  final PianiRisparmio piani;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Quanto spingere', style: testo.titleMedium),
            const SizedBox(height: 10),
            SegmentedButton<IntensitaRisparmio>(
              showSelectedIcon: false,
              segments: [
                for (final i in IntensitaRisparmio.values)
                  ButtonSegment(
                    value: i,
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // su un telefono stretto "Equilibrato" andava a capo a meta' parola
                        FittedBox(fit: BoxFit.scaleDown, child: Text(i.nome, maxLines: 1, softWrap: false)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(euro(piani.perIntensita[i]!.obiettivoCent), style: testo.labelSmall, maxLines: 1),
                        ),
                      ],
                    ),
                  ),
              ],
              selected: {piani.scelta},
              onSelectionChanged: (s) => Servizi.of(context).archivio.pianoRisparmio.scegliIntensita(s.first),
            ),
            const SizedBox(height: 10),
            Text(piani.scelta.descrizione, style: testo.bodySmall),
            if (piani.piano.guidatoDalleRichieste) ...[
              const SizedBox(height: 8),
              Text(
                'Questo mese le spese previste e gli obiettivi con una data chiedono già '
                '${euro(piani.piano.obiettivoCent)}: l\'intensità da sola darebbe '
                '${euro(piani.piano.obiettivoIntensitaCent)} e conta quando il margine supera queste richieste.',
                style: testo.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Dove vanno i soldi messi da parte, in ordine di priorita'.
class _Quote extends StatelessWidget {
  const _Quote(this.p);
  final PianoRisparmio p;

  @override
  Widget build(BuildContext context) {
    if (p.quote.isEmpty) return const SizedBox.shrink();
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    (IconData, String) aspetto(QuotaPiano q) => switch (q.tipo) {
      TipoQuota.speseAnnuali => (
        Icons.event_repeat,
        'Bollo, assicurazioni, tasse e spese previste: quando arrivano i soldi ci sono già.',
      ),
      TipoQuota.fondoBase => (
        Icons.shield_outlined,
        'Prima di tutto 3 mesi di spese necessarie da parte, per gli imprevisti.',
      ),
      TipoQuota.obiettivo => (
        Icons.flag_outlined,
        q.incompleta
            ? 'Per arrivare in tempo servirebbero ${euro(q.richiestoCent!)} al mese.'
            : 'La quota del mese per arrivare in tempo.',
      ),
      TipoQuota.fondoCompleto => (
        Icons.verified_user_outlined,
        'Il fondo completo per stare tranquilli anche con un lungo imprevisto.',
      ),
      TipoQuota.libero => (
        Icons.trending_up,
        'Fondo e scadenze sono a posto: risparmio libero, da investire o per i progetti futuri.',
      ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Dove vanno', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text('In ordine di priorità: prima le cose che arriveranno comunque.', style: testo.bodySmall),
            const SizedBox(height: 8),
            for (final q in p.quote)
              if (aspetto(q) case (final icona, final spiegazione))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconaModulo(icona, dimensione: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(q.nome, style: testo.bodyLarge)),
                                Text(euro(q.importoCent), style: testo.bodyLarge?.merge(_cifre)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              spiegazione,
                              style: testo.bodySmall?.copyWith(color: q.incompleta ? schema.error : null),
                            ),
                          ],
                        ),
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

/// Quanto resta da spendere per i desideri, tolti necessita' e risparmio.
class _DaSpendere extends StatelessWidget {
  const _DaSpendere(this.p);
  final PianoRisparmio p;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final libero = p.liberoPerDesideriCent;
    final spesi = p.dati.desideriSpesiCent;
    final restano = p.desideriRestantiCent;
    final quota = libero <= 0 ? 1.0 : spesi / libero;
    final sforato = restano < 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Per i desideri', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Svago, ristoranti, shopping e le altre spese non necessarie: quello che resta dopo '
              'le spese necessarie e il risparmio.',
              style: testo.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text('Nel mese', style: testo.bodyLarge)),
                Text(euro(libero), style: testo.bodyLarge?.merge(_cifre)),
              ],
            ),
            const SizedBox(height: 8),
            _Barra(quota, sforato ? schema.error : colori.menta),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  sforato ? Icons.error_outline : Icons.check_circle_outline,
                  size: 16,
                  color: sforato ? schema.error : colori.positivo,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    sforato
                        ? 'Spesi ${euro(spesi)}: ${euro(-restano)} oltre il piano, che si prendono dal risparmio.'
                        : 'Spesi ${euro(spesi)} · restano ${euro(restano)}, '
                              'cioè ${euro(p.desideriAlGiornoCent)} al giorno per ${p.giorniRestanti} '
                              '${p.giorniRestanti == 1 ? 'giorno' : 'giorni'}',
                    style: testo.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Dove arrivano i risparmi fra 1, 3, 5 e 10 anni mettendo da parte la quota
/// del piano, al tasso del conto deposito se c'e' (altrimenti senza interessi).
class _Proiezione extends StatefulWidget {
  const _Proiezione(this.p);
  final PianoRisparmio p;

  @override
  State<_Proiezione> createState() => _ProiezioneState();
}

class _ProiezioneState extends State<_Proiezione> {
  Future<(double, String)>? _tasso;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tasso ??= Servizi.of(context).archivio.interessiDeposito.tassoMigliore();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(double, String)>(
    future: _tasso,
    builder: (context, s) {
      final (tasso, nota) = s.data ?? (0.0, 'nessun conto deposito');
      final d = widget.p.dati;
      return CardProiezione(
        capitaleCent: d.liquidiCent < 0 ? 0 : d.liquidiCent,
        versamentoMensileCent: widget.p.obiettivoCent,
        tassoLordo: tasso,
        notaTasso: nota,
        titolo: 'Dove arrivi fra 1, 3, 5 e 10 anni',
      );
    },
  );
}

/// I numeri da cui parte il piano, per capire perche' cambia da un mese all'altro.
class _Calcolo extends StatelessWidget {
  const _Calcolo(this.p, {required this.manuali});
  final PianoRisparmio p;
  final bool manuali;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final d = p.dati;
    final mesiFondo = d.necessitaCent <= 0 ? null : d.liquidiCent / d.necessitaCent;
    Widget riga(String etichetta, String valore, {String? nota}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(etichetta)),
              Text(valore, style: _cifre),
            ],
          ),
          if (nota != null) Text(nota, style: testo.bodySmall),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Come è calcolato', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Il piano si ricalcola ogni giorno su tutti i conti: sale nei mesi con entrate in più '
              '(tredicesima, premi), scende nei mesi stretti e non chiede mai i soldi delle spese necessarie.',
              style: testo.bodySmall,
            ),
            const SizedBox(height: 8),
            riga(
              'Entrate del mese',
              euro(p.entrateCent),
              nota: p.extraCent > 0
                  ? 'Di solito ${euro(d.entrateAbitualiCent)}: ${euro(p.extraCent)} in più, '
                        'di cui il ${_percento(p.intensita.quotaExtra)} va da parte.'
                  : 'Arrivate e attese dalle scadenze; di solito ${euro(d.entrateAbitualiCent)}.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => apriEntrateAbituali(context, d.entrateAbitualiCent, manuali: manuali),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(
                  manuali
                      ? '${euro(d.entrateAbitualiCent)} in un mese normale: le hai scritte tu'
                      : 'Non tornano? Scrivi le entrate di un mese normale',
                ),
              ),
            ),
            riga(
              'Spese necessarie al mese',
              euro(d.necessitaCent),
              nota: 'Media degli ultimi mesi: casa, bollette, spesa, salute, trasporti e spese senza categoria.',
            ),
            riga(
              'Margine',
              euro(p.margineCent),
              nota:
                  'Entrate (senza gli extra) meno spese necessarie: il piano ne chiede fino al '
                  '${_percento(p.intensita.quotaMargine)}, almeno il ${_percento(p.intensita.tassoMinimo)} '
                  'delle entrate se il margine lo permette.',
            ),
            if (d.accantonamentiCent > 0)
              riga(
                'Spese annuali da accantonare',
                euro(d.accantonamentiCent),
                nota: 'Quota del mese per le scadenze non mensili e le spese previste.',
              ),
            riga(
              'Fondo emergenza oggi',
              euro(d.liquidiCent),
              nota: mesiFondo == null
                  ? null
                  : 'Copre ${mesiFondo.toStringAsFixed(1).replaceAll('.', ',')} mesi di spese necessarie '
                        '(obiettivo: ${p.mesiFondo} mesi${p.mesiFondo == p.intensita.mesiFondo ? '' : ', su misura per te'}).',
            ),
            riga(
              'Già messo da parte nel mese',
              euro(d.messoDaParteCent),
              nota:
                  'Trasferimenti verso conti di risparmio o investimenti, spese nella categoria '
                  'Risparmio e investimenti, versamenti agli obiettivi.',
            ),
          ],
        ),
      ),
    );
  }
}

const _tipiDa = {'corrente', 'carta_prepagata', 'contanti', 'wallet'};
const _tipiRisparmi = {'risparmio', 'salvadanaio', 'investimenti'};

/// Spostare la quota del piano dal conto di tutti i giorni a un conto di
/// risparmio: registrato qui se i due conti sono a mano, altrimenti con
/// l'importo pronto da copiare per la banca (il movimento vero arriva da solo).
Future<void> apriSpostaRisparmi(BuildContext context, int importoCent) =>
    showDialog<void>(context: context, builder: (_) => _SpostaRisparmi(importoCent));

class _SpostaRisparmi extends StatefulWidget {
  const _SpostaRisparmi(this.importoCent);
  final int importoCent;

  @override
  State<_SpostaRisparmi> createState() => _SpostaRisparmiState();
}

class _SpostaRisparmiState extends State<_SpostaRisparmi> {
  late final _importo = TextEditingController(text: formattaEuro(widget.importoCent, simbolo: '').trim());
  List<Conto>? _conti;
  Set<String> _dallaBanca = const {};
  String? _da;
  String? _a;
  String? _errore;
  bool _inCorso = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_conti == null) _carica();
  }

  Future<void> _carica() async {
    final archivio = Servizi.of(context).archivio;
    final conti = await archivio.conti().first;
    final banca = await archivio.pianoRisparmio.contiDallaBanca();
    final (da, a) = await archivio.pianoRisparmio.contiScelti();
    if (!mounted) return;
    final origini = conti.where((c) => _tipiDa.contains(c.tipo)).toList();
    final risparmi = conti.where((c) => _tipiRisparmi.contains(c.tipo)).toList();
    setState(() {
      _conti = conti;
      _dallaBanca = banca;
      _da = origini.any((c) => c.id == da) ? da : origini.firstOrNull?.id;
      _a = risparmi.any((c) => c.id == a) ? a : risparmi.firstOrNull?.id;
    });
  }

  @override
  void dispose() {
    _importo.dispose();
    super.dispose();
  }

  int? _centesimi() {
    try {
      final c = centesimiDigitati(_importo.text);
      return c > 0 ? c : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _registra() async {
    final cent = _centesimi();
    if (cent == null) {
      setState(() => _errore = 'Scrivi un importo, ad esempio 250 o 250,50');
      return;
    }
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context);
    setState(() => _inCorso = true);
    await archivio.pianoRisparmio.ricordaConti(_da!, _a!);
    await archivio.creaTrasferimento(
      daContoId: _da!,
      aContoId: _a!,
      importoCent: cent,
      data: DateTime.now(),
      descrizione: 'Piano di risparmio',
    );
    navigatore.pop();
    messaggi.showSnackBar(SnackBar(content: Text('Spostati ${euro(cent)} sui risparmi')));
  }

  Future<void> _copia() async {
    final cent = _centesimi() ?? widget.importoCent;
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context);
    if (_da != null && _a != null) {
      await Servizi.of(context).archivio.pianoRisparmio.ricordaConti(_da!, _a!);
    }
    await Clipboard.setData(ClipboardData(text: formattaEuro(cent, simbolo: '').trim()));
    navigatore.pop();
    messaggi.showSnackBar(const SnackBar(content: Text('Importo copiato: incollalo nell\'app della banca')));
  }

  @override
  Widget build(BuildContext context) {
    final conti = _conti;
    final testo = Theme.of(context).textTheme;
    if (conti == null) {
      return const AlertDialog(
        content: SizedBox(height: 80, child: Center(child: CircularProgressIndicator())),
      );
    }
    final origini = conti.where((c) => _tipiDa.contains(c.tipo)).toList();
    final risparmi = conti.where((c) => _tipiRisparmi.contains(c.tipo)).toList();
    final senzaConti = origini.isEmpty || risparmi.isEmpty;
    final banca = !senzaConti && (_dallaBanca.contains(_da) || _dallaBanca.contains(_a));
    DropdownButtonFormField<String> scelta(
      String etichetta,
      List<Conto> elenco,
      String? valore,
      ValueChanged<String?> cambia,
    ) => DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: valore,
      decoration: InputDecoration(labelText: etichetta),
      items: [
        for (final c in elenco)
          DropdownMenuItem(
            value: c.id,
            child: Text('${c.nome} · ${euro(c.saldoCent)}', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: cambia,
    );
    return AlertDialog(
      title: const Text('Sposta sui risparmi'),
      content: SizedBox(
        width: 420,
        child: senzaConti
            ? const Text(
                'Per spostare i risparmi serve un conto di risparmio tra i conti dell\'app '
                '(salvadanaio, conto deposito o investimenti). Puoi anche spostarli in banca: il piano '
                'li conta se finiscono su un conto di risparmio o nella categoria Risparmio e investimenti.',
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  scelta('Da', origini, _da, (v) => setState(() => _da = v)),
                  const SizedBox(height: 12),
                  scelta('Verso', risparmi, _a, (v) => setState(() => _a = v)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _importo,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Importo (€)', errorText: _errore),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    banca
                        ? 'Questi conti si aggiornano dalla banca: fai il trasferimento nell\'app della '
                              'banca. Appena arriva qui, il piano si aggiorna da solo.'
                        : 'Il trasferimento viene segnato tra i movimenti dei due conti.',
                    style: testo.bodySmall,
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Chiudi')),
        if (!senzaConti)
          banca
              ? FilledButton.icon(
                  onPressed: _copia,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copia l\'importo'),
                )
              : FilledButton(
                  onPressed: _inCorso || _da == null || _a == null ? null : _registra,
                  child: const Text('Registra il trasferimento'),
                ),
      ],
    );
  }
}

/// Le entrate di un mese normale scritte a mano: servono quando i mesi nell'app
/// sono pochi o diversi tra loro (lavoro nuovo, banca collegata da poco).
/// true se sono cambiate.
Future<bool> apriEntrateAbituali(BuildContext context, int attualeCent, {required bool manuali}) async {
  final archivio = Servizi.of(context).archivio;
  final scelta = await showDialog<(bool, int?)>(
    context: context,
    builder: (context) => _EntrateAbituali(attualeCent: attualeCent, manuali: manuali),
  );
  if (scelta == null) return false;
  await archivio.pianoRisparmio.scriviEntrateAbituali(scelta.$2);
  return true;
}

/// Dialogo delle entrate di un mese normale: (true, importo) o (true, null) per
/// tornare al calcolo automatico; null se annullato.
class _EntrateAbituali extends StatefulWidget {
  const _EntrateAbituali({required this.attualeCent, required this.manuali});
  final int attualeCent;
  final bool manuali;

  @override
  State<_EntrateAbituali> createState() => _EntrateAbitualiState();
}

class _EntrateAbitualiState extends State<_EntrateAbituali> {
  late final _campo = TextEditingController(text: formattaEuro(widget.attualeCent, simbolo: '').trim());
  String? _errore;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  void _salva() {
    final int cent;
    try {
      cent = centesimiDigitati(_campo.text).abs();
      if (cent == 0) throw const FormatException();
    } on FormatException {
      return setState(() => _errore = 'Importo non valido');
    }
    Navigator.pop(context, (true, cent));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Entrate di un mese normale'),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Tutto quello che entra in un mese normale sui conti dell\'app: stipendio, versamenti '
            'sul conto comune, altre entrate fisse. Senza tredicesima, premi o rimborsi.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _campo,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Importo al mese (€)', errorText: _errore),
            onSubmitted: (_) => _salva(),
          ),
          if (widget.manuali) ...[
            const SizedBox(height: 8),
            Text(
              'Le hai scritte tu: il piano non le ricalcola dai movimenti finché non scegli "Calcola tu".',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () async {
          final c = await apriLordoNetto(context);
          if (c != null && mounted) {
            setState(() {
              _campo.text = formattaEuro(c.nettoMensileCent, simbolo: '').trim();
              _errore = null;
            });
          }
        },
        child: const Text('Dal lordo'),
      ),
      if (widget.manuali)
        TextButton(onPressed: () => Navigator.pop(context, (true, null)), child: const Text('Calcola tu')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      FilledButton(onPressed: _salva, child: const Text('Salva')),
    ],
  );
}
