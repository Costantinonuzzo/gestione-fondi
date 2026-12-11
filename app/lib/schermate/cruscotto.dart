import 'dart:async';

import 'package:fondi_core/fondi_core.dart' show contoSpendibile, tipiNonLiquidi, tipiRisparmio;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/conti.dart';
import '../comune/errori.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/moduli.dart';
import '../comune/sezione.dart';
import '../comune/tema.dart';
import '../configurazione.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import '../dati/sottoconti.dart' show ArchivioSottoconti;
import 'amici.dart';
import 'benvenuto.dart';
import 'contanti.dart';
import 'anno_in_breve.dart';
import 'garanzie.dart';
import 'giacenze.dart';
import 'consigli.dart';
import 'conto_deposito.dart';
import 'investimenti.dart';
import 'mutuo.dart';
import 'coppia.dart';
import 'detraibili.dart';
import 'dettaglio_categoria.dart';
import 'esporta.dart';
import 'nuovo_movimento.dart';
import 'patrimonio.dart';
import 'piano_risparmio.dart';
import 'simulatore.dart';
import 'previsione.dart';
import 'salute.dart';
import 'spendibile.dart';
import 'viaggi.dart';
import '../comune/fab.dart';

/// Saldi dei conti e totali del mese. Al primo avvio guida la creazione
/// dello spazio di coppia e dei conti.
class Cruscotto extends StatefulWidget {
  const Cruscotto({super.key});

  @override
  State<Cruscotto> createState() => _CruscottoState();
}

class _CruscottoState extends State<Cruscotto> {
  Stream<List<Spazio>>? _spazi;
  Stream<List<Conto>>? _conti;
  bool _guidaProposta = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _spazi ??= archivio.spazi();
    _conti ??= archivio.conti();
  }

  /// Al primo avvio (spazio personale senza conti) apre la guida in quattro
  /// passi, una volta sola per dispositivo.
  void _proponiGuida(List<Spazio> spazi, List<Conto> conti) {
    if (_guidaProposta || conti.isNotEmpty || !spazi.any((s) => !s.condiviso)) return;
    _guidaProposta = true;
    final archivio = Servizi.of(context).archivio;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await archivio.guidaVista() || !mounted) return;
      await apriBenvenuto(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        floatingActionButton: nascosto
            ? null
            : FloatingActionButton(
                heroTag: 'nuovo-dal-cruscotto',
                tooltip: 'Nuovo movimento',
                onPressed: () => apriNuovoMovimento(context),
                child: const Icon(Icons.add),
              ),
        appBar: AppBar(
          title: const Text('Cruscotto'),
          actions: [
            IconButton(
              tooltip: 'Esporta il resoconto (Excel o PDF)',
              onPressed: () => apriEsportazione(context),
              icon: const Icon(Icons.file_download_outlined),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: StreamBuilder<List<Spazio>>(
          stream: _spazi,
          builder: (context, s) => StreamBuilder<List<Conto>>(
            stream: _conti,
            builder: (context, c) {
              if (!s.hasData || !c.hasData) return const Center(child: CircularProgressIndicator());
              _proponiGuida(s.data!, c.data!);
              return _Contenuto(spazi: s.data!, conti: c.data!);
            },
          ),
        ),
      ),
    );
  }
}

/// Il cruscotto a moduli: in alto saldo e mese, poi quello che chiede
/// attenzione, le scorciatoie, i riquadri in evidenza, i conti e i grafici.
/// Su schermi larghi i moduli si dividono in due colonne.
class _Contenuto extends StatelessWidget {
  const _Contenuto({required this.spazi, required this.conti});
  final List<Spazio> spazi;
  final List<Conto> conti;

  @override
  Widget build(BuildContext context) {
    final condiviso = spazi.where((s) => s.condiviso).firstOrNull;
    final personale = spazi.where((s) => !s.condiviso).firstOrNull;
    final contiPersonali = conti.where((c) => !c.spazioCondiviso).toList();
    // prima il conto personale, poi (se c'e') il cointestato
    final senzaPersonale = personale != null && contiPersonali.isEmpty;
    final ciSonoConti = conti.isNotEmpty;

    final avvio = <Widget>[
      if (!Configurazione.sincronizzazioneConfigurata) const _AvvisoSincronizzazione(),
      if (senzaPersonale && !ciSonoConti)
        _Benvenuto(personale: personale)
      else if (senzaPersonale)
        _ContiPersonali(personale: personale),
      if (condiviso == null) _PrimoAvvio(dopoIlPersonale: !senzaPersonale),
    ];
    final principali = <Widget>[
      if (ciSonoConti) ...[
        const _Panoramica(),
        // su tutti i conti e col piano di risparmio: solo nella vista d'insieme
        const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroSpendibile()),
      ],
      const PuntiDiAttenzione(),
    ];
    final strumenti = <Widget>[const TitoloGruppo('Strumenti'), _Strumenti(coppia: condiviso != null)];
    final evidenza = <Widget>[
      if (ciSonoConti) ...[
        const TitoloGruppo('In evidenza'),
        const RiquadroPrevisione(),
        // calcolati su tutti i conti: solo nella vista d'insieme
        const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroIlTuoAnno()),
        const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroPianoRisparmio()),
        const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroSalute()),
      ],
      if (condiviso != null)
        const SoloInSezione(sezioni: {Sezione.tutto, Sezione.coppia}, child: RiquadroCoppia()),
      const RiquadroAmici(),
      const RiquadroGaranzie(),
    ];
    final contiEMese = <Widget>[_ElencoConti(spazi: spazi)];
    final grafici = <Widget>[
      const _RiepilogoMese(),
      if (ciSonoConti) ...[const TitoloGruppo('Patrimonio'), const RiquadroPatrimonio()],
    ];
    const scelta = SceltaSezione(padding: EdgeInsets.only(bottom: 12));

    return LayoutBuilder(
      builder: (context, vincoli) {
        if (vincoli.maxWidth >= 1000) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
            child: Larghezza(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(alignment: Alignment.centerLeft, child: scelta),
                  ...avvio,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [...principali, ...grafici],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [...strumenti, ...evidenza, const SizedBox(height: 8), ...contiEMese],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            scelta,
            ...avvio,
            ...principali,
            ...strumenti,
            ...evidenza,
            const SizedBox(height: 8),
            ...contiEMese,
            ...grafici,
          ],
        );
      },
    );
  }
}

/// Riquadro principale: saldo disponibile della sezione e mese in corso,
/// su un fondo che va dal blu pastello al viola.
class _Panoramica extends StatefulWidget {
  const _Panoramica();

  @override
  State<_Panoramica> createState() => _PanoramicaState();
}

class _PanoramicaState extends State<_Panoramica> {
  static final _formatoMese = DateFormat('MMMM', 'it_IT');
  final _ascolti = <StreamSubscription<Object?>>[];
  List<Conto>? _conti;
  TotaliMese _totali = TotaliMese(0, 0);
  final _mese = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolti.isNotEmpty) return;
    final archivio = Servizi.of(context).archivio;
    _ascolti
      ..add(archivio.contiDellaSezione().listen((c) => setState(() => _conti = c)))
      ..add(archivio.totaliMese(_mese).listen((t) => setState(() => _totali = t)));
  }

  @override
  void dispose() {
    for (final a in _ascolti) {
      unawaited(a.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conti = _conti;
    if (conti == null) return const SizedBox(height: 180);
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final inchiostro = colori.testoSuGradiente;
    // disponibile = conti di tutti i giorni; deposito e salvadanai a parte
    final liquidi = conti.where((c) => contoSpendibile(c.tipo)).toList();
    final saldo = liquidi.fold<int>(0, (t, c) => t + c.saldoCent);
    final daParte = conti
        .where((c) => tipiRisparmio.contains(c.tipo))
        .fold<int>(0, (t, c) => t + c.saldoCent);
    final mese = _formatoMese.format(_mese);
    final t = _totali;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 12),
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
              Icon(Icons.account_balance_wallet_outlined, size: 18, color: inchiostro),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Saldo disponibile', style: testo.labelLarge?.copyWith(color: inchiostro)),
              ),
              Text(
                '${liquidi.length} ${liquidi.length == 1 ? 'conto' : 'conti'}',
                style: testo.labelMedium?.copyWith(color: inchiostro.withValues(alpha: 0.75)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(saldo),
              style: testo.displaySmall?.copyWith(
                color: saldo < 0 ? schema.error : inchiostro,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (daParte != 0)
            Row(
              children: [
                Icon(Icons.savings_outlined, size: 16, color: inchiostro.withValues(alpha: 0.85)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Messi da parte ${euro(daParte)} (deposito e salvadanai)',
                    style: testo.bodyMedium?.copyWith(color: inchiostro.withValues(alpha: 0.85)),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 14),
          Text(
            '${mese[0].toUpperCase()}${mese.substring(1)} fin qui',
            style: testo.labelMedium?.copyWith(color: inchiostro.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _CifraVelo('Entrate', t.entrateCent, Icons.south_west_rounded, colori.positivo),
              ),
              const SizedBox(width: 8),
              Expanded(child: _CifraVelo('Uscite', t.usciteCent, Icons.north_east_rounded, schema.error)),
              const SizedBox(width: 8),
              Expanded(child: _CifraVelo('Risparmio', t.risparmioCent, Icons.savings_outlined, colori.viola)),
            ],
          ),
          if (t.accantonatoCent > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Di cui ${euro(t.accantonatoCent)} messi da parte (risparmi e investimenti): '
              'non contano come uscite.',
              style: testo.bodySmall?.copyWith(color: inchiostro.withValues(alpha: 0.8)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una cifra del mese su un riquadrino chiaro sopra il gradiente.
class _CifraVelo extends StatelessWidget {
  const _CifraVelo(this.etichetta, this.centesimi, this.icona, this.colore);
  final String etichetta;
  final int centesimi;
  final IconData icona;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final testo = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      decoration: BoxDecoration(color: colori.velo, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icona, size: 14, color: colore),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    etichetta,
                    style: testo.labelSmall?.copyWith(color: colori.testoSuGradiente.withValues(alpha: 0.8)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(centesimi),
              style: testo.titleSmall?.copyWith(color: colori.testoSuGradiente, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scorciatoie verso le pagine che non stanno nella barra principale.
class _Strumenti extends StatelessWidget {
  const _Strumenti({required this.coppia});
  final bool coppia;

  @override
  Widget build(BuildContext context) {
    final c = ColoriApp.of(context);
    return GrigliaScorciatoie(
      voci: [
        Scorciatoia('Patrimonio', Icons.trending_up_rounded, c.blu, () => apriPatrimonio(context)),
        Scorciatoia(
          'Salute',
          Icons.monitor_heart_outlined,
          c.menta,
          () => apriSalute(context),
          spiegazione: 'Salute finanziaria: fondo di emergenza e risparmio',
        ),
        if (coppia)
          Scorciatoia(
            'Coppia',
            Icons.balance_rounded,
            c.viola,
            () => apriCoppia(context),
            spiegazione: 'Spese di coppia: chi ha messo quanto',
          )
        else
          Scorciatoia('Consigli', Icons.lightbulb_outline, c.viola, () => apriConsigli(context)),
        Scorciatoia(
          'E se…',
          Icons.alt_route_rounded,
          c.blu,
          () => apriSimulatore(context),
          spiegazione: 'Simulatore: un aumento, un affitto, una rata o una spesa grande',
        ),
        Scorciatoia(
          'Amici',
          Icons.people_alt_outlined,
          c.pesca,
          () => apriAmici(context),
          spiegazione: 'Soldi con gli amici e rimborsi attesi',
        ),
        Scorciatoia(
          'Garanzie',
          Icons.verified_user_outlined,
          c.menta,
          () => apriGaranzie(context),
          spiegazione: 'Garanzie dei prodotti comprati',
        ),
        Scorciatoia(
          'Viaggi',
          Icons.flight_takeoff_rounded,
          c.rosa,
          () => apriViaggi(context),
          spiegazione: 'Viaggi ed eventi con budget',
        ),
        Scorciatoia(
          'Spese 730',
          Icons.receipt_long_outlined,
          c.ambra,
          () => apriDetraibili(context),
          spiegazione: 'Spese detraibili per il 730',
        ),
        Scorciatoia(
          'ISEE e bollo',
          Icons.account_balance_outlined,
          c.viola,
          () => apriGiacenze(context),
          spiegazione: 'Giacenza media, saldo al 31/12, imposta di bollo e interessi',
        ),
        Scorciatoia(
          'Esporta',
          Icons.file_download_outlined,
          c.blu,
          () => apriEsportazione(context),
          spiegazione: 'Resoconto in Excel o PDF',
        ),
      ],
    );
  }
}

class _AvvisoSincronizzazione extends StatelessWidget {
  const _AvvisoSincronizzazione();

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.tertiaryContainer,
    child: const ListTile(
      leading: Icon(Icons.sync_problem),
      title: Text('Sincronizzazione tra dispositivi non ancora attiva'),
      subtitle: Text(
        'I dati vengono salvati sul server, ma non arrivano ancora '
        'sugli altri dispositivi. Si attiva quando PowerSync è configurato.',
      ),
    ),
  );
}

/// Conto cointestato, facoltativo: crea lo spazio di coppia, oppure entra in
/// quello creato dall'altra persona con un codice di invito.
class _PrimoAvvio extends StatefulWidget {
  const _PrimoAvvio({required this.dopoIlPersonale});

  /// Il conto personale c'e' gia' (o non serve chiederlo): titolo da passo successivo.
  final bool dopoIlPersonale;

  @override
  State<_PrimoAvvio> createState() => _PrimoAvvioState();
}

class _PrimoAvvioState extends State<_PrimoAvvio> {
  final _spazio = TextEditingController(text: 'Coppia');
  final _conto = TextEditingController(text: 'Conto cointestato');
  final _codice = TextEditingController();
  bool _occupato = false;
  String? _errore;

  Future<void> _crea() async {
    final archivio = Servizi.of(context).archivio;
    setState(() => _occupato = true);
    final id = await archivio.creaSpazioCondiviso(
      _spazio.text.trim().isEmpty ? 'Coppia' : _spazio.text.trim(),
    );
    await archivio.creaConto(
      spaceId: id,
      nome: _conto.text.trim().isEmpty ? 'Conto cointestato' : _conto.text.trim(),
      tipo: 'corrente',
    );
    if (mounted) setState(() => _occupato = false);
  }

  Future<void> _entra() async {
    final sinc = Servizi.of(context).sinc;
    setState(() {
      _occupato = true;
      _errore = null;
    });
    try {
      await sinc.accettaInvito(_codice.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invito accettato: lo spazio di coppia arriva con la sincronizzazione.'),
        ),
      );
    } catch (e) {
      _errore = messaggioErrore(e);
    }
    if (mounted) setState(() => _occupato = false);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.dopoIlPersonale
                  ? 'Hai anche un conto cointestato?'
                  : 'Poi, se c\'è, il conto cointestato',
              style: testo.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Facoltativo. Una sola persona crea lo spazio di coppia con il conto cointestato '
              'e poi invita l\'altra dal Profilo. I conti personali restano visibili solo a chi li possiede.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _spazio,
                    decoration: const InputDecoration(labelText: 'Nome dello spazio'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _conto,
                    decoration: const InputDecoration(labelText: 'Nome del conto cointestato'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _occupato ? null : _crea,
              icon: const Icon(Icons.group_add_outlined),
              label: const Text('Crea spazio di coppia'),
            ),
            const Divider(height: 32),
            Text('Hai ricevuto un codice di invito?', style: testo.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codice,
                    decoration: InputDecoration(labelText: 'Codice di invito', errorText: _errore),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(onPressed: _occupato ? null : _entra, child: const Text('Entra')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// App vuota: la guida in quattro passi, o il conto da solo.
class _Benvenuto extends StatelessWidget {
  const _Benvenuto({required this.personale});
  final Spazio personale;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Benvenuto!', style: testo.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'In quattro passi: come userai l\'app (da solo o in coppia), il primo conto, come arrivano '
              'i movimenti e dove trovi le cose. Ci vogliono due minuti.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => apriBenvenuto(context),
                  icon: const Icon(Icons.play_arrow_outlined),
                  label: const Text('Inizia la guida'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(aggiungiConto(context, [personale])),
                  icon: const Icon(Icons.add),
                  label: const Text('Aggiungi un conto e basta'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ci sono gia' conti (di coppia) ma nessuno personale.
class _ContiPersonali extends StatelessWidget {
  const _ContiPersonali({required this.personale});
  final Spazio personale;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.person_outline),
      title: const Text('Aggiungi il tuo conto personale'),
      subtitle: const Text('Lo vedi solo tu. Poi porti dentro i movimenti dall\'estratto conto o a mano.'),
      trailing: FilledButton(
        onPressed: () => unawaited(aggiungiConto(context, [personale])),
        child: const Text('Aggiungi'),
      ),
    ),
  );
}

class _RiepilogoMese extends StatefulWidget {
  const _RiepilogoMese();

  @override
  State<_RiepilogoMese> createState() => _RiepilogoMeseState();
}

class _RiepilogoMeseState extends State<_RiepilogoMese> {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  DateTime _mese = DateTime(DateTime.now().year, DateTime.now().month);

  // ascoltati qui (non con StreamBuilder): questo riquadro sta in una ListView
  final _ascolti = <StreamSubscription<Object?>>[];
  StreamSubscription<Object?>? _ascoltoTotali, _ascoltoSpese;
  TotaliMese _totali = TotaliMese(0, 0);
  Map<String?, int> _spese = const {};
  List<(DateTime, TotaliMese)> _andamento = const [];
  AlberoCategorie? _albero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolti.isNotEmpty) return;
    final archivio = Servizi.of(context).archivio;
    _ascolti
      ..add(archivio.categorie().listen((a) => setState(() => _albero = a)))
      ..add(archivio.andamento().listen((a) => setState(() => _andamento = a)));
    _ascoltaMese();
  }

  void _ascoltaMese() {
    final archivio = Servizi.of(context).archivio;
    _ascoltoTotali?.cancel();
    _ascoltoSpese?.cancel();
    _ascoltoTotali = archivio.totaliMese(_mese).listen((t) => setState(() => _totali = t));
    _ascoltoSpese = archivio.spesePerCategoria(_mese).listen((s) => setState(() => _spese = s));
  }

  @override
  void dispose() {
    for (final a in [..._ascolti, _ascoltoTotali, _ascoltoSpese]) {
      a?.cancel();
    }
    super.dispose();
  }

  bool get _meseCorrente {
    final oggi = DateTime.now();
    return _mese.year == oggi.year && _mese.month == oggi.month;
  }

  void _vaiA(DateTime mese) {
    setState(() {
      _mese = DateTime(mese.year, mese.month);
      _totali = TotaliMese(0, 0);
      _spese = const {};
    });
    _ascoltaMese();
  }

  /// Spese del mese raggruppate per macro-categoria.
  List<VoceBarra> _perMacro(BuildContext context) {
    final albero = _albero;
    final somme = <String?, int>{};
    for (final e in _spese.entries) {
      final p = e.key == null || albero == null ? const <Categoria>[] : albero.percorso(e.key!);
      final macro = p.isEmpty ? null : p.first.id;
      somme[macro] = (somme[macro] ?? 0) + e.value;
    }
    return [
      for (final e in somme.entries)
        VoceBarra(
          etichetta: e.key == null ? 'Senza categoria' : albero!.perId[e.key]!.nome,
          valoreCent: e.value,
          icona: albero == null ? null : iconaCategoria(albero, e.key),
          coloreIcona: albero == null ? null : coloreCategoria(albero, e.key),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DettaglioCategoria(
                macroId: e.key,
                nome: e.key == null ? 'Senza categoria' : albero!.perId[e.key]!.nome,
                mese: _mese,
              ),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final titolo = _formatoMese.format(_mese);
    final t = _totali;
    final voci = _perMacro(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 0, 2),
          child: Row(
            children: [
              Expanded(
                child: Text('Il mese', style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: () => _vaiA(DateTime(_mese.year, _mese.month - 1)),
                icon: const Icon(Icons.chevron_left),
                tooltip: 'Mese precedente',
              ),
              Text('${titolo[0].toUpperCase()}${titolo.substring(1)}', style: testo.labelLarge),
              IconButton(
                onPressed: () => _vaiA(DateTime(_mese.year, _mese.month + 1)),
                icon: const Icon(Icons.chevron_right),
                tooltip: 'Mese successivo',
              ),
            ],
          ),
        ),
        // sul telefono il mese in corso e' gia' nel riquadro in alto: qui solo le categorie
        if (!schermoStretto(context) || !_meseCorrente)
          Row(
            children: [
              Expanded(child: Riquadro('Entrate', t.entrateCent, schema.primary)),
              const SizedBox(width: 8),
              Expanded(child: Riquadro('Uscite', t.usciteCent, schema.error)),
              const SizedBox(width: 8),
              Expanded(
                child: Riquadro(
                  'Risparmio',
                  t.risparmioCent,
                  t.risparmioCent >= 0 ? schema.primary : schema.error,
                ),
              ),
            ],
          ),
        if (t.accantonatoCent > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
            child: Text(
              'Messi da parte su risparmi e investimenti: ${euro(t.accantonatoCent)} '
              '(fuori dalle uscite, dentro il risparmio).',
              style: testo.bodySmall,
            ),
          ),
        const SizedBox(height: 4),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Spese per categoria', style: testo.titleMedium),
                const SizedBox(height: 8),
                if (voci.isEmpty) const Text('Nessuna spesa in questo mese.') else BarreOrdinate(voci: voci),
              ],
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
                Text('Entrate e uscite negli ultimi 12 mesi', style: testo.titleMedium),
                Text('Tocca un mese per vederne il dettaglio.', style: testo.bodySmall),
                const SizedBox(height: 12),
                ColonneMensili(
                  punti: [for (final (m, x) in _andamento) PuntoMese(m, x.entrateCent, x.usciteCent)],
                  onTapMese: _vaiA,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Riquadro con un'etichetta e un importo. Largo 180 se [larghezza] non e'
/// nulla (in un Wrap), altrimenti occupa lo spazio che riceve.
class Riquadro extends StatelessWidget {
  const Riquadro(this.etichetta, this.centesimi, this.colore, {super.key, this.larghezza});
  final String etichetta;
  final int centesimi;
  final Color colore;
  final double? larghezza;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final scheda = Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              etichetta,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: testo.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            // piu' piccolo quando tre riquadri stanno in una riga del telefono
            LayoutBuilder(
              builder: (context, vincoli) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  euro(centesimi),
                  style: (vincoli.maxWidth < 140 ? testo.titleMedium : testo.titleLarge)?.copyWith(
                    color: colore,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return larghezza == null ? scheda : SizedBox(width: larghezza, child: scheda);
  }
}

/// I conti della sezione scelta, con il loro totale.
class _ElencoConti extends StatefulWidget {
  const _ElencoConti({required this.spazi});
  final List<Spazio> spazi;

  @override
  State<_ElencoConti> createState() => _ElencoContiState();
}

class _ElencoContiState extends State<_ElencoConti> {
  Stream<List<Conto>>? _conti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conti ??= Servizi.of(context).archivio.contiDellaSezione();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conto>>(
    stream: _conti,
    builder: (context, s) => s.hasData ? _elenco(context, s.data!) : const SizedBox.shrink(),
  );

  Widget _elenco(BuildContext context, List<Conto> conti) {
    final spazi = widget.spazi;
    final testo = Theme.of(context).textTheme;
    final liquidi = conti.where((c) => !tipiNonLiquidi.contains(c.tipo)).toList();
    final altri = conti.where((c) => tipiNonLiquidi.contains(c.tipo)).toList();
    final spendibili = liquidi.where((c) => contoSpendibile(c.tipo)).toList();
    final daParte = liquidi.where((c) => tipiRisparmio.contains(c.tipo)).toList();
    // beni, investimenti e prestiti non sono soldi da spendere: fuori dal totale
    final totale = liquidi.fold<int>(0, (t, c) => t + c.saldoCent);
    final gruppi = [
      ('Conti condivisi', spendibili.where((c) => c.spazioCondiviso).toList()),
      ('Conti personali', spendibili.where((c) => !c.spazioCondiviso).toList()),
      ('Messi da parte · ${euro(daParte.fold<int>(0, (t, c) => t + c.saldoCent))}', daParte),
      ('Beni, investimenti e prestiti · ${euro(altri.fold<int>(0, (t, c) => t + c.saldoCent))}', altri),
    ];
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Conti', style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Text('Totale ${euro(totale)}', style: testo.titleSmall),
            ],
          ),
        ),
        for (final (titolo, elenco) in gruppi)
          if (elenco.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Text(titolo, style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
            ),
            for (final c in elenco)
              Card(
                child: ListTile(
                  onTap: () => ArchivioSottoconti.tipi.contains(c.tipo)
                      ? apriContoDeposito(context, c.id)
                      : c.tipo == 'prestito'
                      ? apriMutuo(context, c.id)
                      : c.tipo == 'investimenti'
                      ? apriInvestimenti(context, c.id)
                      : c.tipo == 'contanti'
                      ? apriContanti(context, c.id)
                      : apriConto(context, c),
                  contentPadding: const EdgeInsets.fromLTRB(14, 4, 16, 4),
                  leading: IconaModulo(
                    iconaConto(c.tipo),
                    colore: tipiNonLiquidi.contains(c.tipo)
                        ? colori.ambra
                        : (c.spazioCondiviso ? colori.viola : colori.blu),
                  ),
                  title: Text(c.nome),
                  subtitle: Text(
                    [tipiConto[c.tipo] ?? c.tipo, if (c.istituto != null) c.istituto!].join(' · '),
                  ),
                  trailing: Text(
                    euro(c.saldoCent),
                    style: testo.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ),
          ],
        const SizedBox(height: 4),
        if (spazi.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => unawaited(aggiungiConto(context, spazi)),
              icon: const Icon(Icons.add),
              label: const Text('Aggiungi conto'),
            ),
          ),
        const _Archiviati(),
      ],
    );
  }
}

/// Conti archiviati: fuori da elenchi e totali, si riprendono toccandoli.
class _Archiviati extends StatefulWidget {
  const _Archiviati();

  @override
  State<_Archiviati> createState() => _ArchiviatiState();
}

class _ArchiviatiState extends State<_Archiviati> {
  Stream<List<Conto>>? _conti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conti ??= Servizi.of(context).archivio.contiArchiviati();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conto>>(
    stream: _conti,
    builder: (context, s) {
      final conti = s.data ?? const <Conto>[];
      if (conti.isEmpty) return const SizedBox.shrink();
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('Conti archiviati (${conti.length})'),
        children: [
          for (final c in conti)
            ListTile(
              leading: Icon(iconaConto(c.tipo)),
              title: Text(c.nome),
              subtitle: Text(c.spazioCondiviso ? 'condiviso' : 'personale'),
              onTap: () => apriConto(context, c),
            ),
        ],
      );
    },
  );
}
