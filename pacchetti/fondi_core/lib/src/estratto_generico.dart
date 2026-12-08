/// Import degli estratti conto di altre banche (CSV, Excel .xlsx o tabelle HTML).
///
/// Le colonne si riconoscono dai nomi usati dalle banche italiane piu' diffuse
/// (data contabile, causale, addebiti/accrediti, dare/avere, ...) e, se i nomi
/// non bastano, dal contenuto. L'utente puo' sempre correggere la scelta: la
/// mappatura e' un dato a parte, salvabile e riusabile per lo stesso formato.
///
/// Il risultato e' lo stesso dell'estratto Revolut ([EsitoImportRevolut]), cosi'
/// passa per lo stesso piano di import: regole, categorie, doppioni, scadenze.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'backup.dart' show leggiZip;
import 'csv.dart';
import 'denaro.dart';
import 'revolut.dart';

/// Ruolo di una colonna dell'estratto.
enum CampoEstratto {
  data('Data'),
  descrizione('Descrizione'),
  dettagli('Altri dettagli'),
  importo('Importo (con il segno)'),
  entrate('Entrate / accrediti'),
  uscite('Uscite / addebiti'),
  segno('Segno (dare/avere)'),
  saldo('Saldo dopo il movimento'),
  valuta('Valuta'),
  controparte('Controparte');

  const CampoEstratto(this.nome);
  final String nome;
}

/// Righe lette da un file, prima di sapere cosa contengono.
class FileEstratto {
  const FileEstratto(this.righe, {this.testo});

  final List<List<String>> righe;

  /// Il testo del file, se era un CSV (serve per riconoscere l'estratto Revolut).
  final String? testo;
}

/// La tabella dei movimenti: intestazione e righe di dati.
class TabellaEstratto {
  const TabellaEstratto(this.intestazione, this.righe, {this.primaRiga = 2});

  final List<String> intestazione;
  final List<List<String>> righe;

  /// Numero nel file (da 1) della prima riga di dati.
  final int primaRiga;

  int get colonne => intestazione.length;

  String valore(List<String> riga, int? colonna) =>
      (colonna == null || colonna < 0 || colonna >= riga.length) ? '' : riga[colonna].trim();

  /// Primi valori non vuoti della colonna, per mostrarne un esempio.
  List<String> esempi(int colonna, {int quanti = 3}) => [
        for (final r in righe)
          if (valore(r, colonna) case final v when v.isNotEmpty) v,
      ].take(quanti).toList();

  /// Impronta dell'intestazione: lo stesso formato di file ha la stessa impronta.
  String get impronta => improntaIntestazione(intestazione);
}

String improntaIntestazione(List<String> intestazione) =>
    sha256.convert(utf8.encode(intestazione.map(_normalizza).join('|'))).toString().substring(0, 24);

/// Quale colonna contiene cosa.
class MappaturaEstratto {
  const MappaturaEstratto(this.colonne, {this.invertiSegno = false});

  final Map<CampoEstratto, int> colonne;

  /// Per le banche che scrivono le spese come numeri positivi in una sola colonna.
  final bool invertiSegno;

  int? operator [](CampoEstratto c) => colonne[c];

  bool get haImporto =>
      colonne.containsKey(CampoEstratto.importo) ||
      colonne.containsKey(CampoEstratto.entrate) ||
      colonne.containsKey(CampoEstratto.uscite);

  /// Data, descrizione e importo sono indispensabili.
  bool get completa =>
      colonne.containsKey(CampoEstratto.data) &&
      (colonne.containsKey(CampoEstratto.descrizione) || colonne.containsKey(CampoEstratto.dettagli)) &&
      haImporto;

  /// Cosa manca, in parole, se la mappatura non e' completa.
  List<String> get mancanti => [
        if (!colonne.containsKey(CampoEstratto.data)) 'la data',
        if (!colonne.containsKey(CampoEstratto.descrizione) && !colonne.containsKey(CampoEstratto.dettagli))
          'la descrizione',
        if (!haImporto) 'l\'importo',
      ];

  /// Assegna [campo] alla [colonna] (null la toglie). Una colonna ha un solo ruolo.
  MappaturaEstratto con(CampoEstratto campo, int? colonna) {
    final nuove = Map.of(colonne)..remove(campo);
    if (colonna != null) {
      nuove.removeWhere((_, c) => c == colonna);
      nuove[campo] = colonna;
      // importo unico e colonne entrate/uscite sono alternativi
      if (campo == CampoEstratto.importo) {
        nuove
          ..remove(CampoEstratto.entrate)
          ..remove(CampoEstratto.uscite);
      } else if (campo == CampoEstratto.entrate || campo == CampoEstratto.uscite) {
        nuove
          ..remove(CampoEstratto.importo)
          ..remove(CampoEstratto.segno);
      }
    }
    return MappaturaEstratto(nuove, invertiSegno: invertiSegno);
  }

  MappaturaEstratto conSegnoInvertito(bool v) => MappaturaEstratto(colonne, invertiSegno: v);

  Map<String, Object?> comeJson() => {
        for (final e in colonne.entries) e.key.name: e.value,
        if (invertiSegno) 'inverti': true,
      };

  static MappaturaEstratto daJson(Map<String, Object?> json) => MappaturaEstratto({
        for (final c in CampoEstratto.values)
          if (json[c.name] case final int i) c: i,
      }, invertiSegno: json['inverti'] == true);

  @override
  bool operator ==(Object other) =>
      other is MappaturaEstratto &&
      other.invertiSegno == invertiSegno &&
      other.colonne.length == colonne.length &&
      colonne.entries.every((e) => other.colonne[e.key] == e.value);

  @override
  int get hashCode =>
      Object.hash(invertiSegno, Object.hashAllUnordered(colonne.entries.map((e) => (e.key, e.value))));
}

/// Il file non si puo' leggere (formato non supportato o danneggiato).
class FileEstrattoNonLeggibile implements Exception {
  const FileEstrattoNonLeggibile(this.messaggio);
  final String messaggio;
  @override
  String toString() => messaggio;
}

// ------------------------------------------------------------ lettura del file

/// Legge le righe di un estratto: CSV (qualsiasi separatore, UTF-8, UTF-16 o
/// Windows-1252), Excel .xlsx o tabella HTML (alcune banche la chiamano .xls).
/// [decomprimi] serve per l'xlsx (deflate grezzo, es. ZLibDecoder(raw: true).convert).
FileEstratto leggiFileEstratto(Uint8List byte, {List<int> Function(List<int>)? decomprimi}) {
  if (byte.length >= 4 && byte[0] == 0x50 && byte[1] == 0x4B) {
    try {
      return FileEstratto(leggiFoglioXlsx(byte, decomprimi: decomprimi));
    } on FormatException catch (e) {
      throw FileEstrattoNonLeggibile('Il file Excel non si può leggere (${e.message}).');
    }
  }
  if (byte.length >= 4 && byte[0] == 0xD0 && byte[1] == 0xCF && byte[2] == 0x11 && byte[3] == 0xE0) {
    throw const FileEstrattoNonLeggibile(
      'È un file Excel del vecchio formato (.xls): aprilo in Excel e salvalo come .xlsx o CSV, poi riprova.',
    );
  }
  final testo = decodificaTesto(byte);
  if (testo.trimLeft().startsWith('<') && RegExp(r'<table', caseSensitive: false).hasMatch(testo)) {
    return FileEstratto(leggiTabelleHtml(testo));
  }
  return FileEstratto(leggiCsv(testo), testo: testo);
}

/// Testo da byte: UTF-8 (con o senza BOM), UTF-16 con BOM, altrimenti Windows-1252.
String decodificaTesto(Uint8List byte) {
  if (byte.length >= 2 && byte[0] == 0xFF && byte[1] == 0xFE) {
    return String.fromCharCodes(
        Uint16List.sublistView(Uint8List.fromList(byte.sublist(2, byte.length & ~1))));
  }
  if (byte.length >= 2 && byte[0] == 0xFE && byte[1] == 0xFF) {
    final unita = <int>[for (var i = 2; i + 1 < byte.length; i += 2) (byte[i] << 8) | byte[i + 1]];
    return String.fromCharCodes(unita);
  }
  try {
    final t = utf8.decode(byte);
    return t.startsWith('﻿') ? t.substring(1) : t;
  } on FormatException {
    return String.fromCharCodes([for (final b in byte) _cp1252[b] ?? b]);
  }
}

/// I caratteri di Windows-1252 che differiscono da Latin-1 (0x80-0x9F).
const _cp1252 = <int, int>{
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, //
  0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018,
  0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC,
  0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
};

String _entita(String s) =>
    s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos|nbsp);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
      return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '}[e]!;
    });

Map<String, String> _attributi(String testo) => {
      for (final m in RegExp(r'([\w:]+)\s*=\s*"([^"]*)"').allMatches(testo)) m[1]!: _entita(m[2]!),
    };

int _indiceColonna(String riferimento) {
  var n = 0;
  for (final c in riferimento.toUpperCase().codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
  }
  return n - 1;
}

/// Righe del primo foglio di un file .xlsx, come testo.
/// I numeri restano come li scrive Excel (es. `-12.5`, date come seriali `46000`).
List<List<String>> leggiFoglioXlsx(Uint8List byte, {List<int> Function(List<int>)? decomprimi}) {
  final file = leggiZip(byte, decomprimi: decomprimi);
  String? testo(String nome) => file[nome] == null ? null : utf8.decode(file[nome]!, allowMalformed: true);

  final condivisi = <String>[];
  final sst = testo('xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in RegExp(r'<si>(.*?)</si>|<si/>', dotAll: true).allMatches(sst)) {
      final parti = RegExp(r'<t(?:\s[^>]*)?>(.*?)</t>', dotAll: true).allMatches(si[1] ?? '');
      condivisi.add(_entita(parti.map((p) => p[1]!).join()));
    }
  }

  String? foglio;
  final cartella = testo('xl/workbook.xml');
  final relazioni = testo('xl/_rels/workbook.xml.rels');
  if (cartella != null && relazioni != null) {
    final primo = RegExp(r'<sheet\s[^>]*>').firstMatch(cartella);
    final id = primo == null ? null : _attributi(primo[0]!)['r:id'];
    for (final r in RegExp(r'<Relationship\s[^>]*>').allMatches(relazioni)) {
      final a = _attributi(r[0]!);
      if (a['Id'] == id && a['Target'] != null) {
        final t = a['Target']!;
        foglio = t.startsWith('/') ? t.substring(1) : 'xl/$t';
      }
    }
  }
  if (foglio == null || !file.containsKey(foglio)) {
    final fogli = file.keys.where((k) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(k)).toList()
      ..sort((a, b) => a.length != b.length ? a.length.compareTo(b.length) : a.compareTo(b));
    if (fogli.isEmpty) throw const FormatException('nessun foglio');
    foglio = fogli.first;
  }

  final xml = testo(foglio)!;
  final righe = <List<String>>[];
  final cella = RegExp(r'<c(\s[^>]*?)?(?:/>|>(.*?)</c>)', dotAll: true);
  for (final riga in RegExp(r'<row\b[^>]*?(?<!/)>(.*?)</row>', dotAll: true).allMatches(xml)) {
    final valori = <String>[];
    for (final c in cella.allMatches(riga[1]!)) {
      final a = _attributi(c[1] ?? '');
      final dentro = c[2] ?? '';
      final colonna = a['r'] == null ? valori.length : _indiceColonna(a['r']!);
      String v;
      switch (a['t']) {
        case 's':
          final i = int.tryParse(RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(dentro)?[1] ?? '');
          v = i != null && i < condivisi.length ? condivisi[i] : '';
        case 'inlineStr':
          v = _entita(
            RegExp(r'<t(?:\s[^>]*)?>(.*?)</t>', dotAll: true).allMatches(dentro).map((p) => p[1]!).join(),
          );
        case 'e':
          v = '';
        default:
          v = _entita(RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(dentro)?[1] ?? '');
      }
      while (valori.length < colonna) {
        valori.add('');
      }
      if (colonna < valori.length) {
        valori[colonna] = v;
      } else {
        valori.add(v);
      }
    }
    if (valori.any((v) => v.trim().isNotEmpty)) righe.add(valori);
  }
  return righe;
}

/// Righe delle tabelle di una pagina HTML (celle td/th, senza tag).
List<List<String>> leggiTabelleHtml(String html) {
  final righe = <List<String>>[];
  for (final tr in RegExp(r'<tr[^>]*>(.*?)</tr>', dotAll: true, caseSensitive: false).allMatches(html)) {
    final celle = [
      for (final td
          in RegExp(r'<t[dh][^>]*>(.*?)</t[dh]>', dotAll: true, caseSensitive: false).allMatches(tr[1]!))
        _entita(
          td[1]!
              .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
              .replaceAll(RegExp(r'<[^>]+>'), ''),
        ).replaceAll(RegExp(r'\s+'), ' ').trim(),
    ];
    if (celle.any((c) => c.isNotEmpty)) righe.add(celle);
  }
  return righe;
}

// ---------------------------------------------------- intestazione e colonne

String _normalizza(String s) {
  const accenti = {
    'à': 'a',
    'á': 'a',
    'è': 'e',
    'é': 'e',
    'ì': 'i',
    'í': 'i',
    'ò': 'o',
    'ó': 'o',
    'ù': 'u',
    'ú': 'u'
  };
  final minuscolo = s.toLowerCase().split('').map((c) => accenti[c] ?? c).join();
  return minuscolo.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

/// Nomi di colonna usati dalle banche, in ordine di preferenza.
const _alias = <CampoEstratto, List<String>>{
  CampoEstratto.data: [
    'data contabile',
    'data registrazione',
    'data contabilizzazione',
    'data operazione',
    'data movimento',
    'data',
    'booking date',
    'date',
    'data transazione',
    'transaction date',
    'data esecuzione',
    'started date',
    'completed date',
    'data valuta',
    'value date',
    'valuta data',
  ],
  CampoEstratto.descrizione: [
    'descrizione',
    'descrizione operazione',
    'descrizione operazioni',
    'causale',
    'causale descrizione',
    'operazione',
    'description',
    'dettagli',
    'dettaglio',
    'transaction type',
    'tipo operazione',
    'tipologia',
    'motivo',
    'memo',
    'transaction details',
    'narrative',
    'type',
  ],
  CampoEstratto.dettagli: [
    'descrizione estesa',
    'descrizione completa',
    'causale estesa',
    'dettagli operazione',
    'dettagli',
    'dettaglio',
    'payment reference',
    'reference',
    'riferimento',
    'note',
    'informazioni',
    'descrizione',
  ],
  CampoEstratto.importo: [
    'importo',
    'importo eur',
    'importo euro',
    'importo in euro',
    'amount',
    'amount eur',
    'netto',
    'net',
    'importo movimento',
    'movimento',
    'valore',
    'totale',
    'lordo',
    'gross',
  ],
  CampoEstratto.entrate: [
    'entrate',
    'accrediti',
    'accredito',
    'avere',
    'importo avere',
    'credit',
    'credito',
    'crediti',
    'paid in',
    'money in',
    'in',
  ],
  CampoEstratto.uscite: [
    'uscite',
    'addebiti',
    'addebito',
    'dare',
    'importo dare',
    'debit',
    'debito',
    'debiti',
    'paid out',
    'money out',
    'out',
  ],
  CampoEstratto.segno: ['segno', 'dare avere', 'd a', 'credit debit', 'debit credit', 'cr dr', 'dr cr'],
  CampoEstratto.saldo: [
    'saldo',
    'saldo contabile',
    'saldo dopo',
    'saldo progressivo',
    'balance',
    'running balance',
    'saldo disponibile',
  ],
  CampoEstratto.valuta: ['valuta', 'divisa', 'currency', 'moneta'],
  CampoEstratto.controparte: [
    'controparte',
    'beneficiario',
    'ordinante',
    'beneficiario ordinante',
    'ordinante beneficiario',
    'payee',
    'payee name',
    'nome',
    'name',
    'counterparty',
    'esercente',
    'merchant',
    'nome controparte',
  ],
};

/// Il nome della colonna (normalizzato) corrisponde a uno dei nomi noti del campo?
/// 0 = esatto, 1 = inizia con il nome noto, null = no.
int? _corrispondenza(String colonna, String alias) {
  if (colonna == alias) return 0;
  if (alias.length >= 4 && colonna.startsWith('$alias ')) return 1;
  return null;
}

bool _eNomeNoto(String colonna) {
  final n = _normalizza(colonna);
  if (n.isEmpty) return false;
  return _alias.values.any((l) => l.any((a) => _corrispondenza(n, a) != null));
}

/// Trova la riga di intestazione (le banche spesso mettono prima alcune righe
/// con intestatario, IBAN e periodo) e separa le righe di dati.
TabellaEstratto tabellaEstratto(List<List<String>> righe) {
  if (righe.isEmpty) return const TabellaEstratto([], []);
  var migliore = 0;
  var punteggio = -1;
  for (var i = 0; i < righe.length && i < 40; i++) {
    final noti = righe[i].where(_eNomeNoto).length;
    final pieni = righe[i].where((c) => c.trim().isNotEmpty).length;
    if (pieni < 2) continue;
    if (noti > punteggio) {
      punteggio = noti;
      migliore = i;
    }
  }
  if (punteggio < 2) {
    // nessuna intestazione riconosciuta: la prima riga con almeno due celle piene
    migliore = righe.indexWhere((r) => r.where((c) => c.trim().isNotEmpty).length >= 2);
    if (migliore < 0) migliore = 0;
  }
  final intestazione = [for (final c in righe[migliore]) c.trim()];
  var larghezza = intestazione.length;
  final dati = righe.sublist(migliore + 1);
  for (final r in dati) {
    if (r.length > larghezza) larghezza = r.length;
  }
  for (var i = intestazione.length; i < larghezza; i++) {
    intestazione.add('Colonna ${i + 1}');
  }
  for (var i = 0; i < intestazione.length; i++) {
    if (intestazione[i].isEmpty) intestazione[i] = 'Colonna ${i + 1}';
  }
  return TabellaEstratto(intestazione, dati, primaRiga: migliore + 2);
}

/// Quota dei valori non vuoti della colonna che rispettano [prova].
double _quota(TabellaEstratto t, int colonna, bool Function(String) prova) {
  var pieni = 0, buoni = 0;
  for (final r in t.righe.take(60)) {
    final v = t.valore(r, colonna);
    if (v.isEmpty) continue;
    pieni++;
    if (prova(v)) buoni++;
  }
  return pieni == 0 ? 0 : buoni / pieni;
}

bool _eData(String v) => leggiDataEstratto(v) != null;
bool _eImporto(String v) => importoDaCella(v) != null;
bool _eValuta(String v) => RegExp(r'^[A-Za-z]{3}$').hasMatch(v.trim());
bool _eSegno(String v) => _segno(v) != null;

/// Propone la mappatura dalle intestazioni e, se non bastano, dal contenuto.
MappaturaEstratto indovinaMappatura(TabellaEstratto t) {
  final nomi = [for (final c in t.intestazione) _normalizza(c)];
  final scelte = <CampoEstratto, int>{};
  final usate = <int>{};

  // il nome della colonna basta se il contenuto e' per lo piu' coerente
  bool adatta(CampoEstratto campo, int i) => switch (campo) {
        CampoEstratto.data => _quota(t, i, _eData) >= 0.6,
        CampoEstratto.importo || CampoEstratto.saldo => _quota(t, i, _eImporto) >= 0.6,
        CampoEstratto.entrate ||
        CampoEstratto.uscite =>
          _quota(t, i, _eImporto) >= 0.6 || t.esempi(i).isEmpty,
        CampoEstratto.valuta => _quota(t, i, _eValuta) >= 0.8,
        CampoEstratto.segno => _quota(t, i, _eSegno) >= 0.8,
        _ => true,
      };

  void cerca(CampoEstratto campo) {
    for (final grado in [0, 1]) {
      for (final alias in _alias[campo]!) {
        for (var i = 0; i < nomi.length; i++) {
          if (usate.contains(i) || _corrispondenza(nomi[i], alias) != grado) continue;
          if (!adatta(campo, i)) continue;
          scelte[campo] = i;
          usate.add(i);
          return;
        }
      }
    }
  }

  for (final campo in [
    CampoEstratto.data,
    CampoEstratto.entrate,
    CampoEstratto.uscite,
    CampoEstratto.saldo,
    CampoEstratto.valuta,
    CampoEstratto.segno,
    CampoEstratto.descrizione,
    CampoEstratto.dettagli,
    CampoEstratto.controparte,
  ]) {
    cerca(campo);
  }
  // una sola colonna tra entrate e uscite non basta: meglio l'importo, se c'e'
  final separate = scelte.containsKey(CampoEstratto.entrate) && scelte.containsKey(CampoEstratto.uscite);
  if (!separate) {
    for (final c in [CampoEstratto.entrate, CampoEstratto.uscite]) {
      if (scelte.remove(c) case final i?) usate.remove(i);
    }
    cerca(CampoEstratto.importo);
    if (!scelte.containsKey(CampoEstratto.importo)) scelte.remove(CampoEstratto.segno);
  } else {
    if (scelte.remove(CampoEstratto.segno) case final i?) usate.remove(i);
  }

  // dal contenuto, per le colonne con nomi sconosciuti
  if (!scelte.containsKey(CampoEstratto.data)) {
    for (var i = 0; i < t.colonne; i++) {
      if (!usate.contains(i) && t.esempi(i).isNotEmpty && _quota(t, i, _eData) >= 0.9) {
        scelte[CampoEstratto.data] = i;
        usate.add(i);
        break;
      }
    }
  }
  if (!scelte.containsKey(CampoEstratto.importo) && !separate) {
    // la colonna di numeri con segni misti; altrimenti la prima colonna di numeri
    int? primo;
    for (var i = 0; i < t.colonne; i++) {
      if (usate.contains(i) || t.esempi(i).isEmpty || _quota(t, i, _eImporto) < 0.9) continue;
      if (_quota(t, i, _eData) >= 0.9) continue; // date di Excel (numeri seriali)
      final negativi = _quota(t, i, (v) => (importoDaCella(v) ?? 0) < 0);
      if (negativi > 0 && negativi < 1) {
        primo = i;
        break;
      }
      primo ??= i;
    }
    if (primo != null) {
      scelte[CampoEstratto.importo] = primo;
      usate.add(primo);
    }
  }
  if (!scelte.containsKey(CampoEstratto.descrizione)) {
    // la colonna di testo con i valori piu' lunghi
    int? migliore;
    var lunghezza = 0.0;
    for (var i = 0; i < t.colonne; i++) {
      if (usate.contains(i)) continue;
      final esempi = [
        for (final r in t.righe.take(60))
          if (t.valore(r, i) case final v when v.isNotEmpty && !_eImporto(v) && !_eData(v)) v.length,
      ];
      if (esempi.isEmpty) continue;
      final media = esempi.reduce((a, b) => a + b) / esempi.length;
      if (media > lunghezza) {
        lunghezza = media;
        migliore = i;
      }
    }
    if (migliore != null) {
      scelte[CampoEstratto.descrizione] = migliore;
      usate.add(migliore);
    }
  }
  return MappaturaEstratto(scelte);
}

// ------------------------------------------------------------ valori

const _mesi = {
  'gen': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'mag': 5,
  'giu': 6,
  'lug': 7,
  'ago': 8,
  'set': 9,
  'ott': 10,
  'nov': 11,
  'dic': 12,
  'jan': 1,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'dec': 12,
};

/// Data in uno dei formati delle banche: `05/12/2026`, `5-12-26`, `05.12.2026`,
/// `2026-12-05`, `2026/12/05`, `05 dic 2026`, seriale di Excel (`46361`), con ora facoltativa.
/// [meseprima] per i file con le date all'americana (12/05/2026).
DateTime? leggiDataEstratto(String testo, {bool meseprima = false}) {
  final t = testo.trim();
  if (t.isEmpty) return null;
  final seriale = RegExp(r'^(\d{5})(?:\.(\d+))?$').firstMatch(t);
  if (seriale != null) {
    final giorni = double.parse(t);
    if (giorni < 20000 || giorni > 80000) return null;
    final base = DateTime(1899, 12, 30);
    final intero = giorni.floor();
    final secondi = ((giorni - intero) * 86400).round();
    return DateTime(base.year, base.month, base.day + intero, 0, 0, secondi);
  }
  DateTime? crea(int a, int m, int g, Match x, int primoOrario) {
    if (a < 100) a += 2000;
    if (m < 1 || m > 12 || g < 1 || g > 31 || a < 1990 || a > 2100) return null;
    final d = DateTime(
      a,
      m,
      g,
      int.parse(x[primoOrario] ?? '0'),
      int.parse(x[primoOrario + 1] ?? '0'),
      int.parse(x[primoOrario + 2] ?? '0'),
    );
    return d.month == m ? d : null; // 31/02 non esiste
  }

  const orario = r'(?:[ T,]+(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?)?$';
  final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})' + orario).firstMatch(t);
  if (iso != null) return crea(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!), iso, 4);
  final it = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})' + orario).firstMatch(t);
  if (it != null) {
    final a = int.parse(it[1]!), b = int.parse(it[2]!);
    return meseprima ? crea(int.parse(it[3]!), a, b, it, 4) : crea(int.parse(it[3]!), b, a, it, 4);
  }
  final parole = RegExp(r'^(\d{1,2})[ -]([A-Za-z]{3})[a-z]*\.?[ -](\d{2}|\d{4})' + orario).firstMatch(t);
  if (parole != null) {
    final mese = _mesi[parole[2]!.toLowerCase()];
    if (mese == null) return null;
    return crea(int.parse(parole[3]!), mese, int.parse(parole[1]!), parole, 4);
  }
  return null;
}

/// Importo di una cella in centesimi, o null se la cella non e' un importo.
/// Accetta anche `12,50-`, `EUR 12,50` e i numeri di Excel (`-12.5`, `30.000000000000004`).
int? importoDaCella(String testo) {
  var s = testo.trim().replaceAll(RegExp(r'\b(EUR|eur|Euro|euro)\b'), '').replaceAll(' ', '').trim();
  if (s.isEmpty) return null;
  if (s.endsWith('-') && !s.startsWith('-')) s = '-${s.substring(0, s.length - 1)}';
  if (s.endsWith('+')) s = s.substring(0, s.length - 1);
  try {
    return centesimiDaTesto(s);
  } on FormatException {
    // numero di Excel con la virgola mobile
    if (RegExp(r'^-?\d+(\.\d+)?([eE][-+]?\d+)?$').hasMatch(s)) {
      final d = double.tryParse(s);
      if (d != null && d.isFinite) return (d * 100).round();
    }
    return null;
  }
}

/// Segno da una colonna dare/avere: -1, +1 o null.
int? _segno(String v) {
  final s = _normalizza(v);
  if (s.isEmpty) {
    return v.trim() == '-' ? -1 : (v.trim() == '+' ? 1 : null);
  }
  const meno = {'d', 'dare', 'addebito', 'debit', 'dbit', 'db', 'dr', 'uscita', 'u'};
  const piu = {'a', 'avere', 'accredito', 'credit', 'crdt', 'cr', 'c', 'entrata', 'e'};
  if (meno.contains(s)) return -1;
  if (piu.contains(s)) return 1;
  return null;
}

// ------------------------------------------------------------ movimenti

final _salvadanaio = RegExp(r'\b(pocket|vault|salvadanaio|salvadanai)\b', caseSensitive: false);
final _giroconto = RegExp(r'\b(giroconto|giro conto|giroconti)\b', caseSensitive: false);
final _rimborso = RegExp(r'\b(refund|rimborso|chargeback|storno)\b', caseSensitive: false);
final _carta = RegExp(r'\b(card|carta|pos|pagobancomat|apple pay|google pay)\b', caseSensitive: false);
final _prelievo = RegExp(
  r'\b(atm|bancomat|prelievo|prelevamento|prelievi|cash withdrawal)\b',
  caseSensitive: false,
);

String _nomeProprio(String nome) => nome.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Movimenti di un estratto letto con [mappatura].
/// [contiPropri]: intestatari dei conti propri (es. il cointestato) per i giroconti.
EsitoImportRevolut leggiEstrattoGenerico(
  TabellaEstratto t,
  MappaturaEstratto mappatura, {
  Iterable<String> contiPropri = const [],
  String valutaPredefinita = 'EUR',
}) {
  final propri = {for (final c in contiPropri) _nomeProprio(c): c};
  final scartate = <RigaScartata>[];
  final colonnaData = mappatura[CampoEstratto.data];
  // date all'americana solo se qualche giorno supera 12 al secondo posto e mai al primo
  var meseprima = false;
  if (colonnaData != null) {
    var primoOltre = false, secondoOltre = false;
    for (final r in t.righe) {
      final m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.]').firstMatch(t.valore(r, colonnaData));
      if (m == null) continue;
      if (int.parse(m[1]!) > 12) primoOltre = true;
      if (int.parse(m[2]!) > 12) secondoOltre = true;
    }
    meseprima = secondoOltre && !primoOltre;
  }

  final lette = <({
    int numero,
    List<String> celle,
    DateTime data,
    int importo,
    String descrizione,
    int? saldo,
    String valuta,
    String? controparte
  })>[];
  for (var i = 0; i < t.righe.length; i++) {
    final r = t.righe[i];
    final numero = t.primaRiga + i;
    String v(CampoEstratto c) => t.valore(r, mappatura[c]);
    if (r.every((c) => c.trim().isEmpty)) continue;

    int? importo;
    String testoImporto;
    if (mappatura[CampoEstratto.importo] != null) {
      testoImporto = v(CampoEstratto.importo);
      importo = importoDaCella(testoImporto);
      final segno = mappatura[CampoEstratto.segno] == null ? null : _segno(v(CampoEstratto.segno));
      if (importo != null && segno != null) importo = importo.abs() * segno;
    } else {
      testoImporto = '${v(CampoEstratto.entrate)} ${v(CampoEstratto.uscite)}'.trim();
      final entrata = importoDaCella(v(CampoEstratto.entrate));
      final uscita = importoDaCella(v(CampoEstratto.uscite));
      importo = (entrata == null && uscita == null) ? null : (entrata ?? 0).abs() - (uscita ?? 0).abs();
    }
    final testoData = v(CampoEstratto.data);
    // righe di totali o di note senza data e senza importo: non sono movimenti
    if (testoData.isEmpty && importo == null) continue;
    final data = leggiDataEstratto(testoData, meseprima: meseprima);
    if (data == null) {
      scartate.add(
        RigaScartata(
            numero, MotivoScarto.rigaNonValida, testoData.isEmpty ? 'senza data' : 'data "$testoData"'),
      );
      continue;
    }
    if (importo == null) {
      scartate.add(
        RigaScartata(
          numero,
          MotivoScarto.rigaNonValida,
          testoImporto.isEmpty ? 'senza importo' : 'importo "$testoImporto"',
        ),
      );
      continue;
    }
    if (mappatura.invertiSegno) importo = -importo;
    if (importo == 0) {
      scartate.add(RigaScartata(numero, MotivoScarto.importoZero, v(CampoEstratto.descrizione)));
      continue;
    }
    final principale = v(CampoEstratto.descrizione).replaceAll(RegExp(r'\s+'), ' ');
    final dettagli = v(CampoEstratto.dettagli).replaceAll(RegExp(r'\s+'), ' ');
    final descrizione = switch ((principale.isEmpty, dettagli.isEmpty)) {
      (false, true) => principale,
      (true, false) => dettagli,
      (true, true) => 'Movimento',
      _ when dettagli.toLowerCase().contains(principale.toLowerCase()) => dettagli,
      _ when principale.toLowerCase().contains(dettagli.toLowerCase()) => principale,
      _ => '$principale - $dettagli',
    };
    final valuta = v(CampoEstratto.valuta);
    final controparte = v(CampoEstratto.controparte);
    lette.add((
      numero: numero,
      celle: r,
      data: data,
      importo: importo,
      descrizione: descrizione,
      saldo: importoDaCella(v(CampoEstratto.saldo)),
      valuta: _eValuta(valuta) ? valuta.toUpperCase() : valutaPredefinita,
      controparte: controparte.isEmpty ? null : controparte,
    ));
  }

  // molte banche mettono prima i movimenti piu' recenti: il numero di riga deve
  // seguire l'ordine dei movimenti (serve per il saldo di partenza)
  var decrescente = false;
  if (lette.length >= 2) {
    var avanti = 0, indietro = 0;
    for (var i = 1; i < lette.length; i++) {
      final a = lette[i - 1], b = lette[i];
      if (a.saldo == null || b.saldo == null) continue;
      if (a.saldo! + b.importo == b.saldo) avanti++;
      if (b.saldo! + a.importo == a.saldo) indietro++;
    }
    if (avanti != indietro) {
      decrescente = indietro > avanti;
    } else {
      decrescente = lette.first.data.isAfter(lette.last.data);
    }
  }

  final movimenti = <MovimentoProposto>[];
  final occorrenze = <String, int>{};
  for (var i = 0; i < lette.length; i++) {
    final l = lette[i];
    final testo = '${l.descrizione} ${l.controparte ?? ''}';
    final uscita = l.importo < 0;
    final riga = RigaRevolut(
      numeroRiga: decrescente ? lette.length - i : i + 1,
      tipoRevolut: uscita && _prelievo.hasMatch(testo)
          ? 'ATM'
          : (_carta.hasMatch(testo) ? 'CARD_PAYMENT' : 'TRANSFER'),
      prodotto: 'Current',
      dataInizio: l.data,
      dataCompletamento: l.data,
      descrizione: l.descrizione,
      importoCent: l.importo,
      commissioneCent: 0,
      valuta: l.valuta,
      stato: 'COMPLETED',
      saldoCent: l.saldo,
    );
    String? collegato = l.controparte == null ? null : propri[_nomeProprio(l.controparte!)];
    if (collegato == null) {
      final d = _nomeProprio(l.descrizione);
      for (final e in propri.entries) {
        if (e.key.isNotEmpty && d.contains(e.key)) collegato = e.value;
      }
    }
    final salvadanaio = _salvadanaio.hasMatch(testo);
    final TipoMovimento tipo;
    if (collegato != null || salvadanaio || _giroconto.hasMatch(l.descrizione)) {
      tipo = TipoMovimento.giroconto;
    } else if (!uscita && _rimborso.hasMatch(testo)) {
      tipo = TipoMovimento.rimborso;
    } else {
      tipo = uscita ? TipoMovimento.uscita : TipoMovimento.entrata;
    }
    // l'impronta usa la riga com'e' nel file: cambiare la mappatura non crea doppioni
    final base = [
      l.data.year,
      l.data.month,
      l.data.day,
      l.importo,
      for (final c in l.celle) c.trim(),
    ].join('|');
    final volte = occorrenze.update(base, (v) => v + 1, ifAbsent: () => 1);
    final controparte = l.controparte ?? estraiControparte(riga);
    movimenti.add(
      MovimentoProposto(
        riga: riga,
        tipo: tipo,
        data: l.data,
        importoCent: l.importo,
        valuta: l.valuta,
        descrizione: l.descrizione,
        importHash: 'csv:${sha256.convert(utf8.encode('$base|$volte')).toString().substring(0, 32)}',
        versoSalvadanaio: salvadanaio,
        controparte: controparte,
        contoProprioCollegato: collegato,
        probabileContoCointestato: controparte != null && controparte.contains(' & '),
      ),
    );
  }
  return EsitoImportRevolut(movimenti, scartate, t.righe.length);
}
