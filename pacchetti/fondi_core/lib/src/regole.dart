/// Regole di categorizzazione: "i movimenti che contengono X vanno nella
/// categoria Y". Salvate nella tabella `rules` (condizioni e azioni in JSON).
library;

import 'dart:convert';

/// Testo confrontabile: minuscolo, senza accenti, punteggiatura e spazi doppi.
String normalizzaTesto(String testo) {
  const accenti = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ä': 'a',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };
  final b = StringBuffer();
  for (final c in testo.toLowerCase().split('')) {
    b.write(accenti[c] ?? c);
  }
  return b.toString().replaceAll(RegExp(r'[^a-z0-9&@.+\- ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// A quali movimenti si applica una regola, in base al verso del denaro.
enum VersoRegola {
  /// Uscite e rimborsi (un rimborso riduce la spesa della stessa categoria).
  spesa,

  /// Entrate.
  entrata;

  static VersoRegola perTipoCategoria(String tipoCategoria) =>
      tipoCategoria == 'entrata' ? VersoRegola.entrata : VersoRegola.spesa;

  bool ammette(String tipoMovimento) => switch (this) {
        VersoRegola.spesa => tipoMovimento == 'uscita' || tipoMovimento == 'rimborso',
        VersoRegola.entrata => tipoMovimento == 'entrata',
      };
}

class Regola {
  Regola({
    required this.id,
    required this.spaceId,
    required this.nome,
    required List<String> testi,
    required this.verso,
    required this.categoryId,
    this.accountId,
    this.priorita = 100,
    this.attiva = true,
  }) : testi = [for (final t in testi) normalizzaTesto(t)]..removeWhere((t) => t.isEmpty);

  final String id;
  final String spaceId;
  final String nome;

  /// Il movimento corrisponde se descrizione o note contengono uno di questi testi.
  final List<String> testi;
  final VersoRegola verso;

  /// Solo per i movimenti di questo conto (null = tutti i conti).
  final String? accountId;
  final String categoryId;
  final int priorita;
  final bool attiva;

  /// Lunghezza del testo piu' lungo: a parita' di priorita' vince la regola piu' specifica.
  int get specificita => testi.fold(0, (m, t) => t.length > m ? t.length : m);

  Map<String, Object?> get condizioni => {
        'descrizione_contiene': testi,
        'verso': verso.name,
        if (accountId != null) 'account_id': accountId,
      };

  Map<String, Object?> get azioni => {'category_id': categoryId};

  /// Riga per la tabella `rules` (JSON come testo, come lo conserva il database locale).
  Map<String, Object?> comeRiga() => {
        'id': id,
        'space_id': spaceId,
        'nome': nome,
        'condizioni': jsonEncode(condizioni),
        'azioni': jsonEncode(azioni),
        'priorita': priorita,
        'attiva': attiva ? 1 : 0,
      };

  /// Legge una riga della tabella `rules`; null se non e' una regola di categoria valida.
  static Regola? daRiga(Map<String, Object?> riga) {
    Map<String, Object?> json(Object? v) {
      if (v is Map<String, Object?>) return v;
      if (v is String && v.isNotEmpty) {
        final d = jsonDecode(v);
        if (d is Map<String, Object?>) return d;
      }
      return const {};
    }

    final c = json(riga['condizioni']);
    final a = json(riga['azioni']);
    final categoria = a['category_id'];
    final testi = c['descrizione_contiene'];
    if (categoria is! String || testi is! List) return null;
    final regola = Regola(
      id: riga['id'] as String,
      spaceId: riga['space_id'] as String,
      nome: (riga['nome'] as String?) ?? '',
      testi: [for (final t in testi) '$t'],
      verso: c['verso'] == 'entrata' ? VersoRegola.entrata : VersoRegola.spesa,
      categoryId: categoria,
      accountId: c['account_id'] as String?,
      priorita: (riga['priorita'] as int?) ?? 100,
      attiva: riga['attiva'] != 0 && riga['attiva'] != false,
    );
    return regola.testi.isEmpty ? null : regola;
  }

  bool corrisponde({
    required String tipoMovimento,
    required String descrizione,
    String? note,
    String? accountId,
  }) {
    if (!attiva || !verso.ammette(tipoMovimento)) return false;
    if (this.accountId != null && this.accountId != accountId) return false;
    final testo = normalizzaTesto('$descrizione ${note ?? ''}');
    return testi.any(testo.contains);
  }
}

/// La regola da applicare a un movimento, o null.
/// Ordine: regole dello stesso spazio, priorita' piu' bassa, testo piu' specifico.
Regola? scegliRegola(
  Iterable<Regola> regole, {
  required String spaceId,
  required String tipoMovimento,
  required String descrizione,
  String? note,
  String? accountId,
}) {
  Regola? migliore;
  (int, int, int)? chiaveMigliore;
  for (final r in regole) {
    if (!r.corrisponde(
        tipoMovimento: tipoMovimento, descrizione: descrizione, note: note, accountId: accountId)) {
      continue;
    }
    final chiave = (r.spaceId == spaceId ? 0 : 1, r.priorita, -r.specificita);
    if (chiaveMigliore == null || _minore(chiave, chiaveMigliore)) {
      migliore = r;
      chiaveMigliore = chiave;
    }
  }
  return migliore;
}

bool _minore((int, int, int) a, (int, int, int) b) {
  if (a.$1 != b.$1) return a.$1 < b.$1;
  if (a.$2 != b.$2) return a.$2 < b.$2;
  return a.$3 < b.$3;
}
