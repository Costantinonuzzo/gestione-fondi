import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'stagionalita.dart';
import 'viaggi.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Previsione di fine mese per uno spazio (o per tutti i conti, con [spaceId] null).
class PrevisioneSpazio {
  const PrevisioneSpazio({
    required this.spaceId,
    required this.nome,
    required this.previsione,
    required this.giorniMese,
    required this.realeMese,
    required this.entrateFisse,
    this.tipoSpazio,
  });

  final String? spaceId;

  /// 'personale' o 'condiviso'; null per la previsione di tutti i conti.
  final String? tipoSpazio;
  final String nome;
  final Previsione previsione;

  /// Giorni del mese e saldo reale dal primo a oggi (null dopo oggi).
  final List<DateTime> giorniMese;
  final List<int?> realeMese;

  /// Vero se tra le scadenze c'e' almeno un'entrata fissa (es. lo stipendio).
  final bool entrateFisse;

  /// Saldo previsto sugli stessi giorni del mese (null prima di oggi).
  List<int?> get previstoMese => suiGiorniDelMese(previsione.andamento);

  /// Un andamento della previsione (da oggi in avanti) riportato sui giorni del
  /// mese: null prima di oggi.
  List<int?> suiGiorniDelMese(List<int> andamento) {
    final o = previsione.oggi;
    return [
      for (final g in giorniMese)
        g.isBefore(o) ? null : andamento[giorniTra(o, g).clamp(0, andamento.length - 1)],
    ];
  }
}

/// Com'e' andata la previsione fatta il primo giorno del mese scorso.
class AccuratezzaPrevisione {
  const AccuratezzaPrevisione({
    required this.mese,
    required this.previstoCent,
    required this.realeCent,
    required this.bassoCent,
    required this.altoCent,
    required this.usciteMeseCent,
  });

  /// Primo giorno del mese raccontato.
  final DateTime mese;

  /// Saldo di fine mese previsto il giorno 1, con la sua fascia.
  final int previstoCent;
  final int bassoCent;
  final int altoCent;

  /// Saldo vero a fine mese.
  final int realeCent;

  /// Uscite del mese (positive), per dire quanto pesa lo scarto.
  final int usciteMeseCent;

  /// Reale meno previsto: positivo se e' andata meglio del previsto.
  int get scartoCent => realeCent - previstoCent;

  /// Il reale e' rimasto nella fascia.
  bool get dentroLaFascia => realeCent >= bassoCent && realeCent <= altoCent;

  /// Scarto in rapporto alle uscite del mese (null senza uscite).
  double? get scartoSulleUscite => usciteMeseCent <= 0 ? null : scartoCent.abs() / usciteMeseCent;
}

class ArchivioPrevisione {
  ArchivioPrevisione(this.archivio, {DateTime Function()? orologio}) : _adesso = orologio ?? DateTime.now;
  final Archivio archivio;
  final DateTime Function() _adesso;

  /// Rifa' la previsione come il primo giorno del mese scorso (saldo di quel
  /// giorno, scadenze con i pagamenti di allora, spese variabili dei 90 giorni
  /// prima) e la confronta col saldo vero di fine mese. Per tutti i conti
  /// ([tipoSpazio] null) o per uno spazio. Null senza dati per quel mese.
  Future<AccuratezzaPrevisione?> accuratezza({String? tipoSpazio}) async {
    final adesso = _adesso();
    final mese = DateTime(adesso.year, adesso.month - 1);
    final fineMese = DateTime(mese.year, mese.month + 1, 0);
    final andamento = await archivio.patrimonio.calcola(dal: mese, al: fineMese, soloSpendibili: true);
    final serie = tipoSpazio == null
        ? andamento.totale
        : (tipoSpazio == 'condiviso' ? andamento.condiviso : andamento.personale);
    final saldoInizio = serie.firstOrNull;
    final saldoFine = serie.lastOrNull;
    if (saldoInizio == null || saldoFine == null) return null;
    final primoMovimento = DateTime.tryParse(
      '${(await archivio.db.get("SELECT MIN(data) AS primo FROM transactions WHERE deleted_at IS NULL AND stato = 'registrato'"))['primo'] ?? ''}',
    );
    // il mese scorso l'app non aveva ancora dati: niente da confrontare
    if (primoMovimento == null || primoMovimento.isAfter(DateTime(mese.year, mese.month, 3))) return null;

    final spazi = await archivio.db.getAll("SELECT id, tipo FROM spaces WHERE deleted_at IS NULL");
    final mieiSpazi = {
      for (final s in spazi)
        if (tipoSpazio == null || s['tipo'] == tipoSpazio) s['id'] as String,
    };
    final scadenze = [
      for (final s in await archivio.scadenze.elenco())
        if (mieiSpazi.contains(s.spaceId))
          // come le vedeva il giorno 1: senza i pagamenti arrivati dopo
          ScadenzaPrevista(
            id: s.id,
            nome: s.nome,
            importoCent: s.importoCent,
            frequenza: s.frequenza,
            inizio: s.inizio,
            fine: s.fine,
            pagamenti: [
              for (final p in s.pagamenti)
                if (p.isBefore(mese)) p,
            ],
            stimato: s.importoStimato,
            importiPagati: [
              for (final p in s.importiPagati)
                if (p.$1.isBefore(mese)) p,
            ],
          ),
    ];
    final viaggi = await ArchivioViaggi(archivio, oggi: () => mese).previsti();
    final variabili = await archivio.db.getAll(
      '''
      SELECT space_id, data, importo_cent AS importo
      FROM transactions
      WHERE deleted_at IS NULL AND stato = 'registrato' AND recurrence_id IS NULL
        AND tipo IN ('uscita', 'rimborso') AND data >= ? AND data < ?
      ''',
      [_data(DateTime(mese.year, mese.month, mese.day - 90)), _data(mese)],
    );
    final movimenti = speseVariabiliPerGiorno([
      for (final r in variabili)
        if (mieiSpazi.contains(r['space_id']))
          if (DateTime.tryParse('${r['data']}') case final DateTime g) (g, r['importo'] as int),
    ]);
    final previsione = Previsione.calcola(
      oggi: mese,
      al: fineMese,
      saldoOggiCent: saldoInizio,
      spesaGiornalieraCent: spesaGiornalieraMedia(
        movimenti: movimenti,
        oggi: mese,
        primoGiorno: primoMovimento,
      ),
      scartoGiornalieroCent: deviazioneGiornaliera(
        movimenti: movimenti,
        oggi: mese,
        primoGiorno: primoMovimento,
      ),
      scadenze: [
        ...scadenze,
        for (final v in viaggi)
          if (mieiSpazi.contains(v.viaggio.spaceId)) v.prevista,
      ],
    );
    final uscite = await archivio.db.get(
      '''
      SELECT COALESCE(-SUM(importo_cent), 0) AS uscite FROM transactions
      WHERE deleted_at IS NULL AND stato = 'registrato' AND tipo IN ('uscita', 'rimborso')
        AND data >= ? AND data <= ? AND (? IS NULL OR space_id IN (SELECT id FROM spaces WHERE tipo = ?))
      ''',
      [_data(mese), _data(fineMese), tipoSpazio, tipoSpazio],
    );
    return AccuratezzaPrevisione(
      mese: mese,
      previstoCent: previsione.saldoFinaleCent,
      bassoCent: previsione.saldoFinaleBassoCent,
      altoCent: previsione.saldoFinaleAltoCent,
      realeCent: saldoFine,
      usciteMeseCent: uscite['uscite'] as int,
    );
  }

  /// Le previsioni della sezione scelta: tutte, o solo quella del suo spazio.
  Stream<List<PrevisioneSpazio>> osserva() => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {
            'accounts',
            'transactions',
            'recurrences',
            'spaces',
            'trips',
            'transaction_tags',
          },
        )
        .asyncMap((_) => calcola())
        .map((elenco) => soloSezione(elenco, tipo)),
  );

  /// Con un solo spazio la previsione di "tutti i conti" e' gia' quella dello spazio.
  static List<PrevisioneSpazio> soloSezione(List<PrevisioneSpazio> elenco, String? tipoSpazio) =>
      tipoSpazio == null || elenco.length < 2
      ? elenco
      : [
          for (final p in elenco)
            if (p.tipoSpazio == tipoSpazio) p,
        ];

  /// Previsione fino ad [al] (di solito il calendario dei prossimi mesi) per la sezione scelta.
  Stream<PrevisioneSpazio?> fino(DateTime al) => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {
            'accounts',
            'transactions',
            'recurrences',
            'spaces',
            'trips',
            'transaction_tags',
          },
        )
        .asyncMap((_) => calcola(al: al))
        .map((elenco) => soloSezione(elenco, tipo).firstOrNull),
  );

  /// Prima la previsione di tutti i conti, poi quella di ogni spazio (coppia, personale).
  /// Di solito fino a fine mese; con [al] fino a quel giorno.
  Future<List<PrevisioneSpazio>> calcola({DateTime? al}) async {
    final adesso = _adesso();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    final fineMese = DateTime(oggi.year, oggi.month + 1, 0);
    final fine = al == null || al.isBefore(oggi) ? fineMese : DateTime(al.year, al.month, al.day);
    final inizioMese = DateTime(oggi.year, oggi.month);

    final spazi = await archivio.db.getAll(
      "SELECT id, nome, tipo FROM spaces WHERE deleted_at IS NULL "
      "ORDER BY CASE tipo WHEN 'condiviso' THEN 0 ELSE 1 END, nome",
    );
    if (spazi.isEmpty) return const [];
    final andamento = await archivio.patrimonio.calcola(
      dal: inizioMese,
      al: oggi,
      // i soldi da spendere: niente conto deposito e salvadanai
      soloSpendibili: true,
    );
    final scadenze = await archivio.scadenze.elenco();
    // quello che resta del budget dei viaggi in arrivo, il giorno della partenza
    final viaggi = await ArchivioViaggi(archivio, oggi: _adesso).previsti();
    final variabili = await archivio.db.getAll(
      '''
      SELECT space_id, data, importo_cent AS importo
      FROM transactions
      WHERE deleted_at IS NULL AND stato = 'registrato' AND recurrence_id IS NULL
        AND tipo IN ('uscita', 'rimborso') AND data >= ? AND data < ?
      ''',
      [_data(DateTime(oggi.year, oggi.month, oggi.day - 90)), _data(oggi)],
    );
    final primi = {
      for (final r in await archivio.db.getAll(
        "SELECT space_id, MIN(data) AS primo FROM transactions WHERE deleted_at IS NULL AND stato = 'registrato' "
        'GROUP BY space_id',
      ))
        r['space_id'] as String: DateTime.tryParse('${r['primo']}'),
    };

    // di quanto questo mese dell'anno pesa di solito piu' (o meno) dei mesi recenti
    final stagionalita = ArchivioStagionalita(archivio, oggi: _adesso);
    final stagioni = <String?, Stagionalita?>{null: await stagionalita.calcola()};
    if (spazi.length > 1) {
      for (final tipo in {for (final s in spazi) s['tipo'] as String}) {
        stagioni[tipo] = await stagionalita.calcola(tipoSpazio: tipo);
      }
    }

    final saldiPerSpazio = <String, int>{};
    for (final c in andamento.conti) {
      final v = andamento.perConto[c.id]?.lastOrNull ?? c.saldoInizialeCent;
      final tipo = c.condiviso ? 'condiviso' : 'personale';
      saldiPerSpazio[tipo] = (saldiPerSpazio[tipo] ?? 0) + v;
    }

    PrevisioneSpazio previsione(String? spaceId, String nome, String? tipoSpazio) {
      final mie = [
        for (final s in scadenze)
          if (spaceId == null || s.spaceId == spaceId) s,
      ];
      // spese singole: quelle una tantum molto grandi pesano come una spesa grande normale
      final movimenti = speseVariabiliPerGiorno([
        for (final r in variabili)
          if (spaceId == null || r['space_id'] == spaceId)
            if (DateTime.tryParse('${r['data']}') case final DateTime g) (g, r['importo'] as int),
      ]);
      DateTime? primo;
      for (final e in primi.entries) {
        if (spaceId != null && e.key != spaceId) continue;
        if (e.value != null && (primo == null || e.value!.isBefore(primo))) primo = e.value;
      }
      final saldoOggi = tipoSpazio == null ? (andamento.attuale ?? 0) : (saldiPerSpazio[tipoSpazio] ?? 0);
      final reale = tipoSpazio == null
          ? andamento.totale
          : (tipoSpazio == 'condiviso' ? andamento.condiviso : andamento.personale);
      final giorniMese = [for (var d = 1; d <= fineMese.day; d++) DateTime(oggi.year, oggi.month, d)];
      return PrevisioneSpazio(
        spaceId: spaceId,
        nome: nome,
        previsione: Previsione.calcola(
          oggi: oggi,
          al: fine,
          saldoOggiCent: saldoOggi,
          spesaGiornalieraCent: spesaGiornalieraMedia(movimenti: movimenti, oggi: oggi, primoGiorno: primo),
          scartoGiornalieroCent: deviazioneGiornaliera(movimenti: movimenti, oggi: oggi, primoGiorno: primo),
          fattoreStagionale: stagioni[tipoSpazio]?.fattorePrevisione(oggi.month) ?? 1,
          scadenze: [
            for (final s in mie) s.prevista,
            for (final v in viaggi)
              if (spaceId == null || v.viaggio.spaceId == spaceId) v.prevista,
          ],
        ),
        giorniMese: giorniMese,
        realeMese: [for (var i = 0; i < giorniMese.length; i++) i < reale.length ? reale[i] : null],
        entrateFisse: mie.any((s) => s.entrata),
        tipoSpazio: tipoSpazio,
      );
    }

    final risultato = [previsione(null, 'Tutti i conti', null)];
    if (spazi.length > 1) {
      for (final s in spazi) {
        final tipo = s['tipo'] as String;
        risultato.add(previsione(s['id'] as String, tipo == 'condiviso' ? 'Coppia' : 'Personale', tipo));
      }
    }
    return risultato;
  }
}
