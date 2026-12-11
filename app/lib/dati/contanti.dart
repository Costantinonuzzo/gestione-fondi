import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Un movimento del conto contanti, per l'elenco nella sua pagina.
class MovimentoContanti {
  const MovimentoContanti({
    required this.id,
    required this.data,
    required this.descrizione,
    required this.importoCent,
    required this.tipo,
    this.girocontoId,
  });
  final String id;
  final DateTime data;
  final String descrizione;
  final int importoCent;
  final String tipo;

  /// C'e' se dall'altra parte c'e' un altro conto (prelievo o versamento).
  final String? girocontoId;

  bool get giroconto => tipo == 'giroconto';

  /// Soldi arrivati da un proprio conto (prelievo al bancomat o in filiale).
  bool get prelievo => giroconto && girocontoId != null && importoCent > 0;

  /// Soldi versati su un proprio conto.
  bool get versamento => giroconto && girocontoId != null && importoCent < 0;

  /// Com'e' fatto il movimento, in una parola.
  String get natura => switch (tipo) {
    'entrata' => 'Entrata',
    'rimborso' => 'Rimborso',
    'uscita' => 'Uscita',
    _ =>
      prelievo
          ? 'Prelievo dal conto'
          : versamento
          ? 'Versamento sul conto'
          : 'Trasferimento',
  };
}

/// Il conto contanti con quello che serve alla sua pagina: saldo, com'e'
/// andato il mese, i prestiti in contanti ancora aperti e gli ultimi movimenti.
class QuadroContanti {
  const QuadroContanti({
    required this.contoId,
    required this.nome,
    required this.spaceId,
    required this.condiviso,
    required this.saldoCent,
    required this.entrateMeseCent,
    required this.prelieviMeseCent,
    required this.usciteMeseCent,
    required this.prestiti,
    required this.altriPrestiti,
    required this.movimenti,
    required this.altriConti,
  });
  final String contoId;
  final String nome;
  final String spaceId;
  final bool condiviso;

  /// Quanto c'e' nel portafoglio oggi.
  final int saldoCent;

  /// Entrate in contanti del mese (senza i prelievi dai propri conti).
  final int entrateMeseCent;

  /// Prelievi dai propri conti nel mese.
  final int prelieviMeseCent;

  /// Spese in contanti del mese (positivo).
  final int usciteMeseCent;

  /// Prestiti in contanti ancora aperti (dati o ricevuti), dal piu' recente.
  final List<Prestito> prestiti;

  /// Altri prestiti aperti con amici (non in contanti) che potrebbero tornare in contanti.
  final List<Prestito> altriPrestiti;

  /// Ultimi movimenti del conto, dal piu' recente.
  final List<MovimentoContanti> movimenti;

  /// Conti da cui si puo' prelevare.
  final List<Conto> altriConti;

  /// Contanti dati in prestito che devono ancora tornare.
  int get prestatiCent => prestiti.where((p) => p.tiDeve).fold(0, (t, p) => t + p.restanteCent);

  /// Contanti ricevuti in prestito ancora da restituire (positivo).
  int get ricevutiCent => prestiti.where((p) => !p.tiDeve).fold(0, (t, p) => t - p.restanteCent);
}

/// I contanti: quanto ce n'e', prelievi, prestiti dati o ricevuti a mano e
/// restituzioni. Un prestito esce dal portafoglio come trasferimento (non e' una
/// spesa) e finisce in "Amici e rimborsi"; il reso lo rimette dentro e chiude la voce.
class ArchivioContanti {
  ArchivioContanti(this.archivio, {DateTime Function()? oggi}) : _oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() _oggi;

  static const descrizionePrelievo = 'Prelievo';
  static const descrizioneConteggio = descrizioneConteggioContanti;
  static const ultimiMovimenti = 15;

  DateTime get _giornoOggi {
    final o = _oggi();
    return DateTime(o.year, o.month, o.day);
  }

  Stream<QuadroContanti?> osservaQuadro(String contoId) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'friend_loans', 'spaces'})
      .asyncMap((_) => quadro(contoId));

  Future<QuadroContanti?> quadro(String contoId) async {
    final conti = await archivio.conti().first;
    final conto = conti.where((c) => c.id == contoId).firstOrNull;
    if (conto == null) return null;
    final oggi = _giornoOggi;
    final mese = await archivio.db.getAll(
      "SELECT tipo, importo_cent, giroconto_id FROM transactions WHERE account_id = ? AND deleted_at IS NULL "
      "AND stato = 'registrato' AND data >= ? AND data <= ?",
      [contoId, _data(DateTime(oggi.year, oggi.month)), _data(oggi)],
    );
    var entrate = 0;
    var prelievi = 0;
    var uscite = 0;
    for (final x in mese) {
      final importo = x['importo_cent'] as int;
      switch (x['tipo'] as String) {
        case 'entrata' || 'rimborso' when importo > 0:
          entrate += importo;
        case 'uscita' when importo < 0:
          uscite -= importo;
        case 'giroconto' when importo > 0 && x['giroconto_id'] != null:
          prelievi += importo;
      }
    }
    final ultimi = await archivio.db.getAll(
      "SELECT id, data, COALESCE(descrizione, '') AS descrizione, importo_cent, tipo, giroconto_id "
      "FROM transactions WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato' "
      'ORDER BY data DESC, created_at DESC LIMIT ?',
      [contoId, ultimiMovimenti],
    );
    final inContanti = (await archivio.amici.delConto(contoId)).where((p) => p.aperto).toList();
    final idInContanti = {for (final p in inContanti) p.id};
    final altri = (await archivio.amici.elenco())
        .where((p) => p.aperto && !p.rimborso && !idInContanti.contains(p.id))
        .toList();
    return QuadroContanti(
      contoId: conto.id,
      nome: conto.nome,
      spaceId: conto.spaceId,
      condiviso: conto.spazioCondiviso,
      saldoCent: conto.saldoCent,
      entrateMeseCent: entrate,
      prelieviMeseCent: prelievi,
      usciteMeseCent: uscite,
      prestiti: inContanti,
      altriPrestiti: altri,
      movimenti: [
        for (final x in ultimi)
          if (DateTime.tryParse(x['data'] as String? ?? '') case final DateTime d)
            MovimentoContanti(
              id: x['id'] as String,
              data: d,
              descrizione: x['descrizione'] as String,
              importoCent: x['importo_cent'] as int,
              tipo: x['tipo'] as String,
              girocontoId: x['giroconto_id'] as String?,
            ),
      ],
      altriConti: [
        for (final c in conti)
          if (c.id != contoId && !tipiNonLiquidi.contains(c.tipo)) c,
      ],
    );
  }

  /// Prelievo: dal conto [daContoId] ai contanti, come trasferimento.
  Future<String> prelievo({
    required String contoId,
    required String daContoId,
    required int importoCent,
    required DateTime data,
  }) => archivio.creaTrasferimento(
    daContoId: daContoId,
    aContoId: contoId,
    importoCent: importoCent,
    data: data,
    descrizione: descrizionePrelievo,
  );

  /// Contanti dati a [persona] ([prestato] true) o ricevuti da lei in prestito.
  /// Escono (o entrano) dal portafoglio e la voce compare in "Amici e rimborsi".
  /// Restituisce l'id del prestito.
  Future<String> prestito({
    required String contoId,
    required String persona,
    required int importoCent,
    required bool prestato,
    required DateTime data,
    String? descrizione,
    DateTime? promemoria,
  }) async {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final nome = persona.trim();
    if (nome.isEmpty) throw ArgumentError('Persona mancante');
    final conto = (await archivio.conti().first).where((c) => c.id == contoId).firstOrNull;
    if (conto == null) throw StateError('Conto non trovato');
    final movimento = await archivio.creaGirocontoSemplice(
      accountId: contoId,
      importoCent: prestato ? -importoCent : importoCent,
      data: data,
      descrizione: prestato ? 'Prestito a $nome' : 'Prestito da $nome',
      note: descrizione,
    );
    return archivio.amici.aggiungi(
      spaceId: conto.spaceId,
      persona: nome,
      importoCent: prestato ? importoCent : -importoCent,
      data: data,
      descrizione: descrizione,
      transactionId: movimento,
      promemoria: promemoria,
    );
  }

  /// Sono tornati in contanti [cent] (tutto quello che manca se null) del
  /// prestito [p]: entrano (o escono, se devi tu) dal portafoglio e la voce
  /// in "Amici e rimborsi" si aggiorna.
  Future<void> reso({required String contoId, required Prestito p, int? cent, DateTime? data}) async {
    final manca = p.restanteCent.abs();
    if (manca == 0) return;
    final tornati = (cent ?? manca).clamp(0, manca);
    if (tornati == 0) throw ArgumentError('Importo non valido');
    final giorno = data ?? _giornoOggi;
    final nome = p.persona.trim();
    await archivio.creaGirocontoSemplice(
      accountId: contoId,
      importoCent: p.tiDeve ? tornati : -tornati,
      data: giorno,
      descrizione: p.tiDeve ? 'Restituzione da $nome' : 'Restituito a $nome',
      note: p.descrizione,
    );
    await archivio.amici.restituito(p, cent: tornati, il: giorno);
  }

  /// Ho contato i contanti: il saldo diventa [saldoCent] e la differenza e' una
  /// correzione (non una spesa ne' un'entrata). Null se era gia' giusto.
  Future<String?> conteggio({required String contoId, required int saldoCent, DateTime? data}) =>
      archivio.aggiornaValore(
        contoId,
        valoreCent: saldoCent,
        data: data ?? _giornoOggi,
        descrizione: descrizioneConteggio,
      );
}
