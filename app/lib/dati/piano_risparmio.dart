import 'package:fondi_core/fondi_core.dart';

import 'accantonamenti.dart';
import 'archivio.dart';
import 'piani.dart';
import 'scadenze.dart';
import 'viaggi.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Conti con i soldi di tutti i giorni e conti di risparmio (come per il fondo emergenza).
const _tipiCorrenti = {'corrente', 'carta_prepagata', 'contanti', 'wallet'};
const _tipiRisparmio = {'risparmio', 'salvadanaio'};

/// Conti dove i soldi spostati contano come messi da parte.
const _tipiDaParte = {'risparmio', 'salvadanaio', 'investimenti'};

/// Il piano del mese per ogni intensita', con quella scelta su questo dispositivo.
class PianiRisparmio {
  const PianiRisparmio({
    required this.scelta,
    required this.perIntensita,
    required this.datiSufficienti,
    this.stipendioIl,
    this.abitualiManuali = false,
  });

  final IntensitaRisparmio scelta;

  /// Le entrate di un mese normale le ha scritte la persona (non calcolate).
  final bool abitualiManuali;
  final Map<IntensitaRisparmio, PianoRisparmio> perIntensita;

  /// Almeno un mese intero con entrate e spese.
  final bool datiSufficienti;

  /// Giorno in cui e' arrivato lo stipendio questo mese (null se non ancora).
  final DateTime? stipendioIl;

  PianoRisparmio get piano => perIntensita[scelta]!;
}

/// Legge dal database i dati del piano di risparmio del mese in corso: entrate
/// vere e attese, spese necessarie, spese annuali da accantonare, fondo
/// emergenza, obiettivi e quanto e' gia' stato messo da parte.
class ArchivioPianoRisparmio {
  ArchivioPianoRisparmio(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static const _chiave = 'intensita_risparmio';

  /// Si aggiorna a ogni movimento, scadenza, obiettivo o cambio di intensita'.
  Stream<PianiRisparmio> osserva() => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {
          'transactions',
          'transaction_splits',
          'accounts',
          'recurrences',
          'categories',
          'goals',
          'goal_contributions',
          'impostazioni',
          'trips',
          'transaction_tags',
        },
      )
      .asyncMap((_) => calcola());

  Future<PianiRisparmio> calcola() async {
    final (dati, sufficienti) = await leggiDati();
    final mesiFondo = await archivio.fondoEmergenza.mesiScelti();
    return PianiRisparmio(
      scelta: await intensita(),
      datiSufficienti: sufficienti,
      stipendioIl: await stipendioDelMese(dati.entrateAbitualiCent),
      abitualiManuali: await entrateAbitualiScritte() != null,
      perIntensita: {
        for (final i in IntensitaRisparmio.values)
          i: calcolaPianoRisparmio(dati, intensita: i, mesiFondo: mesiFondo),
      },
    );
  }

  /// Mesi del fondo emergenza su misura (null: quelli dell'intensita').
  Future<int?> mesiFondo() => archivio.fondoEmergenza.mesiScelti();

  /// Primo giorno del mese con lo stipendio: un'entrata collegata a una scadenza
  /// "stipendio", nella categoria del lavoro o grande almeno meta' delle entrate abituali.
  Future<DateTime?> stipendioDelMese(int entrateAbitualiCent) async {
    final adesso = oggi();
    final r = await archivio.db.get(
      '''
      SELECT MIN(t.data) AS data FROM transactions t
      LEFT JOIN recurrences r ON r.id = t.recurrence_id
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'entrata'
        AND t.data >= ? AND t.data < ?
        AND (r.tipo = 'stipendio' OR c.chiave LIKE 'entrata.lavoro.%' OR t.importo_cent >= ?)
    ''',
      [
        _data(DateTime(adesso.year, adesso.month)),
        _data(DateTime(adesso.year, adesso.month + 1)),
        entrateAbitualiCent > 0 ? (entrateAbitualiCent + 1) ~/ 2 : 1 << 52,
      ],
    );
    return DateTime.tryParse(r['data'] as String? ?? '');
  }

  /// Avvisi "prima i risparmi" del mese in corso.
  Future<List<Avviso>> avvisi() async {
    final p = await calcola();
    if (!p.datiSufficienti) return const [];
    return avvisiPianoRisparmio(p.piano, stipendio: p.stipendioIl, oggi: oggi());
  }

  /// Conti che si aggiornano dalla banca o dagli estratti: un trasferimento
  /// segnato a mano finirebbe doppio quando arriva quello vero.
  Future<Set<String>> contiDallaBanca() async => {
    for (final r in await archivio.db.getAll(
      'SELECT DISTINCT account_id FROM transactions '
      'WHERE deleted_at IS NULL AND (import_hash IS NOT NULL OR import_batch_id IS NOT NULL)',
    ))
      r['account_id'] as String,
  };

  static const _contoDa = 'piano_conto_da';
  static const _contoA = 'piano_conto_risparmi';

  /// Ultimi conti scelti per spostare i risparmi (da, verso).
  Future<(String?, String?)> contiScelti() async {
    Future<String?> leggi(String k) async =>
        (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [k]))?['valore']
            as String?;
    return (await leggi(_contoDa), await leggi(_contoA));
  }

  Future<void> ricordaConti(String da, String a) => archivio.db.writeTransaction((tx) async {
    for (final (k, v) in [(_contoDa, da), (_contoA, a)]) {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [k]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [k, v]);
    }
  });

  /// Intensita' scelta (di default la piu' forte).
  Future<IntensitaRisparmio> intensita() async => IntensitaRisparmio.daNome(
    (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiave]))?['valore']
        as String?,
  );

  Future<void> scegliIntensita(IntensitaRisparmio i) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiave, i.name]);
  });

  static const _chiaveAbituali = 'entrate_abituali';

  /// Entrate di un mese normale scritte dalla persona (null = calcolate dall'app).
  Future<int?> entrateAbitualiScritte() async {
    final v = (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
      _chiaveAbituali,
    ]))?['valore'];
    final cent = int.tryParse('${v ?? ''}');
    return cent != null && cent > 0 ? cent : null;
  }

  /// Scrive le entrate di un mese normale (null = torna al calcolo automatico).
  Future<void> scriviEntrateAbituali(int? cent) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveAbituali]);
    if (cent != null && cent > 0) {
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiaveAbituali, '$cent']);
    }
  });

  /// Entrate di un mese normale: quelle scritte dalla persona, altrimenti
  /// [entrateNormali] sulle entrate per mese ("YYYY-MM") degli ultimi mesi.
  /// Le usano il piano di risparmio, il simulatore e la salute finanziaria,
  /// cosi' raccontano tutti lo stesso mese.
  Future<int> entrateAbituali(Map<String, int> entratePerMese, {required String meseCorrente}) async =>
      await entrateAbitualiScritte() ??
      entrateNormali(entratePerMese, meseCorrente: meseCorrente, meseParziale: await archivio.meseParziale());

  /// Entrate di un mese normale dai mesi passati: con almeno 6 mesi la mediana
  /// (una tredicesima non la sposta), con meno la media, come in Analisi (la
  /// mediana di 2-3 mesi diversi tra loro inganna). Il mese in corso non conta,
  /// e nemmeno il primo mese cominciato a meta' ([meseParziale]) se ce ne sono altri.
  static int entrateNormali(
    Map<String, int> entratePerMese, {
    required String meseCorrente,
    String? meseParziale,
  }) {
    var passate = [
      for (final e in entratePerMese.entries)
        if (e.key != meseCorrente && e.value > 0) (e.key, e.value),
    ];
    if (passate.length > 1) passate = [...passate.where((p) => p.$1 != meseParziale)];
    final importi = [for (final p in passate) p.$2]..sort();
    return importi.isEmpty
        ? 0
        : importi.length < 6
        ? importi.fold<int>(0, (t, v) => t + v) ~/ importi.length
        : importi.length.isOdd
        ? importi[importi.length ~/ 2]
        : (importi[importi.length ~/ 2 - 1] + importi[importi.length ~/ 2]) ~/ 2;
  }

  /// I dati del mese in corso e se bastano per un piano.
  Future<(DatiPianoRisparmio, bool)> leggiDati() async {
    final adesso = oggi();
    final oggiG = DateTime(adesso.year, adesso.month, adesso.day);
    final mese = DateTime(adesso.year, adesso.month);
    final meseDopo = DateTime(adesso.year, adesso.month + 1);
    final da = DateTime(adesso.year, adesso.month - 6);
    final db = archivio.db;

    final scadenze = await ArchivioScadenze(db, utenteId: archivio.utenteId, oggi: oggi).elenco();
    final viaggi = await ArchivioViaggi(archivio, oggi: oggi).previsti();
    final accantonamenti = ArchivioAccantonamenti(archivio, oggi: oggi).calcola(scadenze, viaggi: viaggi);

    // entrate abituali: mediana dei mesi interi con entrate (una tredicesima non la sposta)
    final totali = {
      for (final x in await db.getAll(
        '''
        SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
        FROM transactions t
        $sqlUnioneCategorie
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
        GROUP BY mese
      ''',
        [_data(da), _data(meseDopo)],
      ))
        x['mese'] as String: totaliDaRiga(x),
    };
    final chiaveMese = _data(mese).substring(0, 7);
    final abituali = await entrateAbituali({
      for (final e in totali.entries) e.key: e.value.entrateCent,
    }, meseCorrente: chiaveMese);

    // entrate del mese: arrivate piu' quelle fisse ancora attese (non quelle in ritardo,
    // che spesso sono gia' arrivate senza essere collegate)
    final questo = totali[chiaveMese];
    final attese = Previsione.calcola(
      oggi: oggiG,
      al: DateTime(meseDopo.year, meseDopo.month, 0),
      saldoOggiCent: 0,
      scadenze: [
        for (final s in scadenze)
          if (s.entrata) s.prevista,
      ],
    ).voci.where((v) => v.importoCent > 0 && !v.inRitardo).fold<int>(0, (t, v) => t + v.importoCent);
    final stimate = (questo?.entrateCent ?? 0) + attese;
    // finche' il mese non e' finito le entrate senza scadenza possono ancora arrivare
    final entrateMese = stimate > abituali ? stimate : abituali;

    // spese necessarie al mese (essenziali, importanti e non classificate), senza
    // le spese annuali che il piano accantona a parte
    final accantonate = {for (final v in accantonamenti.voci) v.spesa.id};
    final perMese = <String, int>{};
    var desideriTotali = 0;
    final conSpese = <String>{};
    for (final x in await db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese, t.recurrence_id,
        -SUM(CASE WHEN c.id IS NULL OR COALESCE(c.necessita, p.necessita) IN ('essenziale', 'importante')
          THEN COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END) AS necessarie,
        -SUM(CASE WHEN COALESCE(c.necessita, p.necessita) = 'discrezionale'
          THEN COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END) AS desideri
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
        AND t.data >= ? AND t.data < ? AND COALESCE(c.conta_come_spesa, 1) = 1
      GROUP BY mese, t.recurrence_id
    ''',
      [_data(da), _data(mese)],
    )) {
      final m = x['mese'] as String;
      conSpese.add(m);
      if (accantonate.contains(x['recurrence_id'])) continue;
      desideriTotali += x['desideri'] as int;
      perMese.update(m, (v) => v + (x['necessarie'] as int), ifAbsent: () => x['necessarie'] as int);
    }
    final necessita = conSpese.isEmpty
        ? 0
        : conSpese.fold<int>(0, (t, m) => t + (perMese[m] ?? 0)) ~/ conSpese.length;
    final desideriMedi = conSpese.isEmpty ? 0 : desideriTotali ~/ conSpese.length;

    // fondo emergenza di oggi: conti di tutti i giorni (se in positivo) e risparmi
    final conti = await archivio.conti().first;
    int somma(Set<String> tipi) =>
        conti.where((c) => tipi.contains(c.tipo)).fold(0, (t, c) => t + c.saldoCent);
    final correnti = somma(_tipiCorrenti);
    // i salvadanai degli obiettivi (vacanze, auto) non sono fondo di emergenza
    final perObiettivi = await contiPerObiettivi(archivio);
    final risparmi = conti
        .where((c) => _tipiRisparmio.contains(c.tipo) && !perObiettivi.contains(c.id))
        .fold<int>(0, (t, c) => t + c.saldoCent);
    final liquidi = (correnti < 0 ? 0 : correnti) + risparmi;

    // obiettivi con una data, non ancora raggiunti
    final obiettivi = await ArchivioPiani(archivio, oggi: oggi).elencoObiettivi();

    // gia' messo da parte nel mese: verso conti di risparmio o investimenti, nella
    // categoria Risparmio e investimenti, versamenti agli obiettivi senza conto
    final versoRisparmi =
        (await db.get(
              '''
      SELECT COALESCE(SUM(t.importo_cent), 0) AS totale
      FROM transactions t JOIN accounts a ON a.id = t.account_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'giroconto'
        AND a.tipo IN (${_tipiDaParte.map((_) => '?').join(', ')})
        AND COALESCE(t.descrizione, '') <> ? AND t.data >= ? AND t.data < ?
    ''',
              [..._tipiDaParte, descrizioneAggiornamentoValore, _data(mese), _data(meseDopo)],
            ))['totale']
            as int;
    final versamenti =
        (await db.get(
              '''
      SELECT COALESCE(SUM(v.importo_cent), 0) AS totale
      FROM goal_contributions v JOIN goals g ON g.id = v.goal_id
      WHERE v.deleted_at IS NULL AND g.deleted_at IS NULL AND g.account_id IS NULL
        AND COALESCE(v.data, substr(v.created_at, 1, 10)) >= ?
        AND COALESCE(v.data, substr(v.created_at, 1, 10)) < ?
    ''',
              [_data(mese), _data(meseDopo)],
            ))['totale']
            as int;

    // desideri gia' spesi nel mese
    final desideri =
        (await db.get(
              '''
      SELECT COALESCE(-SUM(COALESCE(s.importo_cent, t.importo_cent)), 0) AS totale
      FROM transactions t
      JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      JOIN categories c ON c.id = s.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
        AND COALESCE(c.necessita, p.necessita) = 'discrezionale' AND COALESCE(c.conta_come_spesa, 1) = 1
        AND t.data >= ? AND t.data < ?
    ''',
              [_data(mese), _data(meseDopo)],
            ))['totale']
            as int;

    final dati = DatiPianoRisparmio(
      mese: mese,
      oggi: oggiG,
      entrateMeseCent: entrateMese,
      entrateAbitualiCent: abituali,
      necessitaCent: necessita,
      accantonamentiCent: accantonamenti.mensileCent,
      liquidiCent: liquidi,
      obiettivi: [
        for (final o in obiettivi)
          if (o.andamento.alMeseCent case final alMese? when alMese > 0 && !o.andamento.scaduto)
            ObiettivoPiano(nome: o.nome, alMeseCent: alMese, scadenza: o.scadenza),
      ],
      fondoComeObiettivo: obiettivi.any((o) => obiettivoFondoEmergenza(o.nome)),
      messoDaParteCent: versoRisparmi + (questo?.accantonatoCent ?? 0) + versamenti,
      desideriSpesiCent: desideri,
      desideriMediCent: desideriMedi,
    );
    return (dati, abituali > 0 && conSpese.isNotEmpty);
  }
}
