// Anni di movimenti INVENTATI di una famiglia, su tutti i settori del catalogo
// (`vociSettori`): stipendio e mensilita' extra, un pagamento abituale per ogni
// voce con la sua frequenza e un fornitore di esempio, bollette che seguono le
// stagioni, rincari a gennaio, spese variabili di ogni giorno, prelievi di
// contanti, giroconti al deposito e al conto in comune, acquisti a rate.
// Niente di tutto questo viene da una banca o da una persona vera.
//
// I dati finiscono in un database SQLite temporaneo del test, che viene
// cancellato alla fine: non toccano l'app installata ne' Supabase.
import 'dart:io';
import 'dart:math' as math;

import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:powersync/powersync.dart';
import 'package:uuid/uuid.dart';

const utenteProva = '11111111-1111-1111-1111-111111111111';
const spazioPersonaleProva = '99999999-0000-0000-0000-000000000001';

/// Una voce del catalogo come e' stata generata: con che descrizione, su che
/// conto, in che date, e se il riconoscimento delle scadenze dovrebbe trovarla.
class VoceGenerata {
  VoceGenerata(this.voce, {required this.descrizione, required this.contoId, required this.spaceId});

  final VoceSettore voce;
  final String descrizione;
  final String contoId;
  final String spaceId;
  final date = <DateTime>[];

  /// Importi generati (valore assoluto), nello stesso ordine di [date].
  final importi = <int>[];

  /// Ultimo importo generato, con segno.
  int ultimoImportoCent = 0;

  /// E' un giroconto (risparmio): non e' una spesa e il riconoscimento non lo guarda.
  bool giroconto = false;

  /// Il riconoscimento automatico delle scadenze dovrebbe proporla, con le sue
  /// regole (almeno 2-4 pagamenti negli ultimi 25 mesi, importi entro il 35%).
  bool attesaProposta = false;

  /// Perche' non ci si aspetta la proposta (per il rapporto).
  String? motivoNonAttesa;
}

/// Quello che il generatore ha creato, per controllare i conti dell'app.
class DatiGenerati {
  DatiGenerati({
    required this.anni,
    required this.inizio,
    required this.oggi,
    required this.personale,
    required this.coppia,
    required this.conti,
    required this.voci,
    required this.movimenti,
    required this.saldiAttesi,
    required this.entratePerAnno,
    required this.uscitePerAnno,
    required this.durataInserimento,
  });

  final int anni;
  final DateTime inizio;
  final DateTime oggi;
  final String personale;
  final String coppia;

  /// Conti per nome breve: corrente, contanti, deposito, salvadanaio, carta, comune.
  final Map<String, String> conti;
  final List<VoceGenerata> voci;

  /// Righe inserite in `transactions`.
  final int movimenti;

  /// Saldo che ogni conto deve avere (iniziale + tutti i movimenti), per id.
  final Map<String, int> saldiAttesi;

  /// Totale delle entrate (tipo 'entrata') e delle uscite (tipo 'uscita', in
  /// valore assoluto) di ogni anno, su tutti gli spazi.
  final Map<int, int> entratePerAnno;
  final Map<int, int> uscitePerAnno;
  final Duration durataInserimento;
}

/// Genera [anni] anni di movimenti fino a [oggi] compreso e li inserisce in [db].
Future<DatiGenerati> generaAnni(PowerSyncDatabase db, {required int anni, required DateTime oggi}) async {
  final cronometro = Stopwatch()..start();
  final archivio = Archivio(db, utenteId: () => utenteProva);
  final caso = math.Random(anni * 1009 + 7);
  final giornoOggi = DateTime(oggi.year, oggi.month, oggi.day);
  final inizio = DateTime(oggi.year - anni, oggi.month, 1);

  await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
    spazioPersonaleProva,
    utenteProva,
  ]);
  await caricaCategorieDiProva(db);
  final coppia = await archivio.creaSpazioCondiviso('Casa');

  Future<String> conto(
    String spazio,
    String nome,
    String tipo,
    int saldo, {
    String? istituto,
    String? padre,
  }) => archivio.creaConto(
    spaceId: spazio,
    nome: nome,
    tipo: tipo,
    istituto: istituto,
    saldoInizialeCent: saldo,
    dataSaldoIniziale: inizio,
    contoPadreId: padre,
  );
  final corrente = await conto(
    spazioPersonaleProva,
    'Conto corrente',
    'corrente',
    320000,
    istituto: 'Banca di prova',
  );
  final contanti = await conto(spazioPersonaleProva, 'Contanti', 'contanti', 8000);
  final deposito = await conto(
    spazioPersonaleProva,
    'Deposito',
    'risparmio',
    500000,
    istituto: 'Banca di prova',
    padre: corrente,
  );
  final salvadanaio = await conto(
    spazioPersonaleProva,
    'Salvadanaio viaggi',
    'salvadanaio',
    60000,
    istituto: 'Banca di prova',
    padre: corrente,
  );
  final carta = await conto(
    spazioPersonaleProva,
    'Carta di credito',
    'carta_credito',
    0,
    istituto: 'Banca di prova',
  );
  final comune = await conto(coppia, 'Conto in comune', 'corrente', 150000, istituto: 'Banca di prova');
  final spazioDi = {
    corrente: spazioPersonaleProva,
    contanti: spazioPersonaleProva,
    deposito: spazioPersonaleProva,
    salvadanaio: spazioPersonaleProva,
    carta: spazioPersonaleProva,
    comune: coppia,
  };
  final conti = {
    'corrente': corrente,
    'contanti': contanti,
    'deposito': deposito,
    'salvadanaio': salvadanaio,
    'carta': carta,
    'comune': comune,
  };

  final categorie = _Categorie(db);
  final righe = <_Riga>[];
  final saldi = <String, int>{for (final c in conti.values) c: 0};
  final entratePerAnno = <int, int>{};
  final uscitePerAnno = <int, int>{};
  // quanto e' passato sulla carta di credito in ogni mese (chiave anno*12+mese)
  final sullaCarta = <int, int>{};

  void aggiungi(_Riga r) {
    if (r.data.isAfter(giornoOggi) || r.data.isBefore(inizio)) return;
    righe.add(r);
    saldi[r.conto] = saldi[r.conto]! + r.importoCent;
    if (r.tipo == 'entrata') entratePerAnno[r.data.year] = (entratePerAnno[r.data.year] ?? 0) + r.importoCent;
    if (r.tipo == 'uscita') uscitePerAnno[r.data.year] = (uscitePerAnno[r.data.year] ?? 0) - r.importoCent;
    if (r.conto == carta && r.tipo == 'uscita') {
      final chiave = r.data.year * 12 + r.data.month;
      sullaCarta[chiave] = (sullaCarta[chiave] ?? 0) - r.importoCent;
    }
  }

  /// Inflazione sui prezzi: +3% all'anno dall'inizio.
  double inflazione(DateTime d) => math.pow(1.03, d.year - inizio.year).toDouble();

  // --- le voci del catalogo, una per una ------------------------------------
  final voci = <VoceGenerata>[];
  final descrizioniUsate = <String>{};
  for (final voce in vociSettori) {
    if (_saltate.contains(voce.chiave)) continue;
    final base = _baseEuro[voce.chiave];
    if (base == null) throw StateError('Manca l\'importo di prova per ${voce.chiave}');
    final descrizione = _descrizione(voce, descrizioniUsate);
    final contoId = _contoPer(voce, corrente: corrente, comune: comune, carta: carta, contanti: contanti);
    final g = VoceGenerata(voce, descrizione: descrizione, contoId: contoId, spaceId: spazioDi[contoId]!);
    voci.add(g);
    final entrata = voce.chiave.startsWith('entrate.');
    final frequenza = voce.frequenza;
    final stagione = _stagioni[voce.chiave];
    final stimato = voce.stimato;
    final categoria = voce.categoria == null
        ? null
        : await categorie.id(voce.categoria!) ?? (entrata ? await categorie.cerca('varie') : null);

    for (final data in _date(frequenza, inizio, giornoOggi, caso)) {
      var euro = base * inflazione(data);
      if (!stimato && !entrata) {
        // prezzo fisso che sale a gennaio (abbonamenti, affitti, polizze): arrotondato ai 10 centesimi
        euro = (euro * 10).roundToDouble() / 10;
      }
      if (entrata && voce.chiave == 'entrate.stipendio') {
        euro = base * math.pow(1.025, data.year - inizio.year);
      }
      if (stagione != null) euro *= stagione[data.month - 1];
      if (stimato) {
        // le settimanali devono stare entro il 10% (regola del riconoscimento), inflazione compresa
        final ampiezza = frequenza == Frequenza.settimanale ? 0.03 : 0.12;
        euro *= 1 + (caso.nextDouble() * 2 - 1) * ampiezza;
      }
      var cent = (euro * 100).round();
      if (cent <= 0) cent = 100;
      final importo = entrata ? cent : -cent;
      g.date.add(data);
      g.importi.add(cent);
      g.ultimoImportoCent = importo;
      if (voce.chiave.startsWith('risparmio.') &&
          voce.tipo == 'altro' &&
          _giroconti.containsKey(voce.chiave)) {
        g.giroconto = true;
        final verso = _giroconti[voce.chiave] == 'deposito' ? deposito : salvadanaio;
        final id = const Uuid().v4();
        aggiungi(_Riga(corrente, data, -cent, descrizione, tipo: 'giroconto', giroconto: id));
        aggiungi(_Riga(verso, data, cent, descrizione, tipo: 'giroconto', giroconto: id));
      } else {
        aggiungi(
          _Riga(
            contoId,
            data,
            importo,
            descrizione,
            tipo: entrata ? 'entrata' : 'uscita',
            categoria:
                categoria ??
                idCategoria(
                  entrata ? CategoriePredefinite.entrataVaria : CategoriePredefinite.daCategorizzare,
                ),
          ),
        );
      }
    }
    _valutaAttesa(g, giornoOggi);
  }

  // --- acquisti a rate (Klarna, 3 rate uguali, due volte all'anno) ----------
  // Gli acquisti cadono due e un mese prima del mese di oggi (il 25 e il 5), cosi'
  // in qualunque giorno del mese c'e' un piano a meta' (2 rate su 3) da riconoscere.
  final klarna = voci.firstWhere((v) => v.voce.chiave == 'prestiti.rate');
  final categoriaRate = await categorie.id('spesa.finanza.debiti.finanziamento_a_rate');
  for (var anno = inizio.year; anno <= giornoOggi.year; anno++) {
    for (final (mesePrima, giorno) in [(2, 25), (1, 5)]) {
      final totale = 9000 + caso.nextInt(30) * 1000; // 90-390 euro
      final rata = (totale / 3).round();
      for (var i = 0; i < 3; i++) {
        final data = DateTime(anno, giornoOggi.month - mesePrima + i, giorno);
        if (data.isBefore(inizio) || data.isAfter(giornoOggi)) continue;
        klarna.date.add(data);
        klarna.importi.add(rata);
        klarna.ultimoImportoCent = -rata;
        aggiungi(_Riga(corrente, data, -rata, 'Klarna', tipo: 'uscita', categoria: categoriaRate));
      }
    }
  }
  klarna.attesaProposta = false;
  klarna.motivoNonAttesa = 'acquisto a rate: lo riconosce la pagina Rate, non le scadenze';

  // --- la vita di ogni giorno: spese variabili ------------------------------
  final supermercato = await categorie.cerca('supermercato');
  final ristorante = await categorie.cerca('ristorante');
  final bar = await categorie.cerca('bar_e_colazioni');
  final carburante = await categorie.cerca('carburante');
  final abbigliamento = await categorie.cerca('abbigliamento');
  final farmaci = await categorie.cerca('farmaci');
  final online = await categorie.cerca('acquisti_online') ?? await categorie.cerca('shopping');
  final regali = await categorie.cerca('regali_fatti');
  final hotel = await categorie.cerca('hotel_b_b');
  final treni = await categorie.cerca('treni_viaggio');
  final riparazioni = await categorie.cerca('riparazioni') ?? await categorie.cerca('manutenzione');
  final interessi = await categorie.cerca('interessi_sul_conto');
  final elettrodomestici = await categorie.cerca('elettrodomestici');

  int euro(int min, int max) => (min + caso.nextInt(max - min + 1)) * 100 + caso.nextInt(100);
  int giorno() => 1 + caso.nextInt(28);

  var m = DateTime(inizio.year, inizio.month);
  while (!m.isAfter(giornoOggi)) {
    final inf = inflazione(m);
    int v(int min, int max) => (euro(min, max) * inf).round();
    DateTime d(int giorno) => DateTime(m.year, m.month, giorno);
    final negozi = ['Esselunga', 'Conad', 'Lidl', 'Carrefour'];
    for (var i = 0; i < 7; i++) {
      aggiungi(
        _Riga(
          corrente,
          d(giorno()),
          -v(22, 75),
          negozi[caso.nextInt(4)],
          tipo: 'uscita',
          categoria: supermercato,
        ),
      );
    }
    final locali = ['Pizzeria del Corso', 'Trattoria Al Ponte', 'Sushi Kyoto', 'Osteria del Borgo'];
    for (var i = 0; i < 3; i++) {
      aggiungi(
        _Riga(
          corrente,
          d(giorno()),
          -v(18, 60),
          locali[caso.nextInt(4)],
          tipo: 'uscita',
          categoria: ristorante,
        ),
      );
    }
    for (var i = 0; i < 6; i++) {
      aggiungi(
        _Riga(
          contanti,
          d(giorno()),
          -(150 + caso.nextInt(450)),
          'Bar Centrale',
          tipo: 'uscita',
          categoria: bar,
        ),
      );
    }
    for (var i = 0; i < 2; i++) {
      aggiungi(
        _Riga(contanti, d(giorno()), -v(10, 30), 'Mercato rionale', tipo: 'uscita', categoria: supermercato),
      );
    }
    final stazioni = ['Eni Station', 'Q8', 'IP Matic'];
    for (var i = 0; i < 3; i++) {
      aggiungi(
        _Riga(
          corrente,
          d(giorno()),
          -v(45, 75),
          stazioni[caso.nextInt(3)],
          tipo: 'uscita',
          categoria: carburante,
        ),
      );
    }
    final saldi = m.month == 1 || m.month == 7;
    final vestiti = ['Zara', 'H&M', 'Decathlon', 'OVS'];
    aggiungi(
      _Riga(
        corrente,
        d(giorno()),
        -(v(25, 140) * (saldi ? 1.8 : 1)).round(),
        vestiti[caso.nextInt(4)],
        tipo: 'uscita',
        categoria: abbigliamento,
      ),
    );
    aggiungi(
      _Riga(corrente, d(giorno()), -v(8, 35), 'Farmacia Comunale', tipo: 'uscita', categoria: farmaci),
    );
    for (var i = 0; i < 2; i++) {
      aggiungi(_Riga(carta, d(giorno()), -v(12, 90), 'Amazon', tipo: 'uscita', categoria: online));
    }
    if (m.month == 12) {
      for (var i = 0; i < 4; i++) {
        aggiungi(
          _Riga(
            corrente,
            d(10 + caso.nextInt(12)),
            -v(20, 90),
            'Regalo di Natale',
            tipo: 'uscita',
            categoria: regali,
          ),
        );
      }
    } else if (m.month.isEven) {
      aggiungi(
        _Riga(corrente, d(giorno()), -v(20, 60), 'Regalo di compleanno', tipo: 'uscita', categoria: regali),
      );
    }
    if (m.month == 8) {
      // vacanza dal 5 al 15 agosto
      aggiungi(_Riga(corrente, d(5), -v(480, 900), 'Hotel Riviera', tipo: 'uscita', categoria: hotel));
      aggiungi(_Riga(corrente, d(4), -v(45, 120), 'Trenitalia', tipo: 'uscita', categoria: treni));
      aggiungi(_Riga(corrente, d(15), -v(45, 120), 'Trenitalia', tipo: 'uscita', categoria: treni));
      for (var i = 0; i < 4; i++) {
        aggiungi(
          _Riga(
            corrente,
            d(6 + i * 2),
            -v(30, 80),
            'Ristorante sul mare',
            tipo: 'uscita',
            categoria: ristorante,
          ),
        );
      }
    }
    // in casa
    for (var i = 0; i < 4; i++) {
      aggiungi(
        _Riga(
          comune,
          d(giorno()),
          -v(70, 150),
          'Spesa settimanale Conad',
          tipo: 'uscita',
          categoria: supermercato,
        ),
      );
    }
    for (var i = 0; i < 2; i++) {
      aggiungi(_Riga(comune, d(giorno()), -v(40, 90), 'Cena fuori', tipo: 'uscita', categoria: ristorante));
    }
    if (m.month % 3 == 0) {
      final artigiani = ['Idraulico', 'Elettricista', 'Fabbro'];
      aggiungi(
        _Riga(
          comune,
          d(giorno()),
          -v(60, 300),
          artigiani[caso.nextInt(3)],
          tipo: 'uscita',
          categoria: riparazioni,
        ),
      );
    }
    if (m.month == 6 && m.year % 2 == 0) {
      aggiungi(
        _Riga(comune, d(12), -v(350, 700), 'Lavatrice Euronics', tipo: 'uscita', categoria: elettrodomestici),
      );
    }
    // prelievi, giroconti, quota del partner, saldo della carta, interessi
    for (final g in [6, 20]) {
      final id = const Uuid().v4();
      final cent = (100 + caso.nextInt(3) * 25) * 100;
      aggiungi(_Riga(corrente, d(g), -cent, 'Prelievo bancomat', tipo: 'giroconto', giroconto: id));
      aggiungi(_Riga(contanti, d(g), cent, 'Prelievo bancomat', tipo: 'giroconto', giroconto: id));
    }
    {
      final id = const Uuid().v4();
      aggiungi(_Riga(corrente, d(2), -60000, 'Quota spese di casa', tipo: 'giroconto', giroconto: id));
      aggiungi(_Riga(comune, d(2), 60000, 'Quota spese di casa', tipo: 'giroconto', giroconto: id));
    }
    final mesePrima = DateTime(m.year, m.month - 1);
    final daSaldare = sullaCarta[mesePrima.year * 12 + mesePrima.month];
    if (daSaldare != null && daSaldare > 0) {
      final id = const Uuid().v4();
      aggiungi(
        _Riga(corrente, d(10), -daSaldare, 'Saldo carta di credito', tipo: 'giroconto', giroconto: id),
      );
      aggiungi(_Riga(carta, d(10), daSaldare, 'Saldo carta di credito', tipo: 'giroconto', giroconto: id));
    }
    if (m.month % 3 == 0) {
      aggiungi(
        _Riga(
          deposito,
          DateTime(m.year, m.month + 1, 0),
          3000 + (m.year - inizio.year) * 400,
          'Interessi deposito',
          tipo: 'entrata',
          categoria: interessi,
        ),
      );
    }
    m = DateTime(m.year, m.month + 1);
  }

  // --- inserimento in blocco ------------------------------------------------
  righe.sort((a, b) => a.data.compareTo(b.data));
  final uuid = const Uuid();
  final transazioni = <List<Object?>>[];
  final suddivisioni = <List<Object?>>[];
  for (final r in righe) {
    final id = uuid.v4();
    final spazio = spazioDi[r.conto]!;
    transazioni.add([
      id,
      spazio,
      r.conto,
      r.tipo,
      _data(r.data),
      r.importoCent,
      r.importoCent,
      r.descrizione,
      r.giroconto,
      spazio == spazioPersonaleProva ? utenteProva : null,
      utenteProva,
    ]);
    if (r.tipo != 'giroconto') {
      suddivisioni.add([uuid.v4(), spazio, id, r.categoria, r.importoCent]);
    }
  }
  await db.writeTransaction((tx) async {
    for (final pezzo in _aPezzi(transazioni)) {
      await tx.executeBatch(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, valuta, '
        "importo_eur_cent, descrizione, giroconto_id, pagato_da, created_by) VALUES (?, ?, ?, ?, 'registrato', ?, ?, "
        "'EUR', ?, ?, ?, ?, ?)",
        pezzo,
      );
    }
    for (final pezzo in _aPezzi(suddivisioni)) {
      await tx.executeBatch(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) VALUES (?, ?, ?, ?, ?)',
        pezzo,
      );
    }
  });

  final saldiAttesi = <String, int>{
    corrente: 320000 + saldi[corrente]!,
    contanti: 8000 + saldi[contanti]!,
    deposito: 500000 + saldi[deposito]!,
    salvadanaio: 60000 + saldi[salvadanaio]!,
    carta: saldi[carta]!,
    comune: 150000 + saldi[comune]!,
  };
  cronometro.stop();
  return DatiGenerati(
    anni: anni,
    inizio: inizio,
    oggi: giornoOggi,
    personale: spazioPersonaleProva,
    coppia: coppia,
    conti: conti,
    voci: voci,
    movimenti: righe.length,
    saldiAttesi: saldiAttesi,
    entratePerAnno: entratePerAnno,
    uscitePerAnno: uscitePerAnno,
    durataInserimento: cronometro.elapsed,
  );
}

/// Le categorie vere (dal seed di Supabase), se il file c'e'; altrimenti poche a mano.
Future<void> caricaCategorieDiProva(PowerSyncDatabase db) async {
  final file = File('../supabase/seed/categorie.sql');
  if (file.existsSync()) {
    final testo = file.readAsStringSync();
    final da = testo.indexOf('insert into public.categories');
    final a = testo.indexOf('\non conflict', da);
    if (da >= 0) {
      final sql = testo
          .substring(da, a > da ? a : testo.length)
          .replaceFirst('insert into public.categories', 'INSERT INTO categories')
          .replaceAll(RegExp(r'\btrue\b'), '1')
          .replaceAll(RegExp(r'\bfalse\b'), '0');
      await db.execute(sql);
      return;
    }
  }
  for (final (chiave, parent, livello, tipo, nome) in [
    ('spesa.casa', null, 1, 'spesa', 'Casa'),
    ('spesa.casa.abitazione', 'spesa.casa', 2, 'spesa', 'Abitazione'),
    ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'spesa', 'Affitto'),
    ('spesa.alimentari', null, 1, 'spesa', 'Alimentari'),
    ('spesa.alimentari.spesa', 'spesa.alimentari', 2, 'spesa', 'Spesa'),
    ('spesa.alimentari.spesa.supermercato', 'spesa.alimentari.spesa', 3, 'spesa', 'Supermercato'),
    ('entrata.lavoro', null, 1, 'entrata', 'Lavoro'),
    ('entrata.lavoro.stipendio', 'entrata.lavoro', 2, 'entrata', 'Stipendio'),
    ('entrata.lavoro.stipendio.stipendio', 'entrata.lavoro.stipendio', 3, 'entrata', 'Stipendio'),
  ]) {
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
      [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, tipo, nome, chiave],
    );
  }
}

class _Riga {
  _Riga(
    this.conto,
    this.data,
    this.importoCent,
    this.descrizione, {
    required this.tipo,
    this.categoria,
    this.giroconto,
  });
  final String conto;
  final DateTime data;
  final int importoCent;
  final String descrizione;
  final String tipo;
  final String? categoria;
  final String? giroconto;
}

class _Categorie {
  _Categorie(this.db);
  final PowerSyncDatabase db;
  final _cache = <String, String?>{};

  /// L'id della categoria con esattamente questa chiave.
  Future<String?> id(String chiave) async => _cache[chiave] ??=
      (await db.getOptional('SELECT id FROM categories WHERE chiave = ?', [chiave]))?['id'] as String?;

  /// La categoria piu' specifica la cui chiave finisce con [pezzo] (o lo contiene).
  Future<String?> cerca(String pezzo) async => _cache['~$pezzo'] ??=
      (await db.getOptional(
            'SELECT id FROM categories WHERE chiave LIKE ? OR chiave LIKE ? ORDER BY (chiave LIKE ?) DESC, livello DESC LIMIT 1',
            ['%.$pezzo', '%$pezzo%', '%.$pezzo'],
          ))?['id']
          as String?;
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Iterable<List<T>> _aPezzi<T>(List<T> elenco, [int dimensione = 500]) sync* {
  for (var i = 0; i < elenco.length; i += dimensione) {
    yield elenco.sublist(i, math.min(i + dimensione, elenco.length));
  }
}

/// Le date di una voce tra [inizio] e [fine], secondo la sua frequenza; il
/// giorno (e il mese, per le annuali) sono scelti a caso una volta per voce.
List<DateTime> _date(Frequenza f, DateTime inizio, DateTime fine, math.Random caso) {
  final date = <DateTime>[];
  switch (f.unita) {
    case UnitaFrequenza.settimana:
      var d = inizio.add(Duration(days: caso.nextInt(7)));
      while (!d.isAfter(fine)) {
        date.add(d);
        d = d.add(Duration(days: 7 * f.intervallo));
      }
    case UnitaFrequenza.mese:
      final giorno = 1 + caso.nextInt(28);
      var m = DateTime(inizio.year, inizio.month + caso.nextInt(f.intervallo));
      while (true) {
        final d = DateTime(m.year, m.month, giorno);
        if (d.isAfter(fine)) break;
        if (!d.isBefore(inizio)) date.add(d);
        m = DateTime(m.year, m.month + f.intervallo);
      }
    case UnitaFrequenza.anno:
      final mese = 1 + caso.nextInt(12);
      final giorno = 1 + caso.nextInt(28);
      var anno = inizio.year;
      while (true) {
        final d = DateTime(anno, mese, giorno);
        if (d.isAfter(fine)) break;
        if (!d.isBefore(inizio)) date.add(d);
        anno += f.intervallo;
      }
  }
  return date;
}

/// Applica le regole di `rilevaRicorrenze` alle date generate: la voce va
/// proposta se negli ultimi 25 mesi ci sono abbastanza pagamenti.
void _valutaAttesa(VoceGenerata g, DateTime oggi) {
  if (g.giroconto) {
    g.motivoNonAttesa = 'giroconto tra conti propri, non e\' una spesa';
    return;
  }
  final f = g.voce.frequenza;
  if (f.giorniPeriodo > 380) {
    g.motivoNonAttesa = 'ogni ${f.intervallo} anni: fuori dalle frequenze riconosciute';
    return;
  }
  final dal = DateTime(oggi.year - 2, oggi.month - 1, oggi.day); // la finestra di movimentiStorici
  final serie = [
    for (final d in g.date)
      if (!d.isBefore(dal)) d,
  ];
  if (serie.isEmpty) {
    g.motivoNonAttesa = 'nessun pagamento negli ultimi 13 mesi';
    return;
  }
  final breve = f == Frequenza.settimanale || f == Frequenza.mensile;
  var minimo = f == Frequenza.settimanale ? 4 : (breve && g.voce.stimato ? 3 : 2);
  if (riconosciFornitore(g.descrizione, importoCent: g.ultimoImportoCent) == null) {
    if (!breve && minimo < 3) minimo = 3;
    if (sembraNomeDiPersona(g.descrizione) && minimo < 4) minimo = 4;
  }
  if (serie.length < minimo) {
    g.motivoNonAttesa = '${serie.length} pagamenti in 25 mesi, ne servono $minimo';
    return;
  }
  if (giorniTra(serie.last, oggi) > f.giorniPeriodo * 1.5) {
    g.motivoNonAttesa = 'ultimo pagamento troppo vecchio';
    return;
  }
  final importi = [
    for (final (i, d) in g.date.indexed)
      if (!d.isBefore(dal)) g.importi[i],
  ]..sort();
  final mediano = importi[importi.length ~/ 2];
  final scarto = f == Frequenza.settimanale ? 0.10 : 0.35;
  if (importi.any((i) => (i - mediano).abs() > mediano * scarto)) {
    g.motivoNonAttesa = 'importi che cambiano oltre il ${(scarto * 100).round()}%';
    return;
  }
  if (_stagioni[g.voce.chiave] case final s? when (s.reduce(math.max) / s.reduce(math.min)) > 1.6) {
    g.motivoNonAttesa = 'bolletta che cambia troppo con le stagioni (oltre il 35%)';
    return;
  }
  g.attesaProposta = true;
}

/// Una descrizione da fornitore per la voce: il primo esempio che sembra un
/// marchio, altrimenti il nome della voce. Mai due voci con lo stesso testo.
String _descrizione(VoceSettore voce, Set<String> usate) {
  final candidati = <String>[];
  if (_descrizioniFisse[voce.chiave] case final d?) candidati.add(d);
  if (voce.esempi case final e?) {
    final dopoDuePunti = e.contains(':') ? e.substring(e.indexOf(':') + 1) : e;
    for (final parte in dopoDuePunti.split(RegExp(r',| e | o '))) {
      final p = parte.trim();
      if (p.isEmpty) continue;
      final prima = p[0];
      if (prima.toUpperCase() == prima && prima.toLowerCase() != prima) candidati.add(p);
      if (p.startsWith('ho.')) candidati.add(p);
    }
  }
  candidati.add(voce.nome);
  for (final c in candidati) {
    final testo = normalizzaTesto(c);
    if (testo.isEmpty || usate.contains(testo)) continue;
    usate.add(testo);
    return c;
  }
  final alternativa = '${voce.nome} ${voce.chiave.split('.').first}';
  usate.add(normalizzaTesto(alternativa));
  return alternativa;
}

String _contoPer(
  VoceSettore voce, {
  required String corrente,
  required String comune,
  required String carta,
  required String contanti,
}) {
  final settore = voce.chiave.split('.').first;
  if (voce.chiave == 'figli.paghetta' || voce.chiave == 'sport.parrucchiere') return contanti;
  if (const {'streaming', 'digitale', 'altri_abbonamenti'}.contains(settore)) return carta;
  if (const {'casa', 'utenze', 'servizi_casa', 'figli', 'famiglia', 'animali'}.contains(settore)) {
    return comune;
  }
  if (voce.chiave.startsWith('assicurazioni.') &&
      const {
        'assicurazioni.casa',
        'assicurazioni.incendio',
        'assicurazioni.rc_famiglia',
        'assicurazioni.tutela_legale',
      }.contains(voce.chiave)) {
    return comune;
  }
  if (const {
    'tasse.imu',
    'entrate.affitto',
    'entrate.cointestato',
    'entrate.assegno_unico',
  }.contains(voce.chiave)) {
    return comune;
  }
  return corrente;
}

/// Voci che non hanno senso insieme alle altre di questa famiglia.
const _saltate = {'entrate.pensione', 'entrate.mantenimento', 'entrate.altra'};

/// Voci del settore risparmio che nell'app sono giroconti verso un proprio conto.
const _giroconti = {
  'risparmio.obiettivo': 'salvadanaio',
  'risparmio.salvadanaio': 'salvadanaio',
  'risparmio.deposito': 'deposito',
};

/// Descrizioni scelte a mano dove gli esempi del catalogo non sono un marchio.
const _descrizioniFisse = {
  'casa.affitto': 'Affitto',
  'casa.mutuo': 'Rata mutuo',
  'casa.condominio': 'Spese condominiali',
  'casa.arredamento_rate': 'Rata divano Poltronesofa',
  'utenze.acqua': 'Acquedotto comunale',
  'utenze.tari': 'TARI Comune',
  'utenze.teleriscaldamento': 'Teleriscaldamento A2A Calore',
  'utenze.riscaldamento': 'Pellet Agrizoo',
  'telefonia.internet': 'Fastweb',
  'telefonia.mobile': 'Iliad',
  'telefonia.smartphone': 'Rata smartphone TIM',
  'servizi_casa.caldaia': 'Manutenzione caldaia',
  'veicoli.rata_auto': 'Rata auto Stellantis Financial',
  'veicoli.rc_auto': 'Prima Assicurazioni',
  'veicoli.kasko': 'Polizza kasko Verti',
  'veicoli.revisione': 'Revisione auto',
  'veicoli.tagliando': 'Tagliando officina',
  'veicoli.gomme': 'Cambio gomme',
  'veicoli.garage': 'Affitto box auto',
  'veicoli.ricarica': 'Enel X Way',
  'trasporti.bus_metro': 'Abbonamento ATM',
  'trasporti.treno': 'Abbonamento Trenord',
  'trasporti.sharing': 'BikeMi',
  'assicurazioni.casa': 'Polizza casa Generali',
  'assicurazioni.incendio': 'Polizza incendio UnipolSai',
  'assicurazioni.rc_famiglia': 'RC famiglia Zurich',
  'assicurazioni.tutela_legale': 'Tutela legale ARAG',
  'assicurazioni.vita': 'Polizza vita Allianz',
  'assicurazioni.infortuni': 'Polizza infortuni Generali',
  'assicurazioni.sanitaria': 'UniSalute',
  'assicurazioni.fondo_sanitario': 'Metasalute',
  'assicurazioni.viaggio': 'Heymondo',
  'altri_abbonamenti.prime': 'Amazon Prime',
  'altri_abbonamenti.club': 'Glovo Prime',
  'altri_abbonamenti.associazioni': 'Quota ACI',
  'salute.farmaci': 'Farmacia San Marco',
  'salute.lenti': 'Lenti a contatto Salmoiraghi',
  'salute.visite': 'Dentista studio dentistico',
  'sport.corsi': 'Corso di yoga',
  'figli.attivita': 'Scuola di musica',
  'figli.paghetta': 'Paghetta',
  'famiglia.contributi': 'Contributi INPS colf',
  'famiglia.mantenimento': 'Assegno di mantenimento',
  'famiglia.genitori': 'Aiuto ai genitori',
  'animali.veterinario': 'Veterinario',
  'animali.assicurazione': 'Assicurazione del cane',
  'istruzione.universita': 'Tasse universitarie',
  'tempo_libero.stadio': 'Abbonamento stadio',
  'tempo_libero.cinema': 'UCI Cinemas',
  'tempo_libero.musei': 'Abbonamento musei',
  'tempo_libero.hobby': 'Corso di ceramica',
  'tasse.imu': 'IMU Comune',
  'tasse.canone_rai': 'Canone RAI',
  'tasse.irpef': 'F24 IRPEF',
  'tasse.f24': 'F24 saldo imposte',
  'tasse.bollo_conto': 'Imposta di bollo',
  'tasse.commercialista': 'Commercialista',
  'tasse.caf': 'CAF 730',
  'banca.canone_conto': 'Canone conto',
  'banca.canone_carta': 'Canone carta',
  'prestiti.personale': 'Findomestic',
  'prestiti.quinto': 'Cessione del quinto',
  'prestiti.revolving': 'Carta revolving Compass',
  'prestiti.privati': 'Restituzione prestito privato',
  'risparmio.pac': 'PAC Moneyfarm',
  'risparmio.fondo_pensione': 'Fondo pensione Cometa',
  'risparmio.obiettivo': 'Versamento obiettivo',
  'risparmio.salvadanaio': 'Al salvadanaio',
  'risparmio.deposito': 'Al deposito',
  'lavoro.inps': 'Contributi INPS gestione separata',
  'lavoro.albo': 'Quota ordine professionale',
  'lavoro.coworking': 'Coworking Talent Garden',
  'donazioni.adozione': 'ActionAid',
  'donazioni.ricorrente': 'Emergency',
  'donazioni.quote': 'Quota associativa',
  'entrate.stipendio': 'Stipendio',
  'entrate.tredicesima': 'Tredicesima',
  'entrate.quattordicesima': 'Quattordicesima',
  'entrate.compensi': 'Fattura consulenza',
  'entrate.assegno_unico': 'Assegno unico INPS',
  'entrate.affitto': 'Canone di locazione ricevuto',
  'entrate.cointestato': 'Quota del partner',
  'altro.generica': 'Spesa varia',
};

/// Importo di prova in euro per ogni voce (per pagamento), prima di inflazione e stagioni.
const _baseEuro = <String, double>{
  'casa.affitto': 450,
  'casa.mutuo': 380,
  'casa.condominio': 240,
  'casa.arredamento_rate': 89,
  'utenze.luce': 95,
  'utenze.gas': 110,
  'utenze.acqua': 65,
  'utenze.tari': 145,
  'utenze.teleriscaldamento': 25,
  'utenze.riscaldamento': 300,
  'telefonia.internet': 27.9,
  'telefonia.mobile': 9.99,
  'telefonia.fisso': 19.9,
  'telefonia.smartphone': 32.9,
  'servizi_casa.pulizie': 30,
  'servizi_casa.giardiniere': 40,
  'servizi_casa.allarme': 39.9,
  'servizi_casa.caldaia': 90,
  'veicoli.rata_auto': 190,
  'veicoli.noleggio': 149,
  'veicoli.bollo': 215,
  'veicoli.rc_auto': 480,
  'veicoli.kasko': 200,
  'veicoli.revisione': 78.9,
  'veicoli.tagliando': 250,
  'veicoli.gomme': 90,
  'veicoli.telepass': 18,
  'veicoli.parcheggio': 25,
  'veicoli.garage': 60,
  'veicoli.ricarica': 20,
  'trasporti.bus_metro': 39,
  'trasporti.treno': 45,
  'trasporti.sharing': 12,
  'assicurazioni.casa': 240,
  'assicurazioni.incendio': 120,
  'assicurazioni.rc_famiglia': 90,
  'assicurazioni.tutela_legale': 75,
  'assicurazioni.vita': 360,
  'assicurazioni.infortuni': 180,
  'assicurazioni.sanitaria': 420,
  'assicurazioni.fondo_sanitario': 150,
  'assicurazioni.viaggio': 69,
  'streaming.video': 12.99,
  'streaming.pay_tv': 29.99,
  'streaming.musica': 10.99,
  'streaming.giornali': 9.99,
  'streaming.audiolibri': 9.99,
  'streaming.gaming': 8.99,
  'digitale.cloud': 2.99,
  'digitale.software': 9.99,
  'digitale.ia': 20,
  'digitale.app': 4.99,
  'digitale.sicurezza': 59,
  'digitale.hosting': 49,
  'altri_abbonamenti.prime': 49.9,
  'altri_abbonamenti.club': 5.99,
  'altri_abbonamenti.associazioni': 79,
  'salute.farmaci': 25,
  'salute.lenti': 45,
  'salute.visite': 120,
  'sport.palestra': 39.9,
  'sport.piscina': 25,
  'sport.corsi': 30,
  'sport.parrucchiere': 25,
  'sport.estetista': 35,
  'figli.nido': 180,
  'figli.retta': 100,
  'figli.mensa': 50,
  'figli.baby_sitter': 20,
  'figli.attivita': 55,
  'figli.paghetta': 10,
  'famiglia.colf': 120,
  'famiglia.badante': 200,
  'famiglia.contributi': 150,
  'famiglia.mantenimento': 150,
  'famiglia.genitori': 100,
  'animali.cibo': 45,
  'animali.veterinario': 150,
  'animali.assicurazione': 120,
  'animali.toelettatura': 35,
  'istruzione.universita': 400,
  'istruzione.lingue': 12.99,
  'istruzione.corsi': 19.99,
  'tempo_libero.stadio': 450,
  'tempo_libero.cinema': 14.9,
  'tempo_libero.musei': 35,
  'tempo_libero.hobby': 25,
  'tasse.imu': 320,
  'tasse.canone_rai': 90,
  'tasse.irpef': 300,
  'tasse.f24': 480,
  'tasse.bollo_conto': 8.5,
  'tasse.commercialista': 120,
  'tasse.caf': 50,
  'banca.canone_conto': 15.99,
  'banca.canone_carta': 40,
  'prestiti.personale': 185,
  'prestiti.quinto': 150,
  'prestiti.rate': 0, // generato a parte (Klarna, 3 rate)
  'prestiti.revolving': 60,
  'prestiti.privati': 100,
  'risparmio.pac': 150,
  'risparmio.fondo_pensione': 100,
  'risparmio.obiettivo': 50,
  'risparmio.salvadanaio': 50,
  'risparmio.deposito': 200,
  'lavoro.inps': 400,
  'lavoro.albo': 250,
  'lavoro.coworking': 90,
  'donazioni.adozione': 30,
  'donazioni.ricorrente': 10,
  'donazioni.quote': 50,
  'entrate.stipendio': 2900,
  'entrate.tredicesima': 2200,
  'entrate.quattordicesima': 2200,
  'entrate.compensi': 1100,
  'entrate.assegno_unico': 175,
  'entrate.affitto': 650,
  'entrate.cointestato': 2000,
  'altro.generica': 30,
};

/// Fattore per mese (gennaio-dicembre) delle bollette che seguono le stagioni.
const _stagioni = <String, List<double>>{
  'utenze.gas': [1.3, 1.25, 1.1, 0.9, 0.78, 0.7, 0.7, 0.7, 0.78, 0.95, 1.15, 1.3],
  'utenze.luce': [1.1, 1.05, 1.0, 0.9, 0.9, 1.0, 1.15, 1.15, 1.0, 0.95, 1.0, 1.1],
  'utenze.teleriscaldamento': [1.7, 1.6, 1.2, 0.7, 0.4, 0.4, 0.4, 0.4, 0.5, 0.9, 1.4, 1.7],
};
