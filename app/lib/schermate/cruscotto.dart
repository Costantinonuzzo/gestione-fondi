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
        // l'esportazione sta tra gli strumenti: in alto solo la scelta della sezione
        appBar: AppBar(title: const Text('Cruscotto'), actions: const [SceltaSezioneCompatta(), SizedBox(width: 8)]),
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
    // le voci in evidenza in un solo riquadro, una riga ciascuna
    final evidenza = <Widget>[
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
    ];
    final contiEMese = <Widget>[_ElencoConti(spazi: spazi)];
    final grafici = <Widget>[
      const _RiepilogoMese(),
      if (ciSonoConti) ...[const TitoloGruppo('Patrimonio'), const RiquadroPatrimonio()],
    ];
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
