import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';
import 'stagionalita.dart';
import 'piani.dart' show contiPerObiettivi;
import 'piano_risparmio.dart' show ArchivioPianoRisparmio;
import 'rate.dart' show ArchivioRate;
import 'viaggi.dart' show ArchivioViaggi;

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Conti con i soldi di tutti i giorni e conti di risparmio (per il fondo emergenza).
const _tipiCorrenti = {'corrente', 'carta_prepagata', 'contanti', 'wallet'};
const _tipiRisparmio = {'risparmio', 'salvadanaio'};

/// Legge dal database i dati per le regole dei consigli e ricorda quelli nascosti.
class ArchivioConsigli {
  ArchivioConsigli(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  /// Consigli non nascosti, dal più importante, aggiornati quando cambiano i dati.
  Stream<List<Consiglio>> consigli() => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {
          'transactions',
          'transaction_splits',
          'accounts',
          'recurrences',
          'categories',
          'insights',
          'saldi_banca',
        },
      )
      .asyncMap((_) => calcola());

  /// Salute finanziaria (punteggio, fondo emergenza, indicatori), aggiornata quando cambiano i dati.
  Stream<SaluteFinanziaria> osservaSalute() => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {
          'transactions',
          'transaction_splits',
          'accounts',
          'recurrences',
          'categories',
          'impostazioni',
        },
      )
      .asyncMap((_) => salute());

  Future<SaluteFinanziaria> salute() async {
    final dati = await leggiDati();
    // prestiti e debiti: conti "prestito" in negativo e rate ancora da pagare
    final debiti = (await archivio.conti().first)
        .where((c) => c.tipo == 'prestito' && c.saldoCent < 0)
        .fold<int>(0, (t, c) => t - c.saldoCent);
    final rate = (await ArchivioRate(archivio, oggi: oggi).inCorso()).residuoCent;
    final s = calcolaSalute(dati, debitiCent: debiti + rate, fondoSuMisura: dati.fondoSuMisura);
    if (s.datiSufficienti) await _registraPunteggio(dati.oggi, s.punteggio);
    return s;
  }

  /// Salute con il punteggio dei mesi passati, per vedere la strada fatta.
  Stream<SaluteConStorico> osservaSaluteConStorico() =>
      osservaSalute().asyncMap((s) async => SaluteConStorico(s, await storicoPunteggio(), oggi: oggi()));

  static const _chiaveStorico = 'salute_storico';

  /// Punteggio per mese ("YYYY-MM" -> 0..100), l'ultimo calcolato in quel mese.
  Future<Map<String, int>> storicoPunteggio() async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiaveStorico]);
    final v = r?['valore'] as String?;
    if (v == null) return const {};
    try {
      final j = jsonDecode(v);
      return j is Map ? {for (final e in j.entries) '${e.key}': (e.value as num).toInt()} : const {};
    } on FormatException {
      return const {};
    }
  }

  /// Ricorda il punteggio del mese (sul dispositivo): un valore per mese, gli ultimi 24.
  Future<void> _registraPunteggio(DateTime oggi, int punteggio) async {
    final chiave = _data(oggi).substring(0, 7);
    final storico = Map<String, int>.from(await storicoPunteggio());
    if (storico[chiave] == punteggio) return;
    storico[chiave] = punteggio;
    final chiavi = storico.keys.toList()..sort();
    for (final k in chiavi.take(chiavi.length > 24 ? chiavi.length - 24 : 0)) {
      storico.remove(k);
    }
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveStorico]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        _chiaveStorico,
        jsonEncode(storico),
      ]);
    });
  }

  Future<List<Consiglio>> calcola() async {
    final dati = await leggiDati();
    final nascosti = await _nascosti();
    return [
      for (final c in [...await saldiBancaDiversi(), ...generaConsigli(dati)])
        if (!nascosti.contains(c.chiave)) c,
    ];
  }

  /// Un punto di attenzione per ogni conto collegato il cui saldo nell'app non
  /// corrisponde all'ultima lettura della banca.
  Future<List<Consiglio>> saldiBancaDiversi() async {
    final adesso = oggi();
    return [
      for (final s in await archivio.saldiBanca.elenco())
        if (!s.corrisponde)
          Consiglio(
            chiave: 'saldo_banca:${s.accountId}:${s.attesoCent}:${s.appCent}',
            tipo: 'saldo_banca',
            tono: TonoConsiglio.attenzione,
            priorita: 90,
            titolo: 'Il saldo di ${s.conto} non corrisponde alla banca',
            testo:
                'La banca dice ${formattaEuro(s.attesoCent)}'
                '${s.inAttesaCent != 0 ? ' con le voci in attesa (${formattaEuro(s.inAttesaCent)})' : ''}, '
                'l\'app ${formattaEuro(s.appCent)}: '
                '${s.differenzaCent > 0 ? 'mancano' : 'ci sono in più'} ${formattaEuro(s.differenzaCent.abs())}. '
                'Controlla i movimenti del conto, oppure allinea il saldo dalla pagina Banca.',
            dato: 'Saldo letto dalla banca il ${_giornoTesto(s.al)}',
            periodo: DateTime(adesso.year, adesso.month),
            azione: AzioneConsiglio.apriBanca,
            importoCent: s.differenzaCent,
          ),
    ];
  }

  static String _giornoTesto(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<Set<String>> _nascosti() async {
    final r = await archivio.db.getAll("SELECT dati FROM insights WHERE stato = 'ignorato'");
    return {for (final x in r) ?_chiave(x['dati'] as String?)};
  }

  String? _chiave(String? dati) {
    if (dati == null) return null;
    try {
      final j = jsonDecode(dati);
      return j is Map ? j['chiave'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  /// Nasconde il consiglio (per tutti nello spazio): torna solo se il fatto cambia.
  Future<void> nascondi(Consiglio c) async {
    final spazi = await archivio.spazi().first;
    final spazio = spazi.firstOrNull; // il condiviso viene per primo
    if (spazio == null) return;
    final adesso = DateTime.now().toUtc().toIso8601String();
    await archivio.db.execute(
      'INSERT INTO insights (id, space_id, tipo, periodo, dati, stato, created_at, updated_at) '
      "VALUES (?, ?, ?, ?, ?, 'ignorato', ?, ?)",
      [
        _uuid.v4(),
        spazio.id,
        c.tipo,
        _data(c.periodo),
        jsonEncode({'chiave': c.chiave, 'titolo': c.titolo}),
        adesso,
        adesso,
      ],
    );
  }

  /// Rimette in elenco un consiglio nascosto.
  Future<void> ripristina(Consiglio c) => archivio.db.execute(
    "DELETE FROM insights WHERE stato = 'ignorato' AND json_extract(dati, '\$.chiave') = ?",
    [c.chiave],
  );

  /// Rimette in elenco tutti i consigli nascosti.
  Future<void> ripristinaNascosti() => archivio.db.execute("DELETE FROM insights WHERE stato = 'ignorato'");

  Future<int> contaNascosti() async =>
      (await archivio.db.get("SELECT COUNT(*) AS n FROM insights WHERE stato = 'ignorato'"))['n'] as int;

  Future<DatiConsigli> leggiDati() async {
    final adesso = oggi();
    final meseCorrente = DateTime(adesso.year, adesso.month);
    final da = DateTime(meseCorrente.year, meseCorrente.month - 6);
    final db = archivio.db;
    final albero = await archivio.categorie().first;

    // entrate e spese vere come nel cruscotto (i soldi messi da parte non sono spese)
    final totali = {
      for (final x in await db.getAll(
        '''
        SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
        FROM transactions t
        $sqlUnioneCategorie
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
        GROUP BY mese
      ''',
        [_data(da), _data(meseCorrente)],
      ))
        x['mese'] as String: (x['entrate'] as int, x['uscite'] as int),
    };

    // spese per categoria di secondo livello e parte essenziale
    final perMese = <String, Map<String, int>>{};
    final essenziali = <String, int>{};
    final importanti = <String, int>{};
    for (final x in await db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese,
        CASE c.livello WHEN 3 THEN c.parent_id WHEN 2 THEN c.id END AS categoria,
        COALESCE(c.necessita, p.necessita) AS essenza,
        -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      $leftJoinSplits
      LEFT JOIN categories c ON c.id = s.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1
      GROUP BY mese, categoria, essenza
    ''',
      [_data(da), _data(meseCorrente)],
    )) {
      final mese = x['mese'] as String;
      final spesa = x['spesa'] as int;
      if (x['categoria'] case final String c) {
        (perMese[mese] ??= {}).update(c, (v) => v + spesa, ifAbsent: () => spesa);
      }
      if (x['essenza'] == 'essenziale') essenziali.update(mese, (v) => v + spesa, ifAbsent: () => spesa);
      if (x['essenza'] == 'importante') importanti.update(mese, (v) => v + spesa, ifAbsent: () => spesa);
    }

    // il primo mese, se e' cominciato a meta' (banca collegata o estratto importato
    // da quel giorno), racconta solo un pezzo di mese: quando ci sono altri mesi
    // resta vuoto, come nel piano di risparmio e in Analisi
    final parziale = await archivio.meseParziale();
    final conDati = totali.keys.where((k) => k != parziale).length;
    final mesi = [
      for (var i = 0; i < 6; i++)
        if (DateTime(da.year, da.month + i) case final m)
          if (_data(m).substring(0, 7) case final k)
            if (k == parziale && conDati > 0)
              MeseConsigli(mese: m, entrateCent: 0, usciteCent: 0)
            else
              MeseConsigli(
                mese: m,
                entrateCent: totali[k]?.$1 ?? 0,
                usciteCent: totali[k]?.$2 ?? 0,
                essenzialiCent: essenziali[k] ?? 0,
                importantiCent: importanti[k] ?? 0,
                perCategoria: perMese[k] ?? const {},
              ),
    ];
    // entrate di un mese normale: le stesse del piano di risparmio
    final abituali = await ArchivioPianoRisparmio(archivio, oggi: oggi).entrateAbituali({
      for (final e in totali.entries) e.key: e.value.$1,
    }, meseCorrente: _data(meseCorrente).substring(0, 7));

    final conti = await archivio.conti().first;
    final perObiettivi = await contiPerObiettivi(archivio);
    int somma(Set<String> tipi) =>
        conti.where((c) => tipi.contains(c.tipo)).fold(0, (t, c) => t + c.saldoCent);

    // scadenze attive con i pagamenti collegati
    final pagamenti = <String, List<(DateTime, int)>>{};
    for (final x in await db.getAll('''
      SELECT recurrence_id, data, importo_cent FROM transactions
      WHERE recurrence_id IS NOT NULL AND deleted_at IS NULL AND stato = 'registrato'
      ORDER BY data
    ''')) {
      final d = DateTime.tryParse(x['data'] as String? ?? '');
      if (d == null) continue;
      (pagamenti[x['recurrence_id'] as String] ??= []).add((d, -(x['importo_cent'] as int)));
    }
    final ricorrenze = <RicorrenzaConsigli>[];
    for (final x in await db.getAll('''
      SELECT id, nome, tipo, importo_cent, rrule, category_id FROM recurrences
      WHERE deleted_at IS NULL AND COALESCE(attiva, 1) = 1
        AND (data_fine IS NULL OR data_fine > data_inizio)
    ''')) {
      final Frequenza f;
      try {
        f = Frequenza.daRrule(x['rrule'] as String? ?? '');
      } on FormatException {
        continue;
      }
      final categoria = x['category_id'] as String?;
      ricorrenze.add(
        RicorrenzaConsigli(
          id: x['id'] as String,
          nome: x['nome'] as String? ?? '',
          tipo: x['tipo'] as String? ?? 'altro',
          importoCent: x['importo_cent'] as int? ?? 0,
          frequenza: f,
          categoryId: categoria,
          nomeCategoria: categoria == null ? null : albero.perId[categoria]?.nome,
          pagamenti: pagamenti[x['id']] ?? const [],
        ),
      );
    }

    // scadenze da pagare nei prossimi 30 giorni, per vedere se il saldo le copre;
    // con quello che resta del budget dei viaggi in partenza, come nella previsione
    final prossime = -Previsione.calcola(
      oggi: adesso,
      al: DateTime(adesso.year, adesso.month, adesso.day + 30),
      saldoOggiCent: 0,
      scadenze: [
        for (final s in await archivio.scadenze.elenco()) s.prevista,
        for (final v in await ArchivioViaggi(archivio, oggi: () => adesso).previsti()) v.prevista,
      ],
    ).usciteFisseCent;

    // spese detraibili: fino a settembre quelle dell'anno prima (il 730 in corso)
    final anno = adesso.month <= 9 ? adesso.year - 1 : adesso.year;
    final detraibili = {
      for (final x in await db.getAll(
        '''
        SELECT COALESCE(c.rif_730, p.rif_730) AS voce, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
        FROM transactions t
        JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        JOIN categories c ON c.id = s.category_id
        LEFT JOIN categories p ON p.id = c.parent_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
          AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
          AND COALESCE(c.rif_730, p.rif_730) IS NOT NULL
        GROUP BY voce
      ''',
        ['$anno-01-01', '${anno + 1}-01-01'],
      ))
        x['voce'] as String: x['spesa'] as int,
    };

    // spese singole (non di scadenze) per trovare quelle insolite
    final spese = [
      for (final x in await db.getAll(
        '''
        SELECT t.id, t.data, COALESCE(t.descrizione, '') AS descrizione, -t.importo_cent AS importo,
               MIN(s.category_id) AS categoria
        FROM transactions t
        $leftJoinSplits
        LEFT JOIN categories c ON c.id = s.category_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'uscita'
          AND t.recurrence_id IS NULL AND t.data >= ? AND COALESCE(c.conta_come_spesa, 1) = 1
        GROUP BY t.id
        ORDER BY t.data
      ''',
        [_data(da)],
      ))
        if (DateTime.tryParse(x['data'] as String? ?? '') case final DateTime d)
          SpesaConsigli(
            id: x['id'] as String,
            data: d,
            descrizione: x['descrizione'] as String,
            importoCent: x['importo'] as int,
            categoryId: x['categoria'] as String?,
          ),
    ];

    // fondo emergenza su misura: le risposte salvate, piu' quanto variano le entrate dai dati
    final profilo = (await archivio.fondoEmergenza.profilo()).copia(
      variabilitaEntrate: variabilitaEntrate([
        for (final m in mesi)
          if (!m.vuoto) m.entrateCent,
      ]),
    );

    return DatiConsigli(
      oggi: adesso,
      mesi: mesi,
      entrateAbitualiCent: abituali,
      prossimeScadenzeCent: prossime,
      fondoSuMisura: calcolaFondoSuMisura(profilo),
      stagionalita: await ArchivioStagionalita(archivio, oggi: oggi).calcola(),
      spese: spese,
      nomiCategorie: {
        for (final c in albero.perId.values)
          if (c.livello == 2) c.id: albero.nomeCompleto(c.id),
      },
      saldoCorrentiCent: somma(_tipiCorrenti),
      // i salvadanai degli obiettivi (vacanze, auto) non sono fondo di emergenza
      saldoRisparmiCent: conti
          .where((c) => _tipiRisparmio.contains(c.tipo) && !perObiettivi.contains(c.id))
          .fold<int>(0, (t, c) => t + c.saldoCent),
      ricorrenze: ricorrenze,
      annoDetraibili: anno,
      detraibili: detraibili,
    );
  }
}

/// Salute di oggi e punteggi dei mesi passati ("YYYY-MM" -> punteggio).
class SaluteConStorico {
  const SaluteConStorico(this.salute, this.storico, {required this.oggi});
  final SaluteFinanziaria salute;
  final Map<String, int> storico;
  final DateTime oggi;

  /// Mesi con un punteggio, dal piu' vecchio, il mese in corso compreso.
  List<(DateTime, int)> get perMese {
    final chiavi = storico.keys.toList()..sort();
    return [
      for (final k in chiavi)
        if (DateTime.tryParse('$k-01') case final DateTime m) (m, storico[k]!),
    ];
  }

  /// Differenza col punteggio del mese scorso (null se non c'e').
  int? get rispettoAlMeseScorso {
    final scorso = DateTime(oggi.year, oggi.month - 1);
    final k = '${scorso.year}-${scorso.month.toString().padLeft(2, '0')}';
    final v = storico[k];
    return v == null ? null : salute.punteggio - v;
  }
}
