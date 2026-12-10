import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'scadenze.dart';

/// Acquisti a rate (Klarna, Scalapay, PayPal in 3 rate...): quelli riconosciuti
/// nei movimenti e quelli salvati come scadenze di tipo "rata" con una fine.
class ArchivioRate {
  ArchivioRate(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  ArchivioScadenze get _scadenze => archivio.scadenze;

  /// Piani riconosciuti nei movimenti degli ultimi 13 mesi e non ancora salvati.
  Future<List<PianoRateProposto>> proposte() async =>
      rilevaRate(await _scadenze.movimentiStorici(), oggi: oggi());

  /// Gli acquisti a rate salvati, anche finiti.
  Future<List<PianoRate>> piani() async {
    final adesso = oggi();
    return [
      for (final s in await _scadenze.elenco())
        if (s.tipo == 'rata' && s.fine != null && !s.unaTantum && !s.entrata)
          PianoRate(
            id: s.id,
            nome: s.nome,
            rataCent: -s.importoCent,
            frequenza: s.frequenza,
            inizio: s.inizio,
            fine: s.fine!,
            pagamenti: s.pagamenti,
            oggi: adesso,
          ),
    ];
  }

  Future<RateInCorso> inCorso() async => rateInCorso(await piani());

  Stream<RateInCorso> osservaInCorso() => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'recurrences', 'transactions'})
      .asyncMap((_) => inCorso());

  /// Il giorno della prima rata, se [data] e' la rata numero [numero].
  static DateTime inizioDa(DateTime data, Frequenza base, int numero) {
    final g = DateTime(data.year, data.month, data.day);
    final indietro = (numero - 1) * base.intervallo;
    switch (base.unita) {
      case UnitaFrequenza.settimana:
        return DateTime(g.year, g.month, g.day - 7 * indietro);
      case UnitaFrequenza.mese:
        final mese = DateTime(g.year, g.month - indietro);
        final ultimo = DateTime(mese.year, mese.month + 1, 0).day;
        return DateTime(mese.year, mese.month, g.day > ultimo ? ultimo : g.day);
      case UnitaFrequenza.anno:
        return DateTime(g.year - indietro, g.month, g.day);
    }
  }

  /// Salva un piano proposto come scadenza e collega le rate gia' pagate.
  Future<String> salvaProposta(PianoRateProposto p) => _salva(
    spaceId: p.spaceId,
    nome: p.fornitore.nome,
    rataCent: p.rataCent,
    frequenza: p.frequenza,
    inizio: p.inizio,
    totale: p.totaleRate,
    accountId: p.accountId,
    categoryId: p.categoryId,
    testo: p.testo,
    movimenti: p.movimenti,
  );

  /// Un acquisto a rate segnato a mano da un movimento: questo pagamento e' la
  /// rata [numero] (1 = la prima) di [totale].
  Future<String> creaDaMovimento(VoceMovimento m, {required int totale, int numero = 1}) {
    final f = fornitoreRate(m.descrizione);
    final base = f?.frequenza ?? Frequenza.mensile;
    final inizio = inizioDa(m.data, base, numero);
    return _salva(
      spaceId: m.spaceId,
      nome: f?.nome ?? m.descrizione,
      rataCent: -m.importoCent,
      frequenza: frequenzaRate(base, inizio),
      inizio: inizio,
      totale: totale,
      accountId: m.accountId,
      categoryId: m.categoryId,
      testo: normalizzaTesto(m.descrizione),
      movimenti: [m.id],
    );
  }

  Future<String> _salva({
    required String spaceId,
    required String nome,
    required int rataCent,
    required Frequenza frequenza,
    required DateTime inizio,
    required int totale,
    required String accountId,
    required String? categoryId,
    required String testo,
    required List<String> movimenti,
  }) async {
    final fine = dataRata(frequenza, inizio, totale);
    var categoria = categoryId;
    if (categoria == null) {
      // la voce "Acquisti a rate" del catalogo, se c'e' tra le categorie
      final id = idCategoria('spesa.finanza.debiti.finanziamento_a_rate');
      if (await archivio.db.getOptional('SELECT id FROM categories WHERE id = ?', [id]) != null) {
        categoria = id;
      }
    }
    final (id, _) = await _scadenze.salva(
      spaceId: spaceId,
      tipo: 'rata',
      nome: '$nome · $totale rate',
      importoCent: -rataCent,
      importoStimato: false,
      frequenza: frequenza,
      inizio: inizio,
      fine: fine,
      accountId: accountId,
      categoryId: categoria,
      testo: testo,
      note:
          'Acquisto a rate: $totale rate da ${formattaEuro(rataCent)}, ${formattaEuro(rataCent * totale)} in tutto. '
          'Ultima rata il ${fine.day}/${fine.month}/${fine.year}.',
      movimentiDaCollegare: movimenti,
    );
    return id;
  }
}
