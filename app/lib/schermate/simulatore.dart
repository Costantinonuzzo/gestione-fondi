import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/servizi.dart';
import 'irpef.dart';
import 'mutuo.dart';
import 'piano_risparmio.dart';

const _cifre = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

String _conSegno(int cent) => cent > 0 ? '+${euro(cent)}' : euro(cent);
String _mesi(double m) => '${m.toStringAsFixed(1).replaceAll('.', ',')} mesi';

/// Arrotonda a [passo] centesimi e tiene dentro [min, max].
int _aPasso(num valore, int passo, int min, int max) =>
    ((valore / passo).round() * passo).clamp(min, max).toInt();

Future<void> apriSimulatore(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('E se…')),
      body: const SimulatoreVista(),
    ),
  ),
);

/// "E se...": un aumento, un affitto nuovo, una rata, meno desideri o una
/// spesa grande, e cosa cambierebbe nel piano di risparmio, in quello che resta
/// ogni mese, nel fondo emergenza e negli obiettivi. Non salva nulla.
class SimulatoreVista extends StatefulWidget {
  const SimulatoreVista({super.key});

  @override
  State<SimulatoreVista> createState() => _SimulatoreVistaState();
}

class _SimulatoreVistaState extends State<SimulatoreVista> {
  Future<(DatiPianoRisparmio, bool, IntensitaRisparmio, bool)>? _dati;
  int? _mesiFondo;

  // limiti dei cursori, in centesimi
  static const _entrateMax = 200000;
  static const _speseMin = -100000;
  static const _speseMax = 150000;
  static const _unaTantumMax = 2000000;

  var _entrate = 0;
  var _spese = 0;
  var _taglio = 0.0;
  var _unaTantum = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= _leggi();
  }

  Future<(DatiPianoRisparmio, bool, IntensitaRisparmio, bool)> _leggi() async {
    final piano = Servizi.of(context).archivio.pianoRisparmio;
    final (dati, sufficienti) = await piano.leggiDati();
    _mesiFondo = await piano.mesiFondo();
    return (dati, sufficienti, await piano.intensita(), await piano.entrateAbitualiScritte() != null);
  }

  Future<void> _correggiEntrate(int attualeCent, bool manuali) async {
    if (await apriEntrateAbituali(context, attualeCent, manuali: manuali) && mounted) {
      final dati = _leggi();
      setState(() {
        _dati = dati;
      });
    }
  }

  IpotesiSe get _ipotesi => IpotesiSe(
    entrateCent: _entrate,
    speseFisseCent: _spese,
    taglioDesideri: _taglio,
    unaTantumCent: _unaTantum,
  );

  void _azzera() => setState(() {
    _entrate = 0;
    _spese = 0;
    _taglio = 0;
    _unaTantum = 0;
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _dati,
      builder: (context, s) {
        final valore = s.data;
        if (valore == null) return const Center(child: CircularProgressIndicator());
        final (dati, sufficienti, intensita, manuali) = valore;
        if (!sufficienti) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Per le simulazioni servono almeno un mese intero di entrate e spese.\n'
                'Importa l\'estratto conto o collega la banca e torna qui.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final r = simulaSe(dati, _ipotesi, intensita: intensita, mesiFondo: _mesiFondo);
        final normali = r.pianoPrima.entrateCent;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Larghezza(
              massima: 760,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Esito(r),
                  _Esempi(
                    esempi: [
                      ('Aumento di 150 €', () => setState(() => _entrate = 15000)),
                      (
                        'Part-time (-30%)',
                        () => setState(() => _entrate = _aPasso(-normali * 0.3, 5000, -_entrateMax, 0)),
                      ),
                      ('Affitto +300 €', () => setState(() => _spese = 30000)),
                      ('Rata dell\'auto 250 €', () => setState(() => _spese = 25000)),
                      if (dati.desideriMediCent > 0) ('Desideri -20%', () => setState(() => _taglio = 0.2)),
                      ('Spesa di 3.000 €', () => setState(() => _unaTantum = 300000)),
                    ],
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text('Le tue ipotesi', style: Theme.of(context).textTheme.titleMedium),
                              ),
                              TextButton.icon(
                                onPressed: r.ipotesi.vuota ? null : _azzera,
                                icon: const Icon(Icons.restart_alt_rounded),
                                label: const Text('Azzera'),
                              ),
                            ],
                          ),
                          _Cursore(
                            titolo: 'Entrate al mese',
                            valore: _conSegno(_entrate),
                            nota:
                                'Oggi ${euro(normali)} in un mese normale: un aumento, un lavoro nuovo, il part-time.',
                            slider: Slider(
                              value: _entrate.toDouble(),
                              min: -_entrateMax.toDouble(),
                              max: _entrateMax.toDouble(),
                              divisions: 80,
                              label: _conSegno(_entrate),
                              onChanged: (v) => setState(() => _entrate = v.round()),
                            ),
                          ),
                          Wrap(
                            children: [
                              TextButton.icon(
                                onPressed: () => _correggiEntrate(normali, manuali),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: Text(
                                  manuali
                                      ? 'Le entrate di un mese normale le hai scritte tu: cambia'
                                      : 'Non tornano? Scrivi le entrate di un mese normale',
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () async {
                                  // un lavoro nuovo: dal lordo del contratto al netto al mese
                                  final c = await apriLordoNetto(context);
                                  if (c == null || !mounted) return;
                                  setState(() {
                                    _entrate = (c.nettoMensileCent - normali).clamp(
                                      -_entrateMax,
                                      _entrateMax,
                                    );
                                  });
                                },
                                icon: const Icon(Icons.calculate_outlined, size: 18),
                                label: const Text('Nuovo stipendio? Dal lordo al netto'),
                              ),
                            ],
                          ),
                          _Cursore(
                            titolo: 'Spese fisse al mese',
                            valore: _conSegno(_spese),
                            nota:
                                'Oggi ${euro(dati.necessitaCent)} di spese necessarie: un affitto, '
                                'una rata, un abbonamento in più (o in meno).',
                            slider: Slider(
                              value: _spese.toDouble(),
                              min: _speseMin.toDouble(),
                              max: _speseMax.toDouble(),
                              divisions: 100,
                              label: _conSegno(_spese),
                              onChanged: (v) => setState(() => _spese = v.round()),
                            ),
                          ),
                          Wrap(
                            children: [
                              TextButton.icon(
                                onPressed: () async {
                                  // un mutuo o un prestito: la rata finisce nelle spese fisse
                                  final rata = await apriSimulatoreMutuo(
                                    context,
                                    entrateMensiliCent: normali,
                                  );
                                  if (rata == null || !mounted) return;
                                  setState(() {
                                    _spese = (_spese + rata).clamp(_speseMin, _speseMax);
                                  });
                                },
                                icon: const Icon(Icons.home_work_outlined, size: 18),
                                label: const Text('Un mutuo o un prestito? Quanto costa la rata'),
                              ),
                            ],
                          ),
                          _Cursore(
                            titolo: 'Meno desideri',
                            valore: _taglio == 0 ? '0%' : '-${(_taglio * 100).round()}%',
                            nota: dati.desideriMediCent > 0
                                ? 'Di solito ${euro(dati.desideriMediCent)} al mese tra ristoranti, '
                                      'shopping e svago.'
                                : 'Nessuna spesa classificata come desiderio negli ultimi mesi.',
                            slider: Slider(
                              value: _taglio,
                              max: 0.5,
                              divisions: 10,
                              label: _taglio == 0 ? '0%' : '-${(_taglio * 100).round()}%',
                              onChanged: dati.desideriMediCent > 0
                                  ? (v) => setState(() => _taglio = v)
                                  : null,
                            ),
                          ),
                          _Cursore(
                            titolo: 'Una spesa grande, dai risparmi',
                            valore: euro(_unaTantum),
                            nota: 'Un\'auto, un trasloco, i mobili: pagata subito con i soldi da parte.',
                            slider: Slider(
                              value: _unaTantum.toDouble(),
                              max: _unaTantumMax.toDouble(),
                              divisions: 80,
                              label: euro(_unaTantum),
                              onChanged: (v) => setState(() => _unaTantum = v.round()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _PrimaDopo(r, intensita: intensita),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: Text(
                      'Calcolato su un mese normale, con le spese e i desideri medi degli ultimi mesi e '
                      'l\'intensità del tuo piano. È solo una prova: non cambia nulla nei tuoi dati.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// In alto: quanto resterebbe ogni mese e le conseguenze in una frase.
class _Esito extends StatelessWidget {
  const _Esito(this.r);
  final RisultatoSe r;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final inchiostro = colori.testoSuGradiente;
    final tenue = inchiostro.withValues(alpha: 0.8);
    final resta = r.restanoAlMese;
    final errore = Theme.of(context).colorScheme.error;
    final frasi = <(IconData, Color, String)>[
      if (r.ipotesi.vuota)
        (
          Icons.touch_app_outlined,
          inchiostro,
          'Muovi un cursore o tocca un esempio per vedere cosa cambierebbe.',
        )
      else ...[
        if (resta.dopo < 0)
          (
            Icons.error_outline,
            errore,
            'Spenderesti ${euro(-resta.dopo)} al mese più di quanto entra: '
                'andresti a intaccare i risparmi.',
          )
        else if (r.pianoInSalita)
          (
            Icons.trending_down_rounded,
            colori.ambra,
            'Il piano chiederebbe ${euro(r.pianoDopo.obiettivoCent)} al mese: per seguirlo '
                'servirebbero ${euro(r.mancaPerIlPiano)} di desideri in meno.',
          ),
        if (r.ipotesi.unaTantumCent > 0 && r.mesiFondo.dopo < 3)
          (
            Icons.shield_outlined,
            colori.ambra,
            'Dopo la spesa il fondo emergenza coprirebbe solo ${_mesi(r.mesiFondo.dopo)} di spese necessarie.',
          ),
        if (r.obiettiviInTempo.dopo < r.obiettiviInTempo.prima)
          (
            Icons.flag_outlined,
            colori.ambra,
            'Qualche obiettivo non arriverebbe in tempo: sposta la data o scegli un\'intensità più alta.',
          ),
        if (resta.dopo >= 0 && !r.pianoInSalita)
          r.inUnAnno.dopo >= 0
              ? (
                  Icons.check_circle_outline,
                  colori.positivo,
                  'Ce la fai: in un anno metteresti da parte ${euro(r.inUnAnno.dopo)}.',
                )
              : (
                  Icons.info_outline,
                  colori.ambra,
                  'Ce la fai ogni mese, ma in un anno i risparmi scenderebbero di ${euro(-r.inUnAnno.dopo)}.',
                ),
      ],
    ];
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
              Icon(Icons.alt_route_rounded, size: 18, color: inchiostro),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.ipotesi.vuota ? 'Ogni mese ti restano' : 'Ogni mese ti resterebbero',
                  style: testo.labelLarge?.copyWith(color: inchiostro),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(resta.dopo),
              style: testo.displaySmall?.copyWith(color: inchiostro, fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            r.ipotesi.vuota
                ? 'Dopo spese necessarie e desideri, in un mese normale'
                : 'Oggi ${euro(resta.prima)} · ${_conSegno(resta.dopo - resta.prima)} al mese',
            style: testo.bodyMedium?.copyWith(color: tenue),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: colori.velo, borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                for (final (i, (icona, colore, frase)) in frasi.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icona, size: 18, color: colore),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(frase, style: testo.bodyMedium?.copyWith(color: inchiostro)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Esempi extends StatelessWidget {
  const _Esempi({required this.esempi});
  final List<(String, VoidCallback)> esempi;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Prova un esempio', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (nome, scegli) in esempi) ActionChip(label: Text(nome), onPressed: scegli),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Cursore extends StatelessWidget {
  const _Cursore({required this.titolo, required this.valore, required this.nota, required this.slider});
  final String titolo;
  final String valore;
  final String nota;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(child: Text(titolo, style: testo.titleSmall)),
                Text(valore, style: testo.titleSmall?.merge(_cifre)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(nota, style: testo.bodySmall),
          ),
          slider,
        ],
      ),
    );
  }
}

/// Prima e dopo, numero per numero.
class _PrimaDopo extends StatelessWidget {
  const _PrimaDopo(this.r, {required this.intensita});
  final RisultatoSe r;
  final IntensitaRisparmio intensita;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final errore = Theme.of(context).colorScheme.error;
    final obiettivi = r.pianoPrima.dati.obiettivi.length;
    Widget riga(String etichetta, String prima, String dopo, num differenza, {String? nota}) {
      final cambia = differenza != 0;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(etichetta)),
                const SizedBox(width: 8),
                if (cambia) ...[
                  Text(prima, style: testo.bodyMedium?.merge(_cifre).copyWith(color: testo.bodySmall?.color)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: differenza > 0 ? colori.positivo : errore,
                    ),
                  ),
                ],
                Text(dopo, style: testo.bodyMedium?.merge(_cifre).copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            if (nota != null) Text(nota, style: testo.bodySmall),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Prima e dopo', style: testo.titleMedium),
            const SizedBox(height: 4),
            riga(
              'Restano ogni mese',
              euro(r.restanoAlMese.prima),
              euro(r.restanoAlMese.dopo),
              r.restanoAlMese.differenza,
              nota: 'Entrate meno spese necessarie e desideri.',
            ),
            riga(
              'Piano di risparmio al mese',
              euro(r.pianoPrima.obiettivoCent),
              euro(r.pianoDopo.obiettivoCent),
              r.pianoDopo.obiettivoCent - r.pianoPrima.obiettivoCent,
              nota: 'Quanto chiederebbe il piano, intensità ${intensita.nome.toLowerCase()}.',
            ),
            riga(
              'Risparmi in più fra un anno',
              euro(r.inUnAnno.prima),
              euro(r.inUnAnno.dopo),
              r.inUnAnno.differenza,
              nota: 'Quello che resta in 12 mesi, tolte le spese annuali e la spesa grande.',
            ),
            riga(
              'Fondo emergenza',
              _mesi(r.mesiFondo.prima),
              _mesi(r.mesiFondo.dopo),
              // arrotondato come si vede: un decimo di mese in piu' o in meno non conta
              (r.mesiFondo.dopo * 10).round() - (r.mesiFondo.prima * 10).round(),
              nota: 'Mesi di spese necessarie coperti dai soldi sui conti e nei risparmi.',
            ),
            if (obiettivi > 0)
              riga(
                'Obiettivi in tempo',
                '${r.obiettiviInTempo.prima} su $obiettivi',
                '${r.obiettiviInTempo.dopo} su $obiettivi',
                r.obiettiviInTempo.differenza,
                nota: 'Obiettivi con una data che il piano riesce a coprire.',
              ),
          ],
        ),
      ),
    );
  }
}
