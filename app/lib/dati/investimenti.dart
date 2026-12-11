import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

const _uuid = Uuid();

/// Il quadro di un conto titoli per la sua pagina: il valore segnato sul
/// conto, le posizioni e il peso sul patrimonio.
class QuadroInvestimenti {
  const QuadroInvestimenti({
    required this.contoId,
    required this.nome,
    required this.condiviso,
    required this.saldoCent,
    required this.portafoglio,
    required this.patrimonioCent,
    required this.oggi,
  });

  final String contoId;
  final String nome;
  final bool condiviso;

  /// Valore segnato sul conto (quello che entra nel patrimonio).
  final int saldoCent;
  final Portafoglio portafoglio;

  /// Patrimonio netto di oggi di tutti i conti visibili, per il peso.
  final int patrimonioCent;
  final DateTime oggi;

  /// Valore di oggi: le posizioni se ci sono, altrimenti quello scritto sul conto.
  int get valoreCent => portafoglio.vuoto ? saldoCent : portafoglio.valoreCent;

  /// Di quanto il conto si scosta dalle posizioni (positivo: le posizioni
  /// valgono di piu'); null senza posizioni.
  int? get scostamentoCent => portafoglio.vuoto ? null : portafoglio.valoreCent - saldoCent;

  double? get pesoSulPatrimonio => portafoglio.pesoSulPatrimonio(patrimonioCent);
}

/// Investimenti: le posizioni dei conti "investimenti" (conto titoli), salvate
/// su questo dispositivo (tabella impostazioni). Quando cambiano, il valore
/// del conto viene allineato cosi' il patrimonio le segue.
class ArchivioInvestimenti {
  ArchivioInvestimenti(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;
  final Archivio archivio;
  final DateTime Function() oggi;

  static String _chiave(String contoId) => 'investimenti:$contoId';

  /// Descrizione del giroconto che allinea il conto alle posizioni.
  static const descrizioneAllineamento = descrizioneAggiornamentoPrezzi;

  Future<List<Posizione>> posizioni(String contoId) async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
      _chiave(contoId),
    ]);
    final testo = r?['valore'];
    if (testo is! String || testo.isEmpty) return const [];
    try {
      return Portafoglio.daJson(jsonDecode(testo));
    } on FormatException {
      return const [];
    }
  }

  /// Salva le posizioni e, se ce ne sono, porta il valore del conto a quello
  /// del portafoglio (un giroconto senza controparte, come "Aggiorna valore").
  /// Con [allinea] falso il conto resta com'e'.
  Future<void> salva(String contoId, List<Posizione> posizioni, {bool allinea = true}) async {
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave(contoId)]);
      if (posizioni.isNotEmpty) {
        await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
          _chiave(contoId),
          jsonEncode(Portafoglio(posizioni, oggi: oggi()).comeJson()),
        ]);
      }
    });
    if (allinea && posizioni.isNotEmpty) await allineaConto(contoId, posizioni);
  }

  /// Porta il valore del conto a quello delle posizioni. Se il conto e' nato
  /// dopo oggi (saldo di partenza nel futuro) non fa niente.
  Future<void> allineaConto(String contoId, List<Posizione> posizioni) async {
    final adesso = oggi();
    try {
      await archivio.aggiornaValore(
        contoId,
        valoreCent: Portafoglio(posizioni, oggi: adesso).valoreCent,
        data: DateTime(adesso.year, adesso.month, adesso.day),
        descrizione: descrizioneAllineamento,
      );
    } on ArgumentError {
      // la data di oggi e' prima del saldo di partenza: si allinea un altro giorno
    }
  }

  /// Aggiunge o sostituisce [p] (stesso id) e salva.
  Future<void> salvaPosizione(String contoId, Posizione p) async {
    final attuali = await posizioni(contoId);
    await salva(contoId, [
      for (final a in attuali)
        if (a.id != p.id) a,
      p,
    ]);
  }

  Future<void> eliminaPosizione(String contoId, String id) async {
    final attuali = await posizioni(contoId);
    await salva(contoId, [
      for (final a in attuali)
        if (a.id != id) a,
    ]);
  }

  /// Nuovi prezzi per piu' posizioni insieme (id -> prezzo in centesimi), datati oggi.
  Future<void> aggiornaPrezzi(String contoId, Map<String, int> prezzi) async {
    final attuali = await posizioni(contoId);
    final adesso = oggi();
    final giorno = DateTime(adesso.year, adesso.month, adesso.day);
    await salva(contoId, [
      for (final a in attuali)
        if (prezzi[a.id] case final nuovo?) a.copyWith(prezzoCent: nuovo, dataPrezzo: giorno) else a,
    ]);
  }

  static String nuovoId() => _uuid.v4();

  Stream<QuadroInvestimenti?> osservaQuadro(String contoId) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'impostazioni', 'spaces'})
      .asyncMap((_) => quadro(contoId));

  Future<QuadroInvestimenti?> quadro(String contoId) async {
    final conto = (await archivio.conti().first).where((c) => c.id == contoId).firstOrNull;
    if (conto == null) return null;
    final adesso = oggi();
    final giorno = DateTime(adesso.year, adesso.month, adesso.day);
    final patrimonio = await archivio.patrimonio.calcola(dal: giorno, al: giorno);
    return QuadroInvestimenti(
      contoId: contoId,
      nome: conto.nome,
      condiviso: conto.spazioCondiviso,
      saldoCent: conto.saldoCent,
      portafoglio: Portafoglio(await posizioni(contoId), oggi: adesso),
      patrimonioCent: patrimonio.attuale ?? 0,
      oggi: adesso,
    );
  }
}
