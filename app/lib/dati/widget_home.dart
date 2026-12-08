import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:home_widget/home_widget.dart';

import 'archivio.dart';
import 'scadenze.dart';
import 'registro.dart';

/// Cosa mostra il widget della schermata Home di Android: saldo dei conti,
/// spesa del mese e prossima scadenza. I testi si preparano qui, il widget
/// nativo li mostra e basta.
class DatiWidget {
  const DatiWidget({
    required this.saldo,
    required this.speso,
    required this.scadenza,
    required this.aggiornato,
    this.nascosto = false,
  });

  final String saldo;
  final String speso;
  final String scadenza;
  final String aggiornato;

  /// Con il blocco dell'app attivo gli importi non compaiono sulla Home.
  final bool nascosto;

  Map<String, String> comeMappa() => {
    'saldo': saldo,
    'speso': speso,
    'scadenza': scadenza,
    'aggiornato': aggiornato,
  };
}

String _giorno(DateTime d) => '${d.day} ${nomeMese(d.month).substring(0, 3).toLowerCase()}';

String _ora(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Prepara i testi del widget. Conta tutti i conti visibili (personali e di
/// coppia) tranne beni, investimenti e prestiti.
Future<DatiWidget> datiWidget(Archivio archivio, {DateTime? adesso}) async {
  final ora = adesso ?? DateTime.now();
  final bloccata =
      await archivio.db.getOptional("SELECT 1 FROM impostazioni WHERE id = 'blocco_pin'") != null;
  final aggiornato = 'Aggiornato alle ${_ora(ora)}';
  if (bloccata) {
    return DatiWidget(
      saldo: '•••',
      speso: 'Importi nascosti: l\'app è protetta con il PIN',
      scadenza: '',
      aggiornato: aggiornato,
      nascosto: true,
    );
  }

  final conti = await archivio.conti().first;
  final saldo = conti.where((c) => !tipiNonLiquidi.contains(c.tipo)).fold<int>(0, (s, c) => s + c.saldoCent);

  String g(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final mese = await archivio.db.get(
    '''
    SELECT COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') THEN -t.importo_cent ELSE 0 END), 0) AS uscite
    FROM transactions t
    WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
    ''',
    [g(DateTime(ora.year, ora.month)), g(DateTime(ora.year, ora.month + 1))],
  );
  final speso = mese['uscite'] as int;

  final oggi = DateTime(ora.year, ora.month, ora.day);
  final scadenze = await archivio.scadenze.scadenze().first;
  Scadenza? prossima;
  for (final s in scadenze) {
    final p = s.stato.prossima;
    if (s.entrata || p == null || p.isBefore(oggi)) continue;
    prossima = s;
    break;
  }
  final p = prossima?.stato.prossima;
  return DatiWidget(
    saldo: formattaEuro(saldo),
    speso: 'Speso a ${nomeMese(ora.month).toLowerCase()}: ${formattaEuro(speso)}',
    scadenza: prossima == null || p == null
        ? 'Nessuna scadenza in arrivo'
        : 'Prossima: ${prossima.nome} ${formattaEuro(-prossima.importoCent)} · '
              '${p == oggi ? 'oggi' : (p == oggi.add(const Duration(days: 1)) ? 'domani' : _giorno(p))}',
    aggiornato: aggiornato,
  );
}

/// Dove finiscono i dati del widget (sostituibile nei test).
abstract interface class SchermoWidget {
  Future<void> mostra(DatiWidget dati);
}

/// Il widget vero di Android (classe nativa WidgetSaldo).
class SchermoWidgetAndroid implements SchermoWidget {
  const SchermoWidgetAndroid();

  static bool get supportato => !kIsWeb && Platform.isAndroid;

  @override
  Future<void> mostra(DatiWidget dati) async {
    for (final e in dati.comeMappa().entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: 'it.gestionefondi.gestione_fondi.WidgetSaldo');
  }
}

/// Tiene aggiornato il widget mentre l'app e' aperta: dopo ogni modifica a
/// movimenti, conti o scadenze (al massimo ogni qualche secondo).
class AggiornaWidget {
  AggiornaWidget(this.archivio, {SchermoWidget? schermo, this.attesa = const Duration(seconds: 5)})
    : schermo = schermo ?? const SchermoWidgetAndroid();

  final Archivio archivio;
  final SchermoWidget schermo;
  final Duration attesa;
  StreamSubscription<void>? _modifiche;

  /// Aggiorna subito e poi a ogni modifica.
  void avvia() {
    _modifiche ??= archivio.db
        .onChange(const ['transactions', 'accounts', 'recurrences', 'impostazioni'], throttle: attesa)
        .listen((_) => unawaited(aggiorna()));
  }

  Future<void> aggiorna() async {
    try {
      await schermo.mostra(await datiWidget(archivio));
    } catch (e) {
      Registro.avviso('Widget della Home non aggiornato', e);
    }
  }

  Future<void> ferma() async {
    await _modifiche?.cancel();
    _modifiche = null;
  }
}

/// Indirizzo del pulsante "+" del widget: apre l'inserimento di una spesa.
bool eNuovoMovimento(Uri? indirizzo) => indirizzo?.host == 'nuovo';
