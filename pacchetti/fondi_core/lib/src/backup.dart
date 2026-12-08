import 'dart:convert';
import 'dart:typed_data';

/// Backup completo dei dati: tutte le righe degli spazi dell'utente, in JSON,
/// dentro un file zip insieme ai movimenti in Excel e alle foto degli scontrini.
const formatoBackup = 'gestione-fondi-backup';
const versioneBackup = 1;
const nomeDatiBackup = 'dati.json';
const cartellaScontriniBackup = 'scontrini/';

/// Ordine del ripristino: prima le tabelle a cui le altre fanno riferimento.
const ordineRipristino = [
  'accounts',
  'categories',
  'category_overrides',
  'payees',
  'recurrences',
  'bill_readings',
  'import_batches',
  'transactions',
  'transaction_splits',
  'tags',
  'transaction_tags',
  'attachments',
  'rules',
  'budgets',
  'budget_lines',
  'goals',
  'goal_contributions',
  'insights',
  'split_entries',
  'friend_loans',
  'warranties',
  'trips',
];

/// Colonne che contengono l'id di una persona.
const colonnePersona = {'created_by', 'pagato_da', 'owner_id', 'user_id', 'verso_user_id'};

/// Colonne persona obbligatorie: senza la persona la riga non si puo' ripristinare.
const _personaObbligatoria = {
  'split_entries': {'user_id'},
};

class Backup {
  Backup({required this.creatoIl, required this.utenteId, required this.tabelle});

  final DateTime creatoIl;

  /// Chi ha fatto il backup.
  final String? utenteId;
  final Map<String, List<Map<String, Object?>>> tabelle;

  List<Map<String, Object?>> righe(String tabella) => tabelle[tabella] ?? const [];

  int get movimenti => righe('transactions').where((r) => r['deleted_at'] == null).length;

  Map<String, Object?> comeJson() => {
        'formato': formatoBackup,
        'versione': versioneBackup,
        'creato_il': creatoIl.toUtc().toIso8601String(),
        'utente': utenteId,
        'tabelle': tabelle,
      };

  Uint8List comeByte() =>
      Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(comeJson())));

  /// Legge un backup; FormatException se non e' un backup di questa app.
  static Backup daByte(List<int> byte) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(byte));
    } on FormatException {
      throw const FormatException('Il file non è un backup di Gestione Fondi.');
    }
    if (j is! Map<String, Object?> || j['formato'] != formatoBackup || j['tabelle'] is! Map) {
      throw const FormatException('Il file non è un backup di Gestione Fondi.');
    }
    final versione = j['versione'];
    if (versione is! int || versione > versioneBackup) {
      throw const FormatException('Il backup è di una versione più recente dell\'app: aggiorna l\'app.');
    }
    return Backup(
      creatoIl: (DateTime.tryParse('${j['creato_il']}') ?? DateTime.fromMillisecondsSinceEpoch(0)).toLocal(),
      utenteId: j['utente'] as String?,
      tabelle: {
        for (final e in (j['tabelle'] as Map).entries)
          if (e.value is List)
            '${e.key}': [
              for (final r in e.value as List)
                if (r is Map) {for (final c in r.entries) '${c.key}': c.value},
            ],
      },
    );
  }
}

/// Uno spazio presente sul dispositivo dove si ripristina.
class SpazioPresente {
  const SpazioPresente({required this.id, required this.tipo, required this.nome, this.ownerId});
  final String id;
  final String tipo;
  final String nome;
  final String? ownerId;
}

class PianoRipristino {
  PianoRipristino({
    required this.righe,
    required this.spaziDaCreare,
    required this.spazi,
    required this.percorsi,
    required this.giaPresenti,
    required this.scartate,
  });

  /// Righe da inserire, gia' nell'ordine giusto.
  final List<(String, Map<String, Object?>)> righe;

  /// Spazi condivisi da creare prima delle righe: id nuovo -> nome.
  final Map<String, String> spaziDaCreare;

  /// Spazio del backup -> spazio di destinazione.
  final Map<String, String> spazi;

  /// Scontrini: percorso nel backup -> percorso nuovo.
  final Map<String, String> percorsi;

  /// Righe che ci sono gia' (stesso id).
  final int giaPresenti;

  /// Righe senza destinazione (es. spazi o persone che qui non esistono).
  final int scartate;

  int contaDi(String tabella) => righe.where((r) => r.$1 == tabella).length;
}

/// Decide cosa ripristinare. Le righe gia' presenti (stesso id) restano come sono,
/// quindi ripristinare due volte non crea doppioni. Se il backup viene da un altro
/// account o da un altro progetto Supabase, lo spazio personale va in quello attuale
/// e lo spazio di coppia in quello di coppia attuale (o in uno nuovo con lo stesso nome);
/// le righe dell'utente del backup diventano dell'utente attuale.
PianoRipristino pianificaRipristino({
  required Backup backup,
  required String utenteId,
  required List<SpazioPresente> spazi,
  required Map<String, Set<String>> idPresenti,
  required Set<String> persone,
  required String Function() nuovoId,
}) {
  final presenti = {for (final s in spazi) s.id: s};
  final mioPersonale = spazi.where((s) => s.tipo == 'personale' && s.ownerId == utenteId).firstOrNull;
  final condivisi = spazi.where((s) => s.tipo == 'condiviso').toList();

  final mappaSpazi = <String, String>{};
  final daCreare = <String, String>{};
  for (final s in backup.righe('spaces')) {
    final id = s['id'] as String?;
    if (id == null) continue;
    if (presenti.containsKey(id)) {
      mappaSpazi[id] = id;
    } else if (s['tipo'] == 'personale') {
      // solo il proprio spazio personale: quelli degli altri non si possono ricreare
      if (s['owner_id'] == backup.utenteId && mioPersonale != null) mappaSpazi[id] = mioPersonale.id;
    } else if (condivisi.length == 1 && !mappaSpazi.containsValue(condivisi.single.id)) {
      mappaSpazi[id] = condivisi.single.id;
    } else {
      final nuovo = nuovoId();
      daCreare[nuovo] = (s['nome'] as String?) ?? 'Coppia';
      mappaSpazi[id] = nuovo;
    }
  }

  String? persona(Object? id) {
    if (id is! String) return null;
    if (id == backup.utenteId) return utenteId;
    return persone.contains(id) ? id : null;
  }

  final righe = <(String, Map<String, Object?>)>[];
  final percorsi = <String, String>{};
  var gia = 0, scartate = 0;
  for (final tabella in ordineRipristino) {
    final elenco = [...backup.righe(tabella)];
    // prima le righe a cui altre della stessa tabella fanno riferimento
    if (tabella == 'transactions') elenco.sort((a, b) => _peso(a['rimborso_di']) - _peso(b['rimborso_di']));
    if (tabella == 'accounts') elenco.sort((a, b) => _peso(a['conto_padre_id']) - _peso(b['conto_padre_id']));
    if (tabella == 'categories') {
      elenco.sort((a, b) => ((a['livello'] as int?) ?? 0) - ((b['livello'] as int?) ?? 0));
    }
    final presentiTabella = idPresenti[tabella] ?? const <String>{};
    for (final r in elenco) {
      final id = r['id'];
      if (id is! String) {
        scartate++;
        continue;
      }
      // categorie di sistema: arrivano gia' con la sincronizzazione
      if (tabella == 'categories' && r['space_id'] == null) continue;
      if (presentiTabella.contains(id)) {
        gia++;
        continue;
      }
      final spazio = mappaSpazi[r['space_id']];
      if (spazio == null) {
        scartate++;
        continue;
      }
      final nuova = {...r, 'space_id': spazio};
      var valida = true;
      for (final c in colonnePersona) {
        if (!nuova.containsKey(c) || nuova[c] == null) continue;
        final p = persona(nuova[c]);
        if (p == null && (_personaObbligatoria[tabella]?.contains(c) ?? false)) valida = false;
        nuova[c] = p;
      }
      if (tabella == 'split_entries' && nuova['tipo'] == 'pareggio' && nuova['verso_user_id'] == null) {
        valida = false;
      }
      if (!valida) {
        scartate++;
        continue;
      }
      if (tabella == 'attachments' && nuova['percorso'] is String) {
        final vecchio = nuova['percorso'] as String;
        final resto = vecchio.contains('/') ? vecchio.substring(vecchio.indexOf('/') + 1) : vecchio;
        final percorso = '$spazio/$resto';
        nuova['percorso'] = percorso;
        percorsi[vecchio] = percorso;
      }
      righe.add((tabella, nuova));
    }
  }
  return PianoRipristino(
    righe: righe,
    spaziDaCreare: daCreare,
    spazi: mappaSpazi,
    percorsi: percorsi,
    giaPresenti: gia,
    scartate: scartate,
  );
}

int _peso(Object? riferimento) => riferimento == null ? 0 : 1;

/// Contenuto di un file zip (metodi "stored" e "deflate").
/// [decomprimi] serve per il deflate (es. ZLibDecoder(raw: true).convert).
Map<String, Uint8List> leggiZip(Uint8List zip, {List<int> Function(List<int>)? decomprimi}) {
  final dati = ByteData.sublistView(zip);
  // fine della directory centrale: cercata dalla fine
  var fine = -1;
  for (var i = zip.length - 22; i >= 0 && i >= zip.length - 22 - 0xFFFF; i--) {
    if (dati.getUint32(i, Endian.little) == 0x06054b50) {
      fine = i;
      break;
    }
  }
  if (fine < 0) throw const FormatException('Il file non è un archivio zip.');
  final numero = dati.getUint16(fine + 10, Endian.little);
  var p = dati.getUint32(fine + 16, Endian.little);
  final file = <String, Uint8List>{};
  for (var n = 0; n < numero; n++) {
    if (dati.getUint32(p, Endian.little) != 0x02014b50) {
      throw const FormatException('Archivio zip danneggiato.');
    }
    final metodo = dati.getUint16(p + 10, Endian.little);
    final compressi = dati.getUint32(p + 20, Endian.little);
    final lunghezzaNome = dati.getUint16(p + 28, Endian.little);
    final extra = dati.getUint16(p + 30, Endian.little);
    final commento = dati.getUint16(p + 32, Endian.little);
    final locale = dati.getUint32(p + 42, Endian.little);
    final nome = utf8.decode(zip.sublist(p + 46, p + 46 + lunghezzaNome), allowMalformed: true);
    p += 46 + lunghezzaNome + extra + commento;
    if (nome.endsWith('/')) continue;
    final inizio =
        locale + 30 + dati.getUint16(locale + 26, Endian.little) + dati.getUint16(locale + 28, Endian.little);
    final contenuto = zip.sublist(inizio, inizio + compressi);
    if (metodo == 0) {
      file[nome] = contenuto;
    } else if (metodo == 8 && decomprimi != null) {
      file[nome] = Uint8List.fromList(decomprimi(contenuto));
    } else {
      throw FormatException('Compressione non supportata in $nome.');
    }
  }
  return file;
}
