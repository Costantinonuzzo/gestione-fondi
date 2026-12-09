import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/piano_risparmio.dart';
import '../dati/servizi.dart';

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
          colore: p.raggiunto ? colori.positivo : colori.viola,
          titolo: p.obiettivoCent <= 0
              ? 'Piano di risparmio: questo mese non c\'è margine'
              : 'Piano di risparmio: ${euro(p.obiettivoCent)} da mettere da parte',
          sottotitolo: p.raggiunto
              ? 'Fatto: questo mese hai già messo da parte ${euro(messo)}'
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
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Per il piano servono almeno un mese intero di entrate e spese.\n'
                'Importa l\'estratto conto o collega la banca e torna qui.',
                textAlign: TextAlign.center,
              ),
            ),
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
                children: [_Obiettivo(p), _Intensita(piani), _Quote(p), _DaSpendere(p), _Calcolo(p)],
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
            _Barra(p.avanzamento, p.raggiunto ? colori.positivo : colori.viola, sfondo: colori.velo),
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
                        Text(i.nome),
                        Text(euro(piani.perIntensita[i]!.obiettivoCent), style: testo.labelSmall),
                      ],
                    ),
                  ),
              ],
              selected: {piani.scelta},
              onSelectionChanged: (s) => Servizi.of(context).archivio.pianoRisparmio.scegliIntensita(s.first),
            ),
            const SizedBox(height: 10),
            Text(piani.scelta.descrizione, style: testo.bodySmall),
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
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    (IconData, Color, String) aspetto(QuotaPiano q) => switch (q.tipo) {
      TipoQuota.speseAnnuali => (
        Icons.event_repeat,
        colori.pesca,
        'Bollo, assicurazioni, tasse e spese previste: quando arrivano i soldi ci sono già.',
      ),
      TipoQuota.fondoBase => (
        Icons.shield_outlined,
        colori.blu,
        'Prima di tutto 3 mesi di spese necessarie da parte, per gli imprevisti.',
      ),
      TipoQuota.obiettivo => (
        Icons.flag_outlined,
        colori.viola,
        q.incompleta
            ? 'Per arrivare in tempo servirebbero ${euro(q.richiestoCent!)} al mese.'
            : 'La quota del mese per arrivare in tempo.',
      ),
      TipoQuota.fondoCompleto => (
        Icons.verified_user_outlined,
        colori.blu,
        'Il fondo completo per stare tranquilli anche con un lungo imprevisto.',
      ),
      TipoQuota.libero => (
        Icons.trending_up,
        colori.menta,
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
              if (aspetto(q) case (final icona, final colore, final spiegazione))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconaModulo(icona, colore: colore, dimensione: 36),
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

/// I numeri da cui parte il piano, per capire perche' cambia da un mese all'altro.
class _Calcolo extends StatelessWidget {
  const _Calcolo(this.p);
  final PianoRisparmio p;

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
                        '(obiettivo: ${p.intensita.mesiFondo} mesi).',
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
