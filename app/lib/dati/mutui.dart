import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Il contratto di un mutuo o prestito: quanto e' stato erogato, a che tasso,
/// per quanto, e le spese. Da qui l'app ricostruisce il piano di
/// ammortamento. Resta su questo dispositivo (tabella impostazioni).
class ImpostazioniMutuo {
  const ImpostazioniMutuo({
    required this.importoCent,
    required this.tassoAnnuo,
    required this.primaRata,
    this.mesi,
    this.rataCent,
    this.speseInizialiCent = 0,
    this.speseMensiliCent = 0,
    this.penalePercento = 0,
  });

  /// Capitale preso in prestito.
  final int importoCent;

  /// Tasso annuo nominale (TAN), in percentuale.
  final double tassoAnnuo;
  final DateTime primaRata;

  /// Durata in rate mensili; null se si conosce solo la rata.
  final int? mesi;

  /// Rata del contratto, se diversa da quella teorica o se la durata non si sa.
  final int? rataCent;

  /// Istruttoria, perizia, imposta sostitutiva: tutto quello pagato all'inizio.
  final int speseInizialiCent;

  /// Spese su ogni rata (incasso rata, assicurazione).
  final int speseMensiliCent;

  /// Penale per l'estinzione anticipata, in percentuale del capitale estinto.
  final double penalePercento;

  /// Il giorno in cui arrivano i soldi: un mese prima della prima rata (senza sforare
  /// se il mese prima e' piu' corto: prima rata il 30 marzo -> erogazione il 28 febbraio).
  DateTime get erogazione => giornoDopoMesi(primaRata, -1);

  PianoAmmortamento piano() => pianoAmmortamento(
    capitaleCent: importoCent,
    tassoAnnuo: tassoAnnuo,
    primaRata: primaRata,
    mesi: mesi,
    rataCent: rataCent,
  );

  double? taeg(PianoAmmortamento p) => taegPrestito(
    p,
    erogazione: erogazione,
    speseInizialiCent: speseInizialiCent,
    speseMensiliCent: speseMensiliCent,
  );

  String comeTesto() => jsonEncode({
    'importo': importoCent,
    'tasso': tassoAnnuo,
    'prima': _data(primaRata),
    'mesi': ?mesi,
    'rata': ?rataCent,
    if (speseInizialiCent != 0) 'spese_iniziali': speseInizialiCent,
    if (speseMensiliCent != 0) 'spese_rata': speseMensiliCent,
    if (penalePercento != 0) 'penale': penalePercento,
  });

  static ImpostazioniMutuo? daTesto(Object? testo) {
    if (testo is! String || testo.isEmpty) return null;
    try {
      final j = jsonDecode(testo);
      if (j is! Map) return null;
      final prima = DateTime.tryParse(j['prima'] as String? ?? '');
      final importo = j['importo'];
      final tasso = j['tasso'];
      if (prima == null || importo is! int || tasso is! num) return null;
      final mesi = j['mesi'];
      final rata = j['rata'];
      if (mesi is! int && rata is! int) return null;
      return ImpostazioniMutuo(
        importoCent: importo,
        tassoAnnuo: tasso.toDouble(),
        primaRata: prima,
        mesi: mesi is int ? mesi : null,
        rataCent: rata is int ? rata : null,
        speseInizialiCent: (j['spese_iniziali'] as num?)?.toInt() ?? 0,
        speseMensiliCent: (j['spese_rata'] as num?)?.toInt() ?? 0,
        penalePercento: (j['penale'] as num?)?.toDouble() ?? 0,
      );
    } on FormatException {
      return null;
    }
  }
}

/// Il quadro di un prestito per la sua pagina: il debito segnato sul conto,
/// il piano ricostruito dal contratto e il confronto fra i due.
class QuadroMutuo {
  const QuadroMutuo({
    required this.contoId,
    required this.nome,
    required this.tipo,
    required this.condiviso,
    required this.saldoCent,
    required this.oggi,
    required this.entrateMensiliCent,
    required this.depositoMigliore,
    this.impostazioni,
    this.piano,
  });

  final String contoId;
  final String nome;
  final String tipo;
  final bool condiviso;

  /// Saldo del conto: negativo quando si deve restituire.
  final int saldoCent;
  final DateTime oggi;

  /// Entrate di un mese normale, per il peso della rata (0 se non note).
  final int entrateMensiliCent;

  /// Tasso lordo e nome del miglior conto deposito con gli interessi calcolati.
  final (double, String) depositoMigliore;
  final ImpostazioniMutuo? impostazioni;
  final PianoAmmortamento? piano;

  /// Quanto si deve oggi secondo il conto (positivo).
  int get debitoCent => saldoCent < 0 ? -saldoCent : 0;

  /// Quanto si dovrebbe secondo il piano, dopo le rate scadute.
  int? get residuoTeoricoCent => piano?.residuoAl(oggi);

  /// Di quanto il conto si scosta dal piano (positivo: il conto segna piu' debito).
  int? get scostamentoCent => residuoTeoricoCent == null ? null : debitoCent - residuoTeoricoCent!;

  RigaAmmortamento? get prossimaRata => piano?.prossima(oggi);
  int get rateRimaste => piano?.dopo(oggi).length ?? 0;
  int get interessiRimastiCent => piano?.interessiDopo(oggi) ?? 0;
  double? get taeg => piano == null ? null : impostazioni!.taeg(piano!);

  /// Peso della rata sulle entrate di un mese normale, in percentuale.
  double? get pesoRata => piano == null ? null : quotaRata(piano!.rataCent, entrateMensiliCent);

  /// Effetto di versare [extraCent] oggi, confrontato col miglior deposito.
  Estinzione? estinzione(int extraCent) => piano == null
      ? null
      : estinzioneAnticipata(
          piano!,
          oggi: oggi,
          extraCent: extraCent,
          penalePercento: impostazioni!.penalePercento,
          tassoDepositoLordo: depositoMigliore.$1,
        );
}

/// Mutui e prestiti: i contratti dei conti "prestito" e il loro quadro.
class ArchivioMutui {
  ArchivioMutui(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;
  final Archivio archivio;
  final DateTime Function() oggi;

  static String _chiave(String contoId) => 'mutuo:$contoId';

  Future<ImpostazioniMutuo?> impostazioni(String contoId) async => ImpostazioniMutuo.daTesto(
    (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
      _chiave(contoId),
    ]))?['valore'],
  );

  Future<void> salva(String contoId, ImpostazioniMutuo? i) async {
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave(contoId)]);
      if (i != null) {
        await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
          _chiave(contoId),
          i.comeTesto(),
        ]);
      }
    });
  }

  Stream<QuadroMutuo?> osservaQuadro(String contoId) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'impostazioni', 'spaces'})
      .asyncMap((_) => quadro(contoId));

  Future<QuadroMutuo?> quadro(String contoId) async {
    final conto = (await archivio.conti().first).where((c) => c.id == contoId).firstOrNull;
    if (conto == null) return null;
    final imp = await impostazioni(contoId);
    final (dati, _) = await archivio.pianoRisparmio.leggiDati();
    return QuadroMutuo(
      contoId: contoId,
      nome: conto.nome,
      tipo: conto.tipo,
      condiviso: conto.spazioCondiviso,
      saldoCent: conto.saldoCent,
      oggi: oggi(),
      entrateMensiliCent: dati.entrateAbitualiCent,
      depositoMigliore: await archivio.interessiDeposito.tassoMigliore(),
      impostazioni: imp,
      piano: imp?.piano(),
    );
  }
}
