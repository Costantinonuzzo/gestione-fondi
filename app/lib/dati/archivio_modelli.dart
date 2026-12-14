part of 'archivio.dart';

class Spazio {
  Spazio(this.id, this.nome, this.tipo, this.ownerId);
  final String id;
  final String nome;
  final String tipo; // personale | condiviso
  final String? ownerId;
  bool get condiviso => tipo == 'condiviso';
}

/// Cosa mostrano Cruscotto e Movimenti: tutti i conti, solo quelli personali
/// di chi usa l'app (gli altri non arrivano mai sul suo dispositivo) o solo
/// quelli dello spazio di coppia.
enum Sezione {
  tutto(null, 'Tutto'),
  personale('personale', 'Personale'),
  coppia('condiviso', 'Coppia');

  const Sezione(this.tipoSpazio, this.nome);

  /// Tipo di spazio da mostrare (null = tutti).
  final String? tipoSpazio;
  final String nome;
}

class Conto {
  Conto({
    required this.id,
    required this.spaceId,
    required this.nome,
    required this.tipo,
    required this.saldoCent,
    required this.spazioCondiviso,
    this.istituto,
  });
  final String id;
  final String spaceId;
  final String nome;
  final String tipo;
  final String? istituto;
  final int saldoCent;
  final bool spazioCondiviso;
}

/// Descrizione dei movimenti che aggiornano il valore di un bene o di un debito.
const descrizioneAggiornamentoValore = 'Aggiornamento del valore';

/// Giroconto scritto dall'app quando si aggiornano i prezzi dei titoli (investimenti.dart).
const descrizioneAggiornamentoPrezzi = 'Aggiornamento dei prezzi';

/// Giroconto scritto dall'app per allineare un deposito al saldo letto in banca.
const descrizioneAllineamentoBanca = 'Allineamento al saldo della banca';

/// Giroconto scritto dall'app quando si contano i contanti.
const descrizioneConteggioContanti = 'Conteggio dei contanti';

/// Le descrizioni dei giroconti "a una gamba" con cui l'app corregge un saldo: non sono
/// soldi messi da parte, e le somme dei risparmi li saltano (vedi [sqlSenzaCorrezioniSaldo]).
const descrizioniCorrezioneSaldo = [
  descrizioneAggiornamentoValore,
  descrizioneAggiornamentoPrezzi,
  descrizioneAllineamentoBanca,
  descrizioneConteggioContanti,
];

/// Frammento SQL `COALESCE(t.descrizione, '') NOT IN (?, ?, ...)`: tra i parametri vanno
/// passate, nello stesso punto, le [descrizioniCorrezioneSaldo].
String sqlSenzaCorrezioniSaldo([String alias = 't']) =>
    "COALESCE($alias.descrizione, '') NOT IN (${descrizioniCorrezioneSaldo.map((_) => '?').join(', ')})";

class VoceMovimento {
  VoceMovimento({
    required this.id,
    required this.data,
    required this.descrizione,
    required this.importoCent,
    required this.tipo,
    required this.conto,
    required this.categorie,
    this.spaceId = '',
    this.accountId = '',
    this.note,
    this.categoryId,
    this.numeroSplit = 0,
    this.categoryIds = const [],
    this.etichette = const [],
    this.numeroScontrini = 0,
    this.manuale = false,
    this.girocontoId,
    this.inAttesa = false,
  });
  final String id;
  final DateTime data;
  final String descrizione;
  final int importoCent;
  final String tipo;
  final String conto;
  final String categorie;
  final String spaceId;
  final String accountId;
  final String? note;

  /// Categoria (se il movimento ha una sola riga di categoria).
  final String? categoryId;
  final int numeroSplit;

  /// Categorie di tutte le righe del movimento.
  final List<String> categoryIds;

  /// Nomi delle etichette.
  final List<String> etichette;

  /// Foto o PDF di scontrini allegati.
  final int numeroScontrini;

  /// Inserito a mano (non da un estratto o dalla banca): si puo' modificare ed eliminare.
  final bool manuale;

  /// Stesso valore sulle due gambe di un trasferimento tra conti.
  final String? girocontoId;

  /// La banca non l'ha ancora contabilizzato: conta gia' nel saldo, come su
  /// Revolut, e sparisce se il pagamento non va a buon fine.
  final bool inAttesa;

  bool get giroconto => tipo == 'giroconto';
  bool get daCategorizzare => !giroconto && (categoryId == null || categorieDaSmistare.contains(categoryId));
}

/// Categorie assegnate in automatico che l'utente dovrebbe ancora rivedere.
final categorieDaSmistare = {
  idCategoria(CategoriePredefinite.daCategorizzare),
  idCategoria(CategoriePredefinite.entrataVaria),
};

class Categoria {
  Categoria({
    required this.id,
    required this.parentId,
    required this.livello,
    required this.tipo,
    required this.nome,
    this.chiave,
    this.icona,
    this.colore,
    this.spaceId,
  });
  final String id;
  final String? parentId;
  final int livello;
  final String tipo; // spesa | entrata
  final String nome;
  final String? chiave;
  final String? icona;
  final String? colore;
  final String? spaceId;
}

/// Albero delle categorie, con percorso leggibile ("Casa › Utenze › Gas").
class AlberoCategorie {
  AlberoCategorie(List<Categoria> tutte) : perId = {for (final c in tutte) c.id: c} {
    for (final c in tutte) {
      (figli[c.parentId] ??= []).add(c);
    }
  }

  final Map<String, Categoria> perId;
  final Map<String?, List<Categoria>> figli = {};

  List<Categoria> radici(String tipo) => [
    for (final c in figli[null] ?? const <Categoria>[])
      if (c.tipo == tipo) c,
  ];
  List<Categoria> figliDi(String id) => figli[id] ?? const [];

  /// Categorie assegnabili: le foglie (sottocategorie, o categorie senza sottocategorie).
  List<Categoria> foglie(String tipo) => [
    for (final c in perId.values)
      if (c.tipo == tipo && c.livello > 1 && figliDi(c.id).isEmpty) c,
  ];

  List<Categoria> percorso(String id) {
    final r = <Categoria>[];
    var c = perId[id];
    while (c != null) {
      r.insert(0, c);
      c = c.parentId == null ? null : perId[c.parentId];
    }
    return r;
  }

  String nomeCompleto(String id) => percorso(id).map((c) => c.nome).join(' › ');
}

/// Risultato di "applica a tutti i simili".
class EsitoRegola {
  EsitoRegola(this.regola, this.aggiornati);
  final Regola regola;
  final int aggiornati;
}

/// Risultato del salvataggio di un import.
/// Esito della sostituzione dell'estratto conto con i movimenti della banca.
class EsitoSostituzione {
  const EsitoSostituzione({
    required this.tolti,
    required this.abbinati,
    required this.salvataggio,
    required this.saldoAllineato,
  });

  /// Movimenti dell'estratto tolti.
  final int tolti;

  /// Movimenti della banca che hanno preso categoria, etichette e scontrini di quelli tolti.
  final int abbinati;
  final EsitoSalvataggio salvataggio;
  final bool saldoAllineato;
}

/// Dati di un conto da modificare.
class DatiConto {
  const DatiConto({
    required this.nome,
    required this.tipo,
    required this.istituto,
    required this.saldoInizialeCent,
    required this.dataSaldoIniziale,
    required this.archiviato,
    required this.movimenti,
    this.contoPadreId,
  });
  final String nome;
  final String tipo;
  final String? istituto;
  final int saldoInizialeCent;
  final DateTime dataSaldoIniziale;
  final bool archiviato;
  final int movimenti;

  /// Conto principale da cui si riempie (conto deposito, salvadanaio).
  final String? contoPadreId;
}

class EsitoSalvataggio {
  EsitoSalvataggio({
    required this.importati,
    required this.giaPresenti,
    required this.senzaConto,
    required this.saldiImpostati,
    this.categorizzati = 0,
    this.collegatiScadenze = 0,
    this.inAttesa = 0,
    this.confermati = 0,
    this.rientrati = 0,
  });

  /// Movimenti nuovi ancora in attesa alla banca (contano gia' nel saldo).
  final int inAttesa;

  /// Movimenti in attesa che la banca ha contabilizzato.
  final int confermati;

  /// Movimenti in attesa spariti dalla banca senza essere contabilizzati
  /// (pagamento non andato a buon fine): tolti, i soldi rientrano.
  final int rientrati;

  /// Movimenti riconosciuti come pagamenti di una scadenza.
  final int collegatiScadenze;
  final int importati;

  /// Movimenti a cui una regola ha gia' dato la categoria.
  final int categorizzati;
  final int giaPresenti;
  final int senzaConto;

  /// Conti nuovi il cui saldo di partenza e' stato preso dall'estratto.
  final int saldiImpostati;
}

class TotaliMese {
  TotaliMese(this.entrateCent, this.usciteCent, {this.accantonatoCent = 0});
  final int entrateCent;

  /// Spese vere: senza i soldi messi da parte e senza le rettifiche di saldo.
  final int usciteCent;

  /// Versamenti verso risparmi e investimenti (salvadanaio, conto deposito, PAC...):
  /// escono dal conto ma restano tuoi, quindi non sono spese.
  final int accantonatoCent;

  /// Quanto resta delle entrate dopo le spese (comprende i soldi messi da parte).
  int get risparmioCent => entrateCent - usciteCent;
}

/// Somme di entrate, spese vere e soldi messi da parte, divisioni comprese.
/// Le categorie che non contano come spesa (risparmi, investimenti, rettifica
/// del saldo) restano fuori dalle uscite, come nei resoconti Excel e PDF.
/// Va usato con [sqlUnioneCategorie] e l'alias `t` per i movimenti.
const sqlTotali = '''
  COALESCE(SUM(CASE WHEN t.tipo = 'entrata' THEN COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0)
    AS entrate,
  COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') AND COALESCE(c.conta_come_spesa, 1) = 1
    THEN -COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0) AS uscite,
  COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') AND COALESCE(c.conta_come_spesa, 1) = 0
    AND COALESCE(c.chiave, '') <> 'spesa.altro.varie.rettifica_saldo'
    THEN -COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0) AS accantonato
''';

/// Le suddivisioni attive del movimento `t`, come `LEFT JOIN transaction_splits s
/// ON s.transaction_id = t.id AND s.deleted_at IS NULL`, ma scritto perche' SQLite
/// usi l'indice: sul lato destro di un LEFT JOIN non riesce a usare l'indice
/// sull'espressione della vista di PowerSync e scorre tutte le suddivisioni per
/// ogni movimento (con dieci anni di dati l'analisi ci metteva due minuti);
/// con la tabella di PowerSync e la stessa espressione dell'indice fa una ricerca
/// puntuale, e il secondo join sull'id da' le colonne con i tipi giusti.
/// Il movimento deve chiamarsi `t`; le colonne della suddivisione sono `s.*`.
const leftJoinSplits = '''
  LEFT JOIN ps_data__transaction_splits sj
    ON CAST(json_extract(sj.data, '\$.transaction_id') AS TEXT) = t.id
   AND json_extract(sj.data, '\$.deleted_at') IS NULL
  LEFT JOIN transaction_splits s ON s.id = sj.id''';

/// Divisioni e categorie dei movimenti, per [sqlTotali].
const sqlUnioneCategorie =
    '''
  $leftJoinSplits
  LEFT JOIN categories c ON c.id = s.category_id
''';

/// [TotaliMese] da una riga con le colonne di [sqlTotali].
TotaliMese totaliDaRiga(Map<String, Object?> r) => TotaliMese(
  r['entrate'] as int? ?? 0,
  r['uscite'] as int? ?? 0,
  accantonatoCent: r['accantonato'] as int? ?? 0,
);

/// Letture e scritture sul database locale. Ogni scrittura finisce nella coda
/// di invio di PowerSync e da li' a Supabase e agli altri dispositivi.
