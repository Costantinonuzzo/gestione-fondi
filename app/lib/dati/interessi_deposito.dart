import 'dart:async';
import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';
import 'registro.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _euro(int cent) => formattaEuro(cent);

String _percento(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')}%';

/// Come la banca calcola gli interessi di un conto deposito: il piano Revolut
/// o un tasso lordo unico scritto a mano (una promozione, un'altra banca), piu'
/// i cambi di tasso scoperti dal saldo vero.
class ImpostazioniInteressi {
  const ImpostazioniInteressi({required this.piano, this.tassoLordo, this.cambi = const []});

  final PianoRevolut piano;

  /// Tasso lordo unico su tutto il saldo, al posto di quelli del piano.
  final double? tassoLordo;

  /// Tassi nuovi da una data in poi (dal piu' vecchio).
  final List<CambioTasso> cambi;

  List<Scaglione> scaglioni({required bool cointestato}) =>
      tassoLordo != null ? [Scaglione(null, tassoLordo!)] : scaglioniRevolut(piano, cointestato: cointestato);

  /// Tasso lordo medio di oggi su [saldoCent]: l'ultimo cambio se c'e', se no quello del piano.
  double tassoOggi(int saldoCent, {required bool cointestato}) =>
      cambi.isNotEmpty ? cambi.last.tassoLordo : tassoMedio(saldoCent, scaglioni(cointestato: cointestato));

  /// Le stesse impostazioni con un tasso nuovo da [dal] in poi.
  ImpostazioniInteressi conCambio(DateTime dal, double tasso) => ImpostazioniInteressi(
    piano: piano,
    tassoLordo: tassoLordo,
    cambi: [
      for (final c in cambi)
        if (c.dal.isBefore(dal)) c,
      CambioTasso(dal, tasso),
    ],
  );

  /// Es. "Metal, 2,50% lordo", "2,75% lordo" o "Metal, 2,25% lordo dal 1/12/2026".
  String descrizione({required bool cointestato}) {
    if (cambi.isNotEmpty) {
      final c = cambi.last;
      return '${tassoLordo == null ? '${piano.nome}${cointestato ? ' cointestato' : ''}, ' : ''}'
          '${_percento(c.tassoLordo)} lordo dal ${c.dal.day}/${c.dal.month}/${c.dal.year}';
    }
    if (tassoLordo != null) return '${_percento(tassoLordo!)} lordo';
    final s = scaglioniRevolut(piano, cointestato: cointestato);
    final fasce = [
      for (final x in s)
        x.finoACent == null && s.length > 1
            ? '${_percento(x.tassoLordo)} oltre'
            : x.finoACent == null
            ? _percento(x.tassoLordo)
            : '${_percento(x.tassoLordo)} fino a ${_euro(x.finoACent!)}',
    ];
    return '${piano.nome}${cointestato ? ' cointestato' : ''}, ${fasce.join(', ')} lordo';
  }

  String comeTesto() => jsonEncode({
    'piano': piano.name,
    'tasso': ?tassoLordo,
    if (cambi.isNotEmpty)
      'cambi': [
        for (final c in cambi) {'dal': _data(c.dal), 'tasso': c.tassoLordo},
      ],
  });

  static ImpostazioniInteressi? daTesto(Object? testo) {
    if (testo is! String || testo.isEmpty) return null;
    try {
      final j = jsonDecode(testo);
      if (j is! Map) return null;
      final piano = PianoRevolut.daNome(j['piano'] as String?);
      if (piano == null) return null;
      final tasso = j['tasso'];
      final cambi = <CambioTasso>[
        if (j['cambi'] case final List elenco)
          for (final c in elenco)
            if (c is Map && DateTime.tryParse('${c['dal']}') != null && c['tasso'] is num)
              CambioTasso(DateTime.parse('${c['dal']}'), (c['tasso'] as num).toDouble()),
      ]..sort((a, b) => a.dal.compareTo(b.dal));
      return ImpostazioniInteressi(
        piano: piano,
        tassoLordo: tasso is num ? tasso.toDouble() : null,
        cambi: cambi,
      );
    } on FormatException {
      return null;
    }
  }
}

/// Interessi arrivati in un mese: con il calcolo come la banca anche lordi
/// e ritenuta, con quelli scritti a mano solo i netti.
class InteressiDelMese {
  const InteressiDelMese(this.mese, this.nettiCent, {this.lordiCent, this.ritenutaCent});

  /// Primo giorno del mese.
  final DateTime mese;
  final int nettiCent;
  final int? lordiCent;
  final int? ritenutaCent;
}

/// Tutto quello che serve alla pagina di un conto deposito (o salvadanaio):
/// saldo giorno per giorno fino a oggi, saldo previsto per un anno se si
/// lascia tutto com'e', interessi mese per mese.
class AndamentoDeposito {
  const AndamentoDeposito({
    required this.contoId,
    required this.nome,
    required this.tipo,
    required this.cointestato,
    required this.impostazioni,
    required this.saldoCent,
    required this.giorni,
    required this.saldi,
    required this.previsti,
    required this.mesi,
    required this.nettiAnnoCent,
    required this.nettiInUnAnnoCent,
  });

  final String contoId;
  final String nome;
  final String tipo;
  final bool cointestato;

  /// Come si calcolano gli interessi (null = non calcolati dall'app).
  final ImpostazioniInteressi? impostazioni;

  /// Saldo a fine giornata di oggi.
  final int saldoCent;

  /// Giorni del grafico: fino a un anno indietro e, con gli interessi, un anno avanti.
  final List<DateTime> giorni;

  /// Saldo reale, null dopo oggi.
  final List<int?> saldi;

  /// Saldo previsto senza altri versamenti, null prima di oggi (vuota senza interessi).
  final List<int?> previsti;

  /// Interessi arrivati, dal mese piu' vecchio.
  final List<InteressiDelMese> mesi;

  /// Interessi netti arrivati quest'anno.
  final int nettiAnnoCent;

  /// Interessi netti dei prossimi 12 mesi con il saldo di oggi (null senza interessi).
  final int? nettiInUnAnnoCent;
}

/// Interessi di un conto deposito calcolati ogni giorno come fa la banca, e
/// registrati come un'entrata al mese ("Interessi di dicembre") aggiornata
/// a ogni accredito. Le impostazioni restano su questo dispositivo; i
/// movimenti hanno lo stesso id su ogni dispositivo, quindi niente doppioni.
class ArchivioInteressiDeposito {
  ArchivioInteressiDeposito(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static String _chiave(String contoId) => 'interessi_deposito:$contoId';
  static const _categoria = 'entrata.patrimonio.rendimenti.interessi_sul_conto';

  /// Inizio della nota dei movimenti calcolati dall'app (quelli scritti a mano restano).
  static const firma = 'Interessi calcolati come la banca';

  /// Id del movimento degli interessi di un mese.
  static String idMese(String contoId, int anno, int mese) =>
      _uuid.v5(Namespace.url.value, 'gestionefondi:interessi:$contoId:$anno-$mese');

  Future<ImpostazioniInteressi?> impostazioni(String contoId) async => ImpostazioniInteressi.daTesto(
    (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
      _chiave(contoId),
    ]))?['valore'],
  );

  /// Salva come calcolare gli interessi (null = non calcolarli piu') e ricalcola.
  Future<void> salva(String contoId, ImpostazioniInteressi? i) async {
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave(contoId)]);
      if (i != null) {
        await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
          _chiave(contoId),
          i.comeTesto(),
        ]);
      }
    });
    await aggiorna(soloConto: contoId, togli: i == null);
  }

  /// Ricalcola gli interessi dei conti con le impostazioni (o di [soloConto]):
  /// scrive solo quello che cambia. Con [togli] cancella quelli calcolati.
  /// Restituisce quanti movimenti ha scritto o cancellato.
  Future<int> aggiorna({String? soloConto, bool togli = false}) async {
    final db = archivio.db;
    final impostate = {
      for (final r in await db.getAll(
        "SELECT id, valore FROM impostazioni WHERE id LIKE 'interessi_deposito:%'",
      ))
        (r['id'] as String).substring('interessi_deposito:'.length): ImpostazioniInteressi.daTesto(
          r['valore'],
        ),
    };
    final conti = [if (soloConto != null) soloConto else ...impostate.keys];
    final adesso = oggi();
    final utente = archivio.utenteId();
    var scritti = 0;
    for (final contoId in conti) {
      final conto = await db.getOptional(
        '''
        SELECT a.id, a.space_id, a.nome, COALESCE(a.saldo_iniziale_cent, 0) AS saldo, a.data_saldo_iniziale,
               a.deleted_at, COALESCE(a.archiviato, 0) AS archiviato, s.tipo AS tipo_spazio
        FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ?
        ''',
        [contoId],
      );
      if (conto == null || conto['deleted_at'] != null) continue;
      final dal = DateTime.tryParse('${conto['data_saldo_iniziale'] ?? ''}');
      final imp = togli ? null : impostate[contoId];
      final cointestato = conto['tipo_spazio'] == 'condiviso';

      // movimenti calcolati gia' presenti (anche cancellati: si riprendono con lo stesso id)
      final esistenti = {
        for (final r in await db.getAll(
          'SELECT id, data, importo_cent, note, deleted_at FROM transactions WHERE account_id = ? AND note LIKE ?',
          [contoId, '$firma%'],
        ))
          r['id'] as String: r,
      };
      final voluti = <String, InteressiMese>{};
      if (imp != null && dal != null && conto['archiviato'] != 1) {
        for (final m in calcolaInteressiDeposito(
          dal: dal,
          saldoInizialeCent: conto['saldo'] as int,
          movimenti: await _movimenti(contoId, dal, senzaInteressi: true),
          scaglioni: imp.scaglioni(cointestato: cointestato),
          oggi: adesso,
          cambi: imp.cambi,
        )) {
          if (m.nettiCent > 0) voluti[idMese(contoId, m.anno, m.mese)] = m;
        }
      }

      final spazio = conto['space_id'] as String;
      final personale = conto['tipo_spazio'] == 'personale';
      await db.writeTransaction((tx) async {
        final ora = DateTime.now().toUtc().toIso8601String();
        for (final e in voluti.entries) {
          final m = e.value;
          final note =
              '$firma: lordi ${_euro(m.lordiCent)}, ritenuta 26% ${_euro(m.ritenutaCent)}, '
              '${m.accrediti} ${m.accrediti == 1 ? 'accredito' : 'accrediti'}. '
              '${imp!.descrizione(cointestato: cointestato)}.';
          final c =
              esistenti[e.key] ??
              await tx.getOptional(
                'SELECT id, data, importo_cent, note, deleted_at FROM transactions WHERE id = ?',
                [e.key],
              );
          if (c != null &&
              c['deleted_at'] == null &&
              c['importo_cent'] == m.nettiCent &&
              c['data'] == _data(m.ultimoAccredito) &&
              c['note'] == note) {
            continue;
          }
          scritti++;
          if (c == null) {
            await tx.execute(
              'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, valuta, '
              'importo_eur_cent, descrizione, note, pagato_da, created_by) '
              "VALUES (?, ?, ?, 'entrata', 'registrato', ?, ?, 'EUR', ?, ?, ?, ?, ?)",
              [
                e.key,
                spazio,
                contoId,
                _data(m.ultimoAccredito),
                m.nettiCent,
                m.nettiCent,
                'Interessi di ${nomeMese(m.mese).toLowerCase()} ${m.anno}',
                note,
                personale ? utente : null,
                utente,
              ],
            );
          } else {
            await tx.execute(
              'UPDATE transactions SET data = ?, importo_cent = ?, importo_eur_cent = ?, note = ?, deleted_at = NULL '
              'WHERE id = ?',
              [_data(m.ultimoAccredito), m.nettiCent, m.nettiCent, note, e.key],
            );
          }
          // una sola riga di categoria, con l'importo del mese
          final split = _uuid.v5(Namespace.url.value, 'gestionefondi:interessi-riga:${e.key}');
          if (await tx.getOptional('SELECT 1 FROM transaction_splits WHERE id = ?', [split]) == null) {
            await tx.execute(
              'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
              'VALUES (?, ?, ?, ?, ?)',
              [split, spazio, e.key, idCategoria(_categoria), m.nettiCent],
            );
          } else {
            await tx.execute(
              'UPDATE transaction_splits SET importo_cent = ?, deleted_at = NULL WHERE id = ?',
              [m.nettiCent, split],
            );
          }
        }
        for (final e in esistenti.entries) {
          if (voluti.containsKey(e.key) || e.value['deleted_at'] != null) continue;
          scritti++;
          await tx.execute('UPDATE transactions SET deleted_at = ? WHERE id = ?', [ora, e.key]);
          await tx.execute(
            'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
            [ora, e.key],
          );
        }
      });
    }
    return scritti;
  }

  /// Descrizione con cui si allinea il saldo a quello della banca (e da cui
  /// riparte il controllo del tasso).
  static const descrizioneAllineamento = 'Allineamento al saldo della banca';

  /// Confronta gli interessi calcolati con il saldo vero [saldoBancaCent] del
  /// giorno [al], dall'ultimo allineamento (o dal saldo di partenza). Null se
  /// il conto non calcola gli interessi.
  Future<VerificaTasso?> verifica(String contoId, {required int saldoBancaCent, required DateTime al}) async {
    final imp = await impostazioni(contoId);
    final conto = await archivio.db.getOptional(
      '''
      SELECT COALESCE(a.saldo_iniziale_cent, 0) AS saldo, a.data_saldo_iniziale, s.tipo AS tipo_spazio
      FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ? AND a.deleted_at IS NULL
      ''',
      [contoId],
    );
    final partenza = DateTime.tryParse('${conto?['data_saldo_iniziale'] ?? ''}');
    if (imp == null || conto == null || partenza == null) return null;
    final giorno = soloGiorno(al);
    final ultimo = await archivio.db.getOptional(
      "SELECT MAX(data) AS data FROM transactions WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato' "
      'AND descrizione = ? AND data <= ?',
      [contoId, descrizioneAllineamento, _data(giorno)],
    );
    final allineato = DateTime.tryParse('${ultimo?['data'] ?? ''}');
    final dal = allineato != null && allineato.isAfter(partenza)
        ? soloGiorno(allineato)
        : soloGiorno(partenza);
    final scaglioni = imp.scaglioni(cointestato: conto['tipo_spazio'] == 'condiviso');
    final movimenti = await _movimenti(contoId, partenza, senzaInteressi: true);
    int netti(DateTime fino) => calcolaInteressiDeposito(
      dal: partenza,
      saldoInizialeCent: conto['saldo'] as int,
      movimenti: movimenti,
      scaglioni: scaglioni,
      oggi: fino,
      cambi: imp.cambi,
    ).fold(0, (t, m) => t + m.nettiCent);
    // saldo dell'app a fine giornata [al], con gli interessi calcolati fino a quel giorno
    final interessiFinoAl = netti(giorno);
    final saldoApp =
        (conto['saldo'] as int) +
        movimenti.entries.where((e) => !e.key.isAfter(giorno)).fold<int>(0, (t, e) => t + e.value) +
        interessiFinoAl;
    final tasso = imp.cambi.isNotEmpty ? imp.cambi.last.tassoLordo : tassoMedio(saldoApp, scaglioni);
    return verificaTasso(
      dal: dal,
      giorni: giorniTra(dal, giorno),
      interessiCalcolatiCent: interessiFinoAl - netti(dal),
      differenzaCent: saldoBancaCent - saldoApp,
      tassoLordo: tasso,
    );
  }

  /// Il tasso lordo e' cambiato: [tasso] da [dal] in poi, e ricalcola.
  Future<void> cambiaTasso(String contoId, {required DateTime dal, required double tasso}) async {
    final imp = await impostazioni(contoId);
    if (imp == null) return;
    await salva(contoId, imp.conCambio(soloGiorno(dal), tasso));
  }

  /// Somma dei movimenti registrati per giorno da [dal] in poi; con
  /// [senzaInteressi] senza quelli calcolati dall'app.
  Future<Map<DateTime, int>> _movimenti(String contoId, DateTime dal, {bool senzaInteressi = false}) async {
    final movimenti = <DateTime, int>{};
    for (final r in await archivio.db.getAll(
      '''
      SELECT data, SUM(importo_cent) AS importo FROM transactions
      WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato' AND data >= ?
        AND (? = 0 OR COALESCE(note, '') NOT LIKE ?)
      GROUP BY data
      ''',
      [contoId, _data(dal), senzaInteressi ? 1 : 0, '$firma%'],
    )) {
      final g = DateTime.tryParse('${r['data']}');
      if (g != null) movimenti[soloGiorno(g)] = r['importo'] as int;
    }
    return movimenti;
  }

  /// Andamento del conto [contoId] per la sua pagina; si aggiorna a ogni modifica.
  /// Il tasso lordo medio piu' alto tra i conti deposito con gli interessi
  /// calcolati, con il nome del conto; (0, 'nessun conto deposito') se non ce ne sono.
  Future<(double, String)> tassoMigliore() async {
    var migliore = (0.0, 'nessun conto deposito');
    for (final c in await archivio.conti().first) {
      if (c.tipo != 'risparmio') continue;
      final a = await andamento(c.id);
      final imp = a?.impostazioni;
      if (a == null || imp == null) continue;
      final tasso = imp.tassoOggi(a.saldoCent, cointestato: a.cointestato);
      if (tasso > migliore.$1) migliore = (tasso, 'conto ${a.nome}');
    }
    return migliore;
  }

  Stream<AndamentoDeposito?> osservaAndamento(String contoId) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'impostazioni', 'spaces'})
      .asyncMap((_) => andamento(contoId));

  Future<AndamentoDeposito?> andamento(String contoId) async {
    final db = archivio.db;
    final conto = await db.getOptional(
      '''
      SELECT a.nome, a.tipo, COALESCE(a.saldo_iniziale_cent, 0) AS saldo, a.data_saldo_iniziale, a.deleted_at,
             s.tipo AS tipo_spazio
      FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ?
      ''',
      [contoId],
    );
    if (conto == null || conto['deleted_at'] != null) return null;
    final oggi = soloGiorno(this.oggi());
    final cointestato = conto['tipo_spazio'] == 'condiviso';
    final tipo = conto['tipo'] as String;
    final imp = tipo == 'risparmio' ? await impostazioni(contoId) : null;
    final scaglioni = imp?.scaglioni(cointestato: cointestato);

    // dal saldo di partenza (o dal primo movimento) a oggi
    var dal = DateTime.tryParse('${conto['data_saldo_iniziale'] ?? ''}');
    if (dal == null) {
      final primo = await db.getOptional(
        "SELECT MIN(data) AS data FROM transactions WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato'",
        [contoId],
      );
      dal = DateTime.tryParse('${primo?['data'] ?? ''}');
    }
    dal = soloGiorno(dal ?? oggi);
    if (dal.isAfter(oggi)) dal = oggi;
    final movimenti = await _movimenti(contoId, dal);
    final inizio = dal.isBefore(piuGiorni(oggi, -365)) ? piuGiorni(oggi, -365) : dal;

    final giorni = <DateTime>[];
    final saldi = <int?>[];
    var saldo = conto['saldo'] as int;
    for (var d = dal; !d.isAfter(oggi); d = piuGiorni(d, 1)) {
      saldo += movimenti[d] ?? 0;
      if (d.isBefore(inizio)) continue;
      giorni.add(d);
      saldi.add(saldo);
    }
    final previsti = <int?>[];
    int? nettiInUnAnno;
    if (scaglioni != null) {
      final futuri = saldiPrevistiDeposito(
        dal: oggi,
        saldoCent: saldo,
        scaglioni: scaglioni,
        cambi: imp!.cambi,
      );
      previsti
        ..addAll(List<int?>.filled(saldi.length - 1, null))
        ..addAll(futuri);
      for (var i = 1; i < futuri.length; i++) {
        giorni.add(piuGiorni(oggi, i));
        saldi.add(null);
      }
      nettiInUnAnno = futuri.last - futuri.first;
    }

    final mesi = <InteressiDelMese>[];
    if (scaglioni != null) {
      for (final m in calcolaInteressiDeposito(
        dal: dal,
        saldoInizialeCent: conto['saldo'] as int,
        movimenti: await _movimenti(contoId, dal, senzaInteressi: true),
        scaglioni: scaglioni,
        oggi: oggi,
        cambi: imp!.cambi,
      )) {
        if (m.nettiCent <= 0) continue;
        mesi.add(
          InteressiDelMese(
            DateTime(m.anno, m.mese),
            m.nettiCent,
            lordiCent: m.lordiCent,
            ritenutaCent: m.ritenutaCent,
          ),
        );
      }
    } else {
      // interessi scritti a mano ("Aggiorna saldo") o arrivati dalla banca
      for (final r in await db.getAll(
        '''
        SELECT substr(t.data, 1, 7) AS mese, SUM(s.importo_cent) AS importo
        FROM transactions t JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        WHERE t.account_id = ? AND t.deleted_at IS NULL AND t.stato = 'registrato' AND s.category_id = ?
        GROUP BY substr(t.data, 1, 7) ORDER BY 1
        ''',
        [contoId, idCategoria(_categoria)],
      )) {
        final m = DateTime.tryParse('${r['mese']}-01');
        final netti = r['importo'] as int;
        if (m != null && netti > 0) mesi.add(InteressiDelMese(m, netti));
      }
    }
    mesi.sort((a, b) => a.mese.compareTo(b.mese));

    return AndamentoDeposito(
      contoId: contoId,
      nome: conto['nome'] as String,
      tipo: tipo,
      cointestato: cointestato,
      impostazioni: imp,
      saldoCent: saldo,
      giorni: giorni,
      saldi: saldi,
      previsti: previsti,
      mesi: mesi,
      nettiAnnoCent: mesi.where((m) => m.mese.year == oggi.year).fold(0, (t, m) => t + m.nettiCent),
      nettiInUnAnnoCent: nettiInUnAnno,
    );
  }
}

/// Ricalcola gli interessi quando cambiano i movimenti dei conti deposito, e
/// una volta all'ora (a mezzanotte arriva l'accredito del giorno prima).
class InteressiAutomatici {
  InteressiAutomatici(this.archivio, {this.attesa = const Duration(seconds: 3)});

  final Archivio archivio;
  final Duration attesa;
  StreamSubscription<void>? _ascolto;
  Timer? _timer;
  Timer? _ogniOra;
  Future<int>? _inCorso;

  void avvia() {
    _ascolto ??= archivio.db
        .watch('SELECT 1', triggerOnTables: const {'transactions', 'accounts', 'impostazioni'})
        .listen((_) {
          _timer?.cancel();
          _timer = Timer(attesa, () => unawaited(applica()));
        });
    _ogniOra ??= Timer.periodic(const Duration(hours: 1), (_) => unawaited(applica()));
  }

  void ferma() {
    _ascolto?.cancel();
    _timer?.cancel();
    _ogniOra?.cancel();
    _ascolto = null;
    _ogniOra = null;
  }

  Future<int> applica() => _inCorso ??= () async {
    try {
      return await archivio.interessiDeposito.aggiorna();
    } catch (e, st) {
      Registro.errore('Interessi del conto deposito non calcolati', e, st);
      return 0;
    }
  }().whenComplete(() => _inCorso = null);
}
