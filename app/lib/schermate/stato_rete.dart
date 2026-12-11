import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' show SyncStatus;

import '../comune/errori.dart' show erroreDiRete;
import '../dati/servizi.dart';
import 'profilo.dart' show apriAvanzate;

/// Una riga sottile sopra la barra (telefono) o in cima alla pagina (PC) che
/// compare solo quando c'e' qualcosa da sapere sulla sincronizzazione: offline
/// con modifiche in attesa, un problema vero, una modifica rifiutata dal
/// server. Si chiude con la X e ricompare solo se la situazione cambia.
/// Finche' nessuno ha chiesto il collegamento (accesso, test) non dice niente.
class StrisciaStato extends StatefulWidget {
  const StrisciaStato({super.key, this.attesaOffline = const Duration(seconds: 20)});

  /// Quanto restare scollegati prima di dirlo: la rete che va e viene per un
  /// attimo non merita una riga.
  final Duration attesaOffline;

  @override
  State<StrisciaStato> createState() => _StrisciaStatoState();
}

enum _Genere { offline, problema, rifiuto }

class _StrisciaStatoState extends State<StrisciaStato> {
  Servizi? _servizi;
  StreamSubscription<SyncStatus>? _stati;
  StreamSubscription<int>? _attesa;
  SyncStatus? _stato;
  int _inAttesa = 0;
  bool _offlineDaUnPo = false;
  Timer? _timer;

  /// La riga chiusa dall'utente: non si ripropone finche' il genere non cambia.
  _Genere? _chiusa;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_servizi != null) return;
    final servizi = Servizi.of(context);
    _servizi = servizi;
    final db = servizi.archivio.db;
    _stato = db.currentStatus;
    _programma();
    _stati = db.statusStream.listen((s) {
      _stato = s;
      if (s.connected && _chiusa == _Genere.offline) _chiusa = null;
      _programma();
      if (mounted) setState(() {});
    });
    _attesa = servizi.sinc.osservaModificheInAttesa().listen((n) {
      if (mounted) setState(() => _inAttesa = n);
    });
    servizi.sinc.collegamentoRichiesto.addListener(_cambiato);
    servizi.sinc.ultimoRifiuto.addListener(_nuovoRifiuto);
  }

  void _cambiato() {
    if (mounted) setState(() {});
  }

  void _nuovoRifiuto() {
    if (_chiusa == _Genere.rifiuto) _chiusa = null;
    _cambiato();
  }

  /// Scollegati: tra [StrisciaStato.attesaOffline] lo si dice; ricollegati: subito zitti.
  void _programma() {
    _timer?.cancel();
    if (_stato?.connected ?? false) {
      _offlineDaUnPo = false;
      return;
    }
    _timer = Timer(widget.attesaOffline, () {
      if (mounted) setState(() => _offlineDaUnPo = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_stati?.cancel());
    unawaited(_attesa?.cancel());
    _servizi?.sinc.collegamentoRichiesto.removeListener(_cambiato);
    _servizi?.sinc.ultimoRifiuto.removeListener(_nuovoRifiuto);
    super.dispose();
  }

  (_Genere, IconData, String)? _cosaDire() {
    final sinc = _servizi?.sinc;
    final s = _stato;
    if (sinc == null || s == null || !sinc.collegamentoRichiesto.value) return null;
    if (sinc.ultimoRifiuto.value != null) {
      return (_Genere.rifiuto, Icons.error_outline, 'Una modifica è stata rifiutata dal server');
    }
    final errore = s.anyError;
    if (errore != null && !erroreDiRete(errore)) {
      return (_Genere.problema, Icons.sync_problem, 'Problema di sincronizzazione: nuovo tentativo in corso');
    }
    if (!s.connected && _offlineDaUnPo && _inAttesa > 0) {
      return (_Genere.offline, Icons.cloud_off_outlined, testoStrisciaOffline(_inAttesa));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cosa = _cosaDire();
    if (cosa == null || cosa.$1 == _chiusa) return const SizedBox.shrink();
    final (genere, icona, testo) = cosa;
    final schema = Theme.of(context).colorScheme;
    final grave = genere != _Genere.offline;
    final colore = grave ? schema.onErrorContainer : schema.onSurfaceVariant;
    return Material(
      color: grave ? schema.errorContainer : schema.surfaceContainerHighest,
      child: Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
          child: Row(
            children: [
              Icon(icona, size: 18, color: colore),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  testo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colore),
                ),
              ),
              if (grave)
                TextButton(
                  onPressed: () => apriAvanzate(context),
                  style: TextButton.styleFrom(foregroundColor: colore, visualDensity: VisualDensity.compact),
                  child: const Text('Dettagli'),
                ),
              IconButton(
                tooltip: 'Chiudi',
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _chiusa = genere),
                icon: Icon(Icons.close, color: colore),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Sei offline: 3 modifiche in attesa, partono appena torna la rete".
String testoStrisciaOffline(int n) => n == 1
    ? 'Sei offline: 1 modifica in attesa, parte appena torna la rete'
    : 'Sei offline: $n modifiche in attesa, partono appena torna la rete';
