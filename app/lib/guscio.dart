import 'dart:async';

import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'dati/aggiornamenti.dart';
import 'dati/backup.dart';
import 'dati/backup_automatico.dart';
import 'dati/servizi.dart';
import 'dati/widget_home.dart';
import 'schermate/aggiornamento.dart';
import 'schermate/cruscotto.dart';
import 'schermate/movimenti.dart';
import 'schermate/nuovo_movimento.dart';
import 'schermate/piani.dart';
import 'schermate/profilo.dart';
import 'schermate/scadenze.dart';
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

const _sezioni = <_Sezione>[
  _Sezione('Cruscotto', Icons.dashboard_outlined, Icons.dashboard, Cruscotto()),
  _Sezione('Movimenti', Icons.receipt_long_outlined, Icons.receipt_long, Movimenti()),
  _Sezione('Scadenze', Icons.event_outlined, Icons.event, Scadenze()),
  _Sezione('Piani', Icons.savings_outlined, Icons.savings, Piani()),
  _Sezione('Profilo', Icons.account_circle_outlined, Icons.account_circle, Profilo()),
];

class _GuscioState extends State<Guscio> {
  int _indice = 0;
  AppLifecycleListener? _vita;
  Timer? _ogniMezzora;
  Timer? _primoBackup;
  AggiornaWidget? _widget;
  StreamSubscription<Uri?>? _tocchiWidget;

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
        if (servizi.aggiornamenti case final aggiornamenti?) unawaited(_proponi(aggiornamenti));
      }

      avvia();
      _vita = AppLifecycleListener(onResume: avvia);
      if (SchermoWidgetAndroid.supportato) {
        // widget sulla Home di Android: dati aggiornati e pulsante "+"
        _widget = AggiornaWidget(servizi.archivio)..avvia();
        unawaited(HomeWidget.initiallyLaunchedFromHomeWidget().then(_toccoWidget, onError: (_) {}));
        _tocchiWidget = HomeWidget.widgetClicked.listen(_toccoWidget, onError: (_) {});
      }
      // il backup automatico parte con calma, dopo la sincronizzazione dei dati
      _primoBackup = Timer(const Duration(minutes: 2), () => unawaited(faiBackup()));
      // con l'app sempre aperta (es. sul PC) la banca si rilegge da sola ogni qualche ora
      _ogniMezzora = Timer.periodic(const Duration(minutes: 30), (_) {
        if (servizi.banca case final banca?) unawaited(banca.avvia());
        unawaited(faiBackup());
      });
    }
  }

  void _toccoWidget(Uri? indirizzo) {
    if (!mounted || !eNuovoMovimento(indirizzo)) return;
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
    final largo = MediaQuery.sizeOf(context).width >= 840;
    final pagina = IndexedStack(
      index: _indice,
      children: [
        for (final (i, s) in _sezioni.indexed) _aperte.contains(i) ? s.pagina : const SizedBox.shrink(),
      ],
    );

    if (largo) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: MediaQuery.sizeOf(context).width >= 1200,
              selectedIndex: _indice,
              onDestinationSelected: _apri,
              labelType: MediaQuery.sizeOf(context).width >= 1200
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: [
                for (final s in _sezioni)
                  NavigationRailDestination(
                    icon: Icon(s.icona),
                    selectedIcon: Icon(s.iconaSelezionata),
                    label: Text(s.titolo),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: pagina),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(child: pagina),
      bottomNavigationBar: NavigationBar(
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
    );
  }
}
