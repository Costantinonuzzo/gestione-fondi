import 'dart:async';

import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'comune/pubblicita.dart';

import 'dati/aggiornamenti.dart';
import 'dati/backup.dart';
import 'dati/backup_automatico.dart';
import 'dati/scontrini.dart';
import 'dati/segnalazioni.dart';
import 'dati/servizi.dart';
import 'dati/widget_home.dart';
import 'schermate/aggiornamento.dart';
import 'schermate/analisi.dart';
import 'schermate/cruscotto.dart';
import 'schermate/movimenti.dart';
import 'schermate/nuovo_movimento.dart';
import 'schermate/piani.dart';
import 'schermate/profilo.dart';
import 'schermate/stato_rete.dart';
import 'dati/registro.dart';

/// Struttura principale: barra laterale su PC e tablet, barra in basso su telefono.
class Guscio extends StatefulWidget {
  const Guscio({super.key});

  @override
  State<Guscio> createState() => _GuscioState();
}

class _Sezione {
  const _Sezione(this.titolo, this.icona, this.iconaSelezionata, this.pagina);
  final String titolo;
  final IconData icona;
  final IconData iconaSelezionata;
  final Widget pagina;
}

/// Le cinque aree: prima quello che serve ogni giorno, in fondo account e
/// impostazioni (con le cose tecniche in Profilo > Avanzate).
const _sezioni = <_Sezione>[
  _Sezione('Cruscotto', Icons.space_dashboard_outlined, Icons.space_dashboard, Cruscotto()),
  _Sezione('Movimenti', Icons.receipt_long_outlined, Icons.receipt_long, Movimenti()),
  // scadenze, budget, obiettivi, accantonamenti e viaggi
  _Sezione('Pianifica', Icons.event_note_outlined, Icons.event_note, Piani()),
  _Sezione('Analisi', Icons.insights_outlined, Icons.insights, Analisi()),
  _Sezione('Profilo', Icons.account_circle_outlined, Icons.account_circle, Profilo()),
];

/// Le aree con il banner pubblicitario in fondo (solo Android, vedi
/// dati/pubblicita.dart): mai nei moduli di inserimento ne' nei dialoghi.
const _conPubblicita = {0, 1};

class _GuscioState extends State<Guscio> {
  int _indice = 0;
  AppLifecycleListener? _vita;
  Timer? _ogniMezzora;
  Timer? _primoBackup;
  AggiornaWidget? _widget;
  StreamSubscription<bool>? _tocchiWidget;
  ArchivioScontrini? _scontrini;
  ArchivioSegnalazioni? _segnalazioni;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // movimenti dalla banca: all'apertura e quando l'app torna in primo piano
    // (al massimo ogni qualche ora, lo decide il sincronizzatore)
    // e scontrini rimasti da inviare
    final servizi = Servizi.maybeOf(context);
    if (servizi != null && _vita == null) {
      final backup = BackupAutomatico.supportato
          ? BackupAutomatico(ArchivioBackup(servizi.archivio, scontrini: servizi.scontrini))
          : null;
      Future<void> faiBackup() async {
        try {
          await backup?.forse();
        } catch (e) {
          Registro.errore('Backup automatico non riuscito', e);
        }
      }

      void avvia() {
        if (servizi.banca case final banca?) unawaited(banca.avvia());
        if (servizi.scontrini case final scontrini?) unawaited(scontrini.invia());
        if (servizi.segnalazioni case final segnalazioni?) unawaited(segnalazioni.spedisci());
        if (servizi.aggiornamenti case final aggiornamenti?) unawaited(_proponi(aggiornamenti));
      }

      avvia();
      // scontrini rimasti in coda: si reinviano appena la rete torna
      _scontrini = servizi.scontrini?..riprovaQuandoTornaLaRete(servizi.archivio.db.statusStream);
      _segnalazioni = servizi.segnalazioni?..riprovaQuandoTornaLaRete(servizi.archivio.db.statusStream);
      _vita = AppLifecycleListener(onResume: avvia);
      if (SchermoWidgetAndroid.supportato) {
        // widget sulla Home di Android: dati aggiornati e pulsante "+"
        _widget = AggiornaWidget(servizi.archivio)..avvia();
        // l'avvio dal widget arriva una volta sola per esecuzione, poi i tocchi
        _tocchiWidget = HomeWidget.launches<bool>(
          (indirizzo) => eNuovoMovimento(indirizzo) ? true : null,
        ).listen((_) => _toccoWidget(), onError: (_) {});
      }
      // il backup automatico parte con calma, dopo la sincronizzazione dei dati
      _primoBackup = Timer(const Duration(minutes: 2), () => unawaited(faiBackup()));
      // con l'app sempre aperta (es. sul PC) la banca si rilegge da sola ogni qualche ora
      _ogniMezzora = Timer.periodic(const Duration(minutes: 30), (_) {
        if (servizi.banca case final banca?) unawaited(banca.avvia());
        if (servizi.scontrini case final scontrini?) unawaited(scontrini.invia());
        unawaited(faiBackup());
      });
    }
  }

  void _toccoWidget() {
    if (!mounted) return;
    unawaited(apriNuovoMovimento(context));
  }

  bool _proponendo = false;

  /// Versione nuova: chiede se aggiornare (una domanda alla volta).
  Future<void> _proponi(ControlloAggiornamenti controllo) async {
    if (_proponendo) return;
    _proponendo = true;
    try {
      await proponiAggiornamento(context, controllo);
    } catch (e) {
      Registro.errore('Controllo degli aggiornamenti non riuscito', e);
    } finally {
      _proponendo = false;
    }
  }

  @override
  void dispose() {
    _vita?.dispose();
    _ogniMezzora?.cancel();
    _primoBackup?.cancel();
    unawaited(_widget?.ferma());
    unawaited(_tocchiWidget?.cancel());
    unawaited(_scontrini?.chiudi());
    unawaited(_segnalazioni?.chiudi());
    super.dispose();
  }

  /// Sezioni già aperte: le altre si costruiscono solo alla prima visita,
  /// così all'avvio non partono le letture di tutte le schermate insieme.
  final _aperte = <int>{0};

  void _apri(int i) => setState(() {
    _indice = i;
    _aperte.add(i);
  });

  @override
  Widget build(BuildContext context) {
    final larghezza = MediaQuery.sizeOf(context).width;
    final largo = larghezza >= 840;
    final schema = Theme.of(context).colorScheme;
    final bordo = BorderSide(color: schema.outlineVariant.withValues(alpha: 0.6));
    final pagina = IndexedStack(
      index: _indice,
      children: [
        for (final (i, s) in _sezioni.indexed) _aperte.contains(i) ? s.pagina : const SizedBox.shrink(),
      ],
    );

    if (largo) {
      final esteso = larghezza >= 1200;
      return Scaffold(
        body: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(border: Border(right: bordo)),
              child: NavigationRail(
                extended: esteso,
                minExtendedWidth: 232,
                selectedIndex: _indice,
                onDestinationSelected: _apri,
                labelType: esteso ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 20),
                  child: _Marchio(esteso: esteso),
                ),
                destinations: [
                  for (final s in _sezioni)
                    NavigationRailDestination(
                      icon: Icon(s.icona),
                      selectedIcon: Icon(s.iconaSelezionata),
                      label: Text(s.titolo),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  const StrisciaStato(),
                  Expanded(child: pagina),
                  if (_conPubblicita.contains(_indice)) const BannerPubblicita(),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: pagina),
            const StrisciaStato(),
            if (_conPubblicita.contains(_indice)) const BannerPubblicita(),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: bordo)),
        child: Theme(
          data: _temaBarra(context, compatta: larghezza < 400),
          child: NavigationBar(
            selectedIndex: _indice,
            onDestinationSelected: _apri,
            destinations: [
              for (final s in _sezioni)
                NavigationDestination(
                  icon: Icon(s.icona),
                  selectedIcon: Icon(s.iconaSelezionata),
                  label: s.titolo,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sui telefoni stretti le etichette della barra in basso sono un po' piu'
/// piccole, cosi' "Movimenti" sta su una riga anche in grassetto.
ThemeData _temaBarra(BuildContext context, {required bool compatta}) {
  final tema = Theme.of(context);
  if (!compatta) return tema;
  final base = tema.navigationBarTheme;
  return tema.copyWith(
    navigationBarTheme: base.copyWith(
      labelTextStyle: WidgetStateProperty.resolveWith(
        (stati) => base.labelTextStyle?.resolve(stati)?.copyWith(fontSize: 11, letterSpacing: 0),
      ),
    ),
  );
}

/// Logo dell'app in cima alla barra laterale: quadratino blu-viola e nome.
class _Marchio extends StatelessWidget {
  const _Marchio({required this.esteso});
  final bool esteso;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final logo = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [schema.primary, schema.secondary],
        ),
      ),
      child: Icon(Icons.account_balance_wallet_rounded, color: schema.onPrimary, size: 24),
    );
    if (!esteso) return logo;
    return SizedBox(
      width: 200,
      child: Row(
        children: [
          logo,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Gestione Fondi',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  'I soldi di casa, in ordine',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
