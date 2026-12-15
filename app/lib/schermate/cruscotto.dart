import 'dart:async';

import 'package:fondi_core/fondi_core.dart' show contoSpendibile, tipiNonLiquidi, tipiRisparmio;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/blocchi.dart';
import '../comune/categorie.dart';
import '../comune/conti.dart';
import '../comune/errori.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/intestazione.dart';
import '../comune/moduli.dart';
import '../comune/sezione.dart';
import '../comune/tema.dart';
import '../configurazione.dart';
import '../dati/archivio.dart';
import '../dati/cruscotto.dart';
import '../dati/servizi.dart';
import '../dati/sottoconti.dart' show ArchivioSottoconti;
import 'aggiungi.dart';
import 'amici.dart';
import 'benvenuto.dart';
import 'contanti.dart';
import 'anno_in_breve.dart';
import 'garanzie.dart';
import 'consigli.dart';
import 'conto_deposito.dart';
import 'investimenti.dart';
import 'mutuo.dart';
import 'coppia.dart';
import 'dettaglio_categoria.dart';
import 'patrimonio.dart';
import 'personalizza_cruscotto.dart';
import 'piani.dart';
import 'scadenze.dart';
import 'strumenti.dart';
import 'piano_risparmio.dart';
import 'previsione.dart';
import 'salute.dart';
import 'spendibile.dart';
import '../comune/fab.dart';

part 'cruscotto/panoramica.dart';
part 'cruscotto/primo_avvio.dart';
part 'cruscotto/mese_e_conti.dart';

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
  Stream<DisposizioneCruscotto>? _disposizione;
  bool _guidaProposta = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _spazi ??= archivio.spazi();
    _conti ??= archivio.conti();
    _disposizione ??= archivio.cruscotto.disposizione();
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
                tooltip: 'Aggiungi',
                onPressed: () => apriAggiungi(context),
                child: const Icon(Icons.add),
              ),
        // l'esportazione sta tra gli strumenti: in alto la sezione e il menu
        appBar: AppBar(
          title: const Text('Cruscotto'),
          actions: [
            AzioniPagina(
              prima: const [SceltaSezioneCompatta()],
              altre: [
                AzionePagina(
                  'Personalizza il cruscotto',
                  Icons.tune_rounded,
                  () => apriPersonalizzaCruscotto(context),
                ),
              ],
            ),
          ],
        ),
        body: StreamBuilder<List<Spazio>>(
          stream: _spazi,
          builder: (context, s) => StreamBuilder<List<Conto>>(
            stream: _conti,
            builder: (context, c) => StreamBuilder<DisposizioneCruscotto>(
              stream: _disposizione,
              builder: (context, d) {
                if (!s.hasData || !c.hasData || !d.hasData) return const Center(child: CircularProgressIndicator());
                _proponiGuida(s.data!, c.data!);
                return _Contenuto(spazi: s.data!, conti: c.data!, disposizione: d.data!);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Il cruscotto a moduli: in cima l'avvio (finche' serve), poi i moduli
/// scelti in Personalizza il cruscotto, nell'ordine scelto. Su schermi
/// larghi i moduli grandi (saldo, il mese, grafici) stanno a sinistra e gli
/// altri a destra, sempre nell'ordine scelto.
class _Contenuto extends StatelessWidget {
  const _Contenuto({required this.spazi, required this.conti, required this.disposizione});
  final List<Spazio> spazi;
  final List<Conto> conti;
  final DisposizioneCruscotto disposizione;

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

    List<Widget> modulo(ModuloCruscotto m) => switch (m) {
      ModuloCruscotto.saldo => [
        if (ciSonoConti) ...[
          const _Panoramica(),
          // su tutti i conti e col piano di risparmio: solo nella vista d'insieme
          const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroSpendibile()),
        ],
      ],
      ModuloCruscotto.attenzione => const [PuntiDiAttenzione()],
      ModuloCruscotto.strumenti => [
        const TitoloGruppo('Strumenti'),
        StrumentiPreferiti(coppia: condiviso != null),
      ],
      ModuloCruscotto.scadenze => [if (ciSonoConti) const ProssimeScadenze()],
      // le voci in evidenza in un solo riquadro, una riga ciascuna
      ModuloCruscotto.evidenza => [
        if (ciSonoConti) ...[
          const TitoloGruppo('In evidenza'),
          ElencoRaggruppato(
            children: [
              const RiquadroPrevisione(),
              // calcolati su tutti i conti: solo nella vista d'insieme
              const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroIlTuoAnno()),
              const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroPianoRisparmio()),
              const SoloInSezione(sezioni: {Sezione.tutto}, child: RiquadroSalute()),
              if (condiviso != null)
                const SoloInSezione(sezioni: {Sezione.tutto, Sezione.coppia}, child: RiquadroCoppia()),
              const RiquadroAmici(),
              const RiquadroGaranzie(),
            ],
          ),
        ] else ...[
          if (condiviso != null)
            const SoloInSezione(sezioni: {Sezione.tutto, Sezione.coppia}, child: RiquadroCoppia()),
          const RiquadroAmici(),
          const RiquadroGaranzie(),
        ],
      ],
      ModuloCruscotto.conti => [const SizedBox(height: 8), _ElencoConti(spazi: spazi)],
      ModuloCruscotto.mese => const [_RiepilogoMese()],
      ModuloCruscotto.budget => [if (ciSonoConti) const RiquadroBudget()],
      ModuloCruscotto.obiettivi => [if (ciSonoConti) const RiquadroObiettivi()],
      ModuloCruscotto.patrimonio => [
        if (ciSonoConti) ...[const TitoloGruppo('Patrimonio'), const RiquadroPatrimonio()],
      ],
    };

    final visibili = disposizione.visibili;
    final personalizza = Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Center(
        child: TextButton.icon(
          onPressed: () => apriPersonalizzaCruscotto(context),
          icon: const Icon(Icons.tune_rounded),
          label: const Text('Personalizza il cruscotto'),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, vincoli) {
        if (vincoli.maxWidth >= 1000) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
            child: Larghezza(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...avvio,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final m in visibili)
                              if (m.grande) ...modulo(m),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final m in visibili)
                              if (!m.grande) ...modulo(m),
                          ],
                        ),
                      ),
                    ],
                  ),
                  personalizza,
                ],
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            ...avvio,
            for (final m in visibili) ...modulo(m),
            personalizza,
          ],
        );
      },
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
