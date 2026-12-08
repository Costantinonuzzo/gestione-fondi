/// Quanto mettere da parte ogni mese per le spese che non arrivano ogni mese
/// (bollo, assicurazione, TARI: ogni 3 mesi o piu') e per le spese previste
/// una volta sola (vacanza, regali, tagliando), cosi' quando arrivano i soldi
/// ci sono gia'.
library;

import 'ricorrenze.dart';

/// Le spese con un periodo da questo numero di giorni in su si preparano
/// mettendo da parte un po' ogni mese (trimestrali, semestrali, annuali...).
const minimoGiorniAccantonamento = 80;

/// Una scadenza in uscita come serve al calcolo.
class SpesaDaAccantonare {
  const SpesaDaAccantonare({
    required this.id,
    required this.nome,
    required this.importoCent,
    required this.frequenza,
    required this.inizio,
    this.fine,
    this.prossima,
    this.creata,
  });

  final String id;
  final String nome;

  /// Importo della spesa, positivo.
  final int importoCent;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime? fine;

  /// Prossima data da pagare (anche una passata non ancora pagata).
  final DateTime? prossima;

  /// Quando e' stata inserita: per una spesa una tantum l'accantonamento parte da li'.
  final DateTime? creata;

  bool get unaTantum => eUnaTantum(inizio, fine);
}

class VoceAccantonamento {
  const VoceAccantonamento({
    required this.spesa,
    required this.prossima,
    required this.quotaMensileCent,
    required this.daAvereCent,
    required this.mesiMancanti,
  });

  final SpesaDaAccantonare spesa;

  /// Quando arriva la spesa.
  final DateTime prossima;

  /// Da mettere da parte ogni mese.
  final int quotaMensileCent;

  /// Quanto dovrebbe gia' esserci da parte oggi, se si e' messa la quota ogni mese.
  final int daAvereCent;

  /// Mesi che mancano alla spesa (almeno 1).
  final int mesiMancanti;

  /// Parte gia' coperta, da 0 a 1.
  double get quota => spesa.importoCent == 0 ? 1 : daAvereCent / spesa.importoCent;
}

class Accantonamenti {
  const Accantonamenti(this.voci);

  /// Ordinate per data.
  final List<VoceAccantonamento> voci;

  bool get vuoto => voci.isEmpty;

  /// Da mettere da parte ogni mese, in tutto.
  int get mensileCent => voci.fold(0, (t, v) => t + v.quotaMensileCent);

  /// Quanto dovrebbe esserci da parte oggi, in tutto.
  int get daAvereCent => voci.fold(0, (t, v) => t + v.daAvereCent);

  /// Quanto manca rispetto a [saldoCent] (es. il conto risparmi); 0 se basta.
  int mancanteCent(int saldoCent) => daAvereCent > saldoCent ? daAvereCent - saldoCent : 0;
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

/// Mesi di calendario da [da] ad [a], contando un mese iniziato; almeno 1.
int _mesi(DateTime da, DateTime a) {
  final m = (a.year - da.year) * 12 + a.month - da.month + (a.day > da.day ? 1 : 0);
  return m < 1 ? 1 : m;
}

/// Accantonamenti per le spese [spese] alla data [oggi]. Le spese ricorrenti
/// piu' frequenti di [minimoGiorniAccantonamento] giorni, quelle gia' passate e
/// le entrate non contano.
Accantonamenti calcolaAccantonamenti(Iterable<SpesaDaAccantonare> spese, {required DateTime oggi}) {
  final o = _giorno(oggi);
  final voci = <VoceAccantonamento>[];
  for (final s in spese) {
    if (s.importoCent <= 0) continue;
    if (s.unaTantum) {
      final quando = _giorno(s.prossima ?? s.inizio);
      if (quando.isBefore(o)) continue;
      var dal = _giorno(s.creata ?? o);
      if (dal.isAfter(o)) dal = o;
      if (!dal.isBefore(quando)) dal = o;
      final totale = quando.difference(dal).inDays;
      final passati = o.difference(dal).inDays;
      final daAvere = totale <= 0 ? 0 : (s.importoCent * passati / totale).round();
      final mesiTotali = _mesi(dal, quando);
      final mancanti = _mesi(o, quando);
      // chi parte in ritardo deve recuperare: la quota guarda ai mesi che restano
      final restante = s.importoCent - daAvere;
      final quotaPiano = (s.importoCent / mesiTotali).round();
      final quotaRecupero = (restante / mancanti).round();
      voci.add(
        VoceAccantonamento(
          spesa: s,
          prossima: quando,
          quotaMensileCent: quotaRecupero > quotaPiano ? quotaRecupero : quotaPiano,
          daAvereCent: daAvere,
          mesiMancanti: mancanti,
        ),
      );
      continue;
    }
    final periodo = s.frequenza.giorniPeriodo;
    if (periodo < minimoGiorniAccantonamento) continue;
    final quando =
        s.prossima == null ? prossimaData(s.frequenza, s.inizio, o, fine: s.fine) : _giorno(s.prossima!);
    if (quando == null) continue;
    // la scadenza prima di questa: da li' si comincia a mettere da parte
    final precedenti = occorrenze(
      s.frequenza,
      s.inizio,
      dal: quando.subtract(Duration(days: periodo * 2)),
      al: quando.subtract(const Duration(days: 1)),
      fine: s.fine,
    ).toList();
    final dal = precedenti.isEmpty ? quando.subtract(Duration(days: periodo)) : precedenti.last;
    final totale = quando.difference(dal).inDays;
    var frazione = totale <= 0 ? 1.0 : o.difference(dal).inDays / totale;
    if (frazione < 0) frazione = 0;
    if (frazione > 1) frazione = 1;
    voci.add(
      VoceAccantonamento(
        spesa: s,
        prossima: quando,
        quotaMensileCent: mensileEquivalenteCent(s.importoCent, s.frequenza),
        daAvereCent: (s.importoCent * frazione).round(),
        mesiMancanti: _mesi(o, quando),
      ),
    );
  }
  voci.sort((a, b) {
    final c = a.prossima.compareTo(b.prossima);
    return c != 0 ? c : a.spesa.nome.compareTo(b.spesa.nome);
  });
  return Accantonamenti(voci);
}
