/// Letture dei contatori (luce, gas, acqua) e consumi tra una lettura e l'altra.
library;

/// Unita' ammesse dal database.
const unitaContatore = ['kWh', 'Smc', 'm3'];

/// Unita' del contatore per la voce della scadenza (es. "utenze.gas").
String unitaPerVoce(String? chiaveVoce) => switch (chiaveVoce) {
      'utenze.gas' => 'Smc',
      'utenze.acqua' => 'm3',
      _ => 'kWh',
    };

/// "m³" invece di "m3" nei testi.
String nomeUnita(String unita) => unita == 'm3' ? 'm³' : unita;

class LetturaContatore {
  const LetturaContatore({
    required this.id,
    required this.data,
    required this.lettura,
    required this.unita,
    this.costoUnitarioMillesimi,
  });

  final String id;
  final DateTime data;

  /// Il numero sul contatore.
  final double lettura;
  final String unita;

  /// Prezzo per unita' scritto in bolletta, in millesimi di euro (0,287 euro = 287).
  final int? costoUnitarioMillesimi;
}

/// Consumo tra due letture.
class PeriodoConsumo {
  const PeriodoConsumo({required this.da, required this.a, required this.consumo});
  final DateTime da;
  final DateTime a;
  final double consumo;

  int get giorni {
    final g = DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(da.year, da.month, da.day)).inDays;
    return g < 1 ? 1 : g;
  }

  double get alGiorno => consumo / giorni;
}

class AnalisiConsumi {
  const AnalisiConsumi({
    required this.unita,
    required this.letture,
    required this.periodi,
    this.alGiorno,
    this.variazione,
    this.variazioneSuAnnoPrima = false,
    this.costoUnitarioMillesimi,
    this.costoDaBollette = false,
    this.cambiContatore = 0,
  });

  final String unita;

  /// Dalla piu' recente.
  final List<LetturaContatore> letture;

  /// Dal piu' vecchio.
  final List<PeriodoConsumo> periodi;

  /// Consumo medio al giorno nell'ultimo anno di letture.
  final double? alGiorno;

  /// Ultimo periodo rispetto allo stesso periodo dell'anno prima
  /// (o, se manca, alla media dei periodi precedenti): 0,1 = +10%.
  final double? variazione;

  /// True se [variazione] e' rispetto allo stesso periodo dell'anno prima.
  final bool variazioneSuAnnoPrima;

  /// Prezzo per unita': quello scritto nell'ultima lettura, oppure stimato
  /// dalle bollette pagate nell'ultimo anno ([costoDaBollette]).
  final int? costoUnitarioMillesimi;
  final bool costoDaBollette;

  /// Letture piu' basse della precedente (contatore sostituito): saltate.
  final int cambiContatore;

  double? get stimaAnnua => alGiorno == null ? null : alGiorno! * 365;

  int? get costoAnnuoCent {
    final s = stimaAnnua, c = costoUnitarioMillesimi;
    return s == null || c == null ? null : (s * c / 10).round();
  }

  /// Consumo di ogni mese (chiave: primo giorno del mese), dividendo ogni
  /// periodo in parti uguali per giorno.
  Map<DateTime, double> perMese() {
    final out = <DateTime, double>{};
    for (final p in periodi) {
      final quota = p.alGiorno;
      var giorno = DateTime.utc(p.da.year, p.da.month, p.da.day);
      final fine = DateTime.utc(p.a.year, p.a.month, p.a.day);
      while (giorno.isBefore(fine)) {
        final mese = DateTime(giorno.year, giorno.month);
        final inizioDopo = DateTime.utc(giorno.year, giorno.month + 1);
        final fino = inizioDopo.isBefore(fine) ? inizioDopo : fine;
        final giorni = fino.difference(giorno).inDays;
        out.update(mese, (v) => v + quota * giorni, ifAbsent: () => quota * giorni);
        giorno = fino;
      }
    }
    return out;
  }
}

/// Consumo nel tratto [da, a) dei periodi, in proporzione ai giorni coperti.
double? _consumoTra(List<PeriodoConsumo> periodi, DateTime da, DateTime a) {
  var consumo = 0.0, giorni = 0;
  for (final p in periodi) {
    final inizio = p.da.isAfter(da) ? p.da : da;
    final fine = p.a.isBefore(a) ? p.a : a;
    final g = fine.difference(inizio).inDays;
    if (g <= 0) continue;
    consumo += p.alGiorno * g;
    giorni += g;
  }
  final attesi = a.difference(da).inDays;
  // serve almeno l'80% del tratto coperto da letture
  return attesi <= 0 || giorni < attesi * 0.8 ? null : consumo * attesi / giorni;
}

/// [pagamenti]: date e importi (positivi) delle bollette pagate.
AnalisiConsumi analizzaConsumi(
  List<LetturaContatore> letture, {
  required String unita,
  List<(DateTime, int)> pagamenti = const [],
  DateTime? oggi,
}) {
  final ordinate = [for (final l in letture) l]..sort((a, b) => a.data.compareTo(b.data));
  final periodi = <PeriodoConsumo>[];
  var cambi = 0;
  for (var i = 1; i < ordinate.length; i++) {
    final prima = ordinate[i - 1], dopo = ordinate[i];
    if (!dopo.data.isAfter(prima.data)) continue;
    final consumo = dopo.lettura - prima.lettura;
    if (consumo < 0) {
      cambi++;
      continue;
    }
    periodi.add(PeriodoConsumo(da: prima.data, a: dopo.data, consumo: consumo));
  }

  double? alGiorno;
  double? variazione;
  var suAnnoPrima = false;
  int? costo;
  var daBollette = false;
  if (periodi.isNotEmpty) {
    final fine = periodi.last.a;
    final unAnnoPrima = DateTime(fine.year - 1, fine.month, fine.day);
    var consumo = 0.0, giorni = 0;
    for (final p in periodi.reversed) {
      if (!p.a.isAfter(unAnnoPrima)) break;
      consumo += p.consumo;
      giorni += p.giorni;
    }
    alGiorno = consumo / giorni;

    final ultimo = periodi.last;
    final annoPrima = _consumoTra(
      periodi,
      DateTime(ultimo.da.year - 1, ultimo.da.month, ultimo.da.day),
      DateTime(ultimo.a.year - 1, ultimo.a.month, ultimo.a.day),
    );
    if (annoPrima != null && annoPrima > 0) {
      variazione = ultimo.consumo / annoPrima - 1;
      suAnnoPrima = true;
    } else if (periodi.length >= 2) {
      final precedenti = periodi.sublist(0, periodi.length - 1);
      final media = precedenti.fold<double>(0, (t, p) => t + p.consumo) /
          precedenti.fold<int>(0, (t, p) => t + p.giorni);
      if (media > 0) variazione = ultimo.alGiorno / media - 1;
    }

    costo = ordinate.reversed.map((l) => l.costoUnitarioMillesimi).whereType<int>().firstOrNull;
    if (costo == null && giorni >= 180) {
      // bollette pagate in un tratto lungo quanto le letture, spostato di un
      // mese in avanti (la bolletta arriva dopo il consumo)
      const ritardo = Duration(days: 30);
      final limite = oggi ?? DateTime.now();
      var fineBollette = fine.add(ritardo);
      if (fineBollette.isAfter(limite)) fineBollette = limite;
      final inizioBollette = fineBollette.subtract(Duration(days: giorni));
      final consumato =
          _consumoTra(periodi, inizioBollette.subtract(ritardo), fineBollette.subtract(ritardo));
      final pagato = pagamenti
          .where((p) => p.$1.isAfter(inizioBollette) && !p.$1.isAfter(fineBollette))
          .fold<int>(0, (t, p) => t + p.$2);
      if (consumato != null && consumato > 0 && pagato > 0) {
        costo = (pagato * 10 / consumato).round();
        daBollette = true;
      }
    }
  }

  return AnalisiConsumi(
    unita: unita,
    letture: ordinate.reversed.toList(),
    periodi: periodi,
    alGiorno: alGiorno,
    variazione: variazione,
    variazioneSuAnnoPrima: suAnnoPrima,
    costoUnitarioMillesimi: costo,
    costoDaBollette: daBollette,
    cambiContatore: cambi,
  );
}
