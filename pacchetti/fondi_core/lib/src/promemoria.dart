/// Promemoria delle scadenze: quali avvisi mostrare e quando.
library;

import 'denaro.dart';
import 'ricorrenze.dart';

/// Preavviso usato quando la scadenza non ne indica uno (come sul server).
const preavvisoPredefinito = [7, 1];

/// Scelte proposte nell'editor delle scadenze (giorni prima).
const preavvisiComuni = [0, 1, 3, 7, 15];

String descriviPreavviso(int giorni) => switch (giorni) {
      0 => 'Il giorno stesso',
      1 => '1 giorno prima',
      _ => '$giorni giorni prima',
    };

class ScadenzaPromemoria {
  const ScadenzaPromemoria({
    required this.id,
    required this.nome,
    required this.importoCent,
    required this.frequenza,
    required this.inizio,
    this.fine,
    this.pagamenti = const [],
    this.giorniPreavviso = preavvisoPredefinito,
  });

  final String id;
  final String nome;

  /// Negativo per le spese: solo quelle hanno un promemoria.
  final int importoCent;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime? fine;

  /// Date dei pagamenti già collegati (una scadenza pagata in anticipo non avvisa).
  final List<DateTime> pagamenti;

  /// Giorni prima della scadenza in cui avvisare (0 = il giorno stesso).
  final List<int> giorniPreavviso;
}

class Promemoria {
  const Promemoria({
    required this.chiave,
    required this.quando,
    required this.scadenza,
    required this.nome,
    required this.importoCent,
    required this.giorni,
  });

  /// Unica per scadenza, data e preavviso: serve a non ripetere un avviso.
  final String chiave;

  /// Ora locale in cui mostrarlo.
  final DateTime quando;
  final DateTime scadenza;
  final String nome;

  /// Importo da pagare (positivo).
  final int importoCent;

  /// Giorni che mancano alla scadenza quando l'avviso viene mostrato.
  final int giorni;

  String get titolo => switch (giorni) {
        0 => 'Scade oggi: $nome',
        1 => 'Scade domani: $nome',
        _ => 'Tra $giorni giorni: $nome',
      };

  String get testo {
    final giorno = '${scadenza.day} ${nomeMese(scadenza.month)}';
    return giorni == 0
        ? '${formattaEuro(importoCent)} da pagare oggi, $giorno'
        : '${formattaEuro(importoCent)} da pagare il $giorno';
  }

  /// Lo stesso avviso mostrato in ritardo (es. app aperta dopo l'ora prevista):
  /// il testo dice i giorni che mancano davvero.
  Promemoria mostratoIl(DateTime oggi) => Promemoria(
        chiave: chiave,
        quando: quando,
        scadenza: scadenza,
        nome: nome,
        importoCent: importoCent,
        giorni: scadenza.difference(DateTime(oggi.year, oggi.month, oggi.day)).inDays,
      );

  /// Numero stabile (31 bit) per il sistema delle notifiche.
  int get id => idNotifica(chiave);

  @override
  String toString() => 'Promemoria($chiave, $quando, $titolo)';
}

/// Hash FNV-1a a 31 bit: stesso testo, stesso numero, su ogni dispositivo.
int idNotifica(String chiave) {
  var h = 0x811c9dc5;
  for (final c in chiave.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Promemoria da mostrare tra [dal] e [al] (inclusi), all'[ora] indicata, in ordine di tempo.
List<Promemoria> pianificaPromemoria(
  List<ScadenzaPromemoria> scadenze, {
  required DateTime dal,
  required DateTime al,
  int ora = 9,
  int massimo = 60,
}) {
  final out = <Promemoria>[];
  for (final s in scadenze) {
    if (s.importoCent >= 0) continue;
    final preavvisi = {
      for (final g in s.giorniPreavviso)
        if (g >= 0) g
    };
    if (preavvisi.isEmpty) continue;
    final massimoPreavviso = preavvisi.reduce((a, b) => a > b ? a : b);
    // come nello stato delle scadenze: un pagamento vicino copre la data
    final tolleranza = (s.frequenza.giorniPeriodo ~/ 3).clamp(1, 10);
    final pagati = [for (final p in s.pagamenti) DateTime(p.year, p.month, p.day)];
    for (final d in occorrenze(
      s.frequenza,
      s.inizio,
      dal: DateTime(dal.year, dal.month, dal.day),
      al: DateTime(al.year, al.month, al.day + massimoPreavviso),
      fine: s.fine,
    )) {
      if (pagati.any((p) => p.difference(d).inDays.abs() <= tolleranza)) continue;
      for (final g in preavvisi) {
        final quando = DateTime(d.year, d.month, d.day - g, ora);
        if (quando.isBefore(dal) || quando.isAfter(al)) continue;
        out.add(
          Promemoria(
            chiave: '${s.id}:${_iso(d)}:$g',
            quando: quando,
            scadenza: d,
            nome: s.nome,
            importoCent: -s.importoCent,
            giorni: g,
          ),
        );
      }
    }
  }
  out.sort((a, b) => a.quando.compareTo(b.quando));
  return out.length > massimo ? out.sublist(0, massimo) : out;
}
