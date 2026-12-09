/// Sottoconti: conti che la banca non fa leggere all'app (il conto deposito
/// Revolut, un salvadanaio) ma che si riempiono e si svuotano solo dal conto
/// principale. I trasferimenti letti dal conto principale creano da soli
/// l'altra gamba nel sottoconto, cosi' il suo saldo resta giusto.
library;

import 'dart:convert';

import 'regole.dart';

/// Un conto legato a un conto principale (accounts.conto_padre_id).
class Sottoconto {
  const Sottoconto({
    required this.accountId,
    required this.spaceId,
    required this.contoPadreId,
    required this.tipo,
    required this.nome,
    this.dal,
    this.personale = false,
  });

  final String accountId;
  final String spaceId;
  final String contoPadreId;

  /// Tipo di conto: 'risparmio' (conto deposito), 'salvadanaio', ...
  final String tipo;
  final String nome;

  /// Data del saldo di partenza: i trasferimenti di prima sono gia' nel saldo.
  final DateTime? dal;

  /// Conto di uno spazio personale (pagato_da = chi importa).
  final bool personale;
}

/// "I movimenti del conto principale che contengono X sono trasferimenti con
/// il sottoconto Y". Nella tabella `rules`: azioni {"giroconto_con": Y}.
class RegolaSottoconto {
  RegolaSottoconto({
    required this.id,
    required this.spaceId,
    required this.contoPadreId,
    required this.sottocontoId,
    required List<String> testi,
    this.nome = '',
    this.attiva = true,
  }) : testi = [for (final t in testi) normalizzaTesto(t)]..removeWhere((t) => t.isEmpty);

  final String id;
  final String spaceId;
  final String nome;
  final String contoPadreId;
  final String sottocontoId;
  final List<String> testi;
  final bool attiva;

  int get specificita => testi.fold(0, (m, t) => t.length > m ? t.length : m);

  Map<String, Object?> comeRiga() => {
        'id': id,
        'space_id': spaceId,
        'nome': nome,
        'condizioni': jsonEncode({'descrizione_contiene': testi, 'account_id': contoPadreId}),
        'azioni': jsonEncode({'giroconto_con': sottocontoId}),
        'priorita': 50,
        'attiva': attiva ? 1 : 0,
      };

  /// Legge una riga della tabella `rules`; null se non e' una regola di sottoconto.
  static RegolaSottoconto? daRiga(Map<String, Object?> riga) {
    Map<String, Object?> json(Object? v) {
      if (v is Map<String, Object?>) return v;
      if (v is String && v.isNotEmpty) {
        try {
          final d = jsonDecode(v);
          if (d is Map<String, Object?>) return d;
        } on FormatException {
          return const {};
        }
      }
      return const {};
    }

    final c = json(riga['condizioni']);
    final a = json(riga['azioni']);
    final sottoconto = a['giroconto_con'];
    final padre = c['account_id'];
    final testi = c['descrizione_contiene'];
    if (sottoconto is! String || padre is! String || testi is! List) return null;
    final regola = RegolaSottoconto(
      id: riga['id'] as String,
      spaceId: riga['space_id'] as String,
      nome: (riga['nome'] as String?) ?? '',
      contoPadreId: padre,
      sottocontoId: sottoconto,
      testi: [for (final t in testi) '$t'],
      attiva: riga['attiva'] != 0 && riga['attiva'] != false,
    );
    return regola.testi.isEmpty ? null : regola;
  }

  bool corrisponde({required String accountId, required String testo}) {
    if (!attiva || accountId != contoPadreId) return false;
    final t = normalizzaTesto(testo);
    return testi.any(t.contains);
  }
}

final _salvadanaio = RegExp(r'\b(pocket|vault|salvadanai[oi])\b', caseSensitive: false);
final _deposito = RegExp(
  r'\b(conto deposito|deposito senza vincoli|instant access|savings|risparmi)\b',
  caseSensitive: false,
);

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

/// Il sottoconto con cui un movimento del conto [accountId] e' un
/// trasferimento, o null. Prima le regole imparate; poi le parole di Revolut
/// (Pocket, Vault, Salvadanaio -> salvadanaio; Conto deposito, Savings ->
/// conto deposito), solo se c'e' un unico sottoconto di quel tipo.
Sottoconto? sottocontoDelMovimento({
  required String accountId,
  required DateTime data,
  required String descrizione,
  String? note,
  String? controparte,
  required Iterable<Sottoconto> sottoconti,
  Iterable<RegolaSottoconto> regole = const [],
}) {
  final giorno = _giorno(data);
  final figli = [
    for (final s in sottoconti)
      if (s.contoPadreId == accountId && (s.dal == null || !giorno.isBefore(_giorno(s.dal!)))) s,
  ];
  if (figli.isEmpty) return null;
  final testo = [descrizione, note, controparte].whereType<String>().join(' ');

  RegolaSottoconto? migliore;
  for (final r in regole) {
    if (!r.corrisponde(accountId: accountId, testo: testo)) continue;
    if (!figli.any((f) => f.accountId == r.sottocontoId)) continue;
    if (migliore == null || r.specificita > migliore.specificita) migliore = r;
  }
  if (migliore != null) return figli.firstWhere((f) => f.accountId == migliore!.sottocontoId);

  Sottoconto? unico(String tipo) {
    final adatti = [
      for (final f in figli)
        if (f.tipo == tipo) f
    ];
    return adatti.length == 1 ? adatti.single : null;
  }

  if (_salvadanaio.hasMatch(testo)) return unico('salvadanaio');
  if (_deposito.hasMatch(testo)) return unico('risparmio');
  return null;
}
