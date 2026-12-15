import 'package:powersync/powersync.dart';

/// I blocchi del Cruscotto che si possono mostrare, nascondere e ordinare.
/// L'ordine qui e' quello di partenza.
enum ModuloCruscotto {
  saldo('Saldo e mese in corso', 'Quanto hai, quanto è entrato e uscito questo mese', grande: true),
  attenzione('Da guardare', 'Scadenze in ritardo, budget superati e altri avvisi', grande: true),
  strumenti('Strumenti', 'I tuoi 4 strumenti preferiti e "Tutti gli strumenti"'),
  evidenza('In evidenza', 'Previsione, piano di risparmio, salute, coppia, amici e garanzie'),
  scadenze('Prossime scadenze', 'Quello che c\'è da pagare o incassare nei prossimi 30 giorni'),
  conti('Conti', 'Il saldo di ogni conto, diviso per tipo'),
  mese('Il mese', 'Entrate e uscite per categoria, mese per mese', grande: true),
  budget('Budget del mese', 'Quanto hai speso rispetto ai limiti che hai scelto', grande: true, visibile: false),
  obiettivi('Obiettivi di risparmio', 'A che punto sei con ogni obiettivo', visibile: false),
  patrimonio('Patrimonio', 'Come è cambiato quello che hai nel tempo', grande: true);

  const ModuloCruscotto(this.nome, this.spiegazione, {this.grande = false, this.visibile = true});
  final String nome;
  final String spiegazione;

  /// Su schermi larghi i moduli grandi stanno nella colonna di sinistra, gli
  /// altri in quella di destra (sempre nell'ordine scelto).
  final bool grande;

  /// Visibile finche' l'utente non sceglie diversamente.
  final bool visibile;
}

/// Quali moduli si vedono nel Cruscotto e in che ordine.
class DisposizioneCruscotto {
  DisposizioneCruscotto(List<ModuloCruscotto> ordine, Set<ModuloCruscotto> nascosti)
    : ordine = List.unmodifiable(ordine),
      nascosti = Set.unmodifiable(nascosti);

  final List<ModuloCruscotto> ordine;
  final Set<ModuloCruscotto> nascosti;

  static final predefinita = DisposizioneCruscotto(ModuloCruscotto.values, {
    for (final m in ModuloCruscotto.values)
      if (!m.visibile) m,
  });

  List<ModuloCruscotto> get visibili => [
    for (final m in ordine)
      if (!nascosti.contains(m)) m,
  ];

  bool get predefinitaUguale => testo == predefinita.testo;

  /// "saldo,attenzione,-budget,...": il meno davanti vuol dire nascosto.
  String get testo => [for (final m in ordine) nascosti.contains(m) ? '-${m.name}' : m.name].join(',');

  /// Legge il testo salvato. Voci sconosciute (di una versione piu' nuova) si
  /// saltano; i moduli che mancano (arrivati con una versione nuova) si
  /// aggiungono dopo quello che li precede nell'ordine di partenza, con la
  /// loro visibilita' di partenza.
  factory DisposizioneCruscotto.daTesto(String? testo) {
    if (testo == null || testo.trim().isEmpty) return predefinita;
    final perNome = ModuloCruscotto.values.asNameMap();
    final ordine = <ModuloCruscotto>[];
    final nascosti = <ModuloCruscotto>{};
    for (final parte in testo.split(',')) {
      final p = parte.trim();
      final nascosto = p.startsWith('-');
      final m = perNome[nascosto ? p.substring(1) : p];
      if (m == null || ordine.contains(m)) continue;
      ordine.add(m);
      if (nascosto) nascosti.add(m);
    }
    for (final m in ModuloCruscotto.values) {
      if (ordine.contains(m)) continue;
      final prima = ModuloCruscotto.values.take(m.index).toList().reversed.where(ordine.contains).firstOrNull;
      ordine.insert(prima == null ? 0 : ordine.indexOf(prima) + 1, m);
      if (!m.visibile) nascosti.add(m);
    }
    return DisposizioneCruscotto(ordine, nascosti);
  }

  DisposizioneCruscotto sposta(int da, int a) {
    final nuovo = [...ordine];
    final m = nuovo.removeAt(da);
    nuovo.insert(a.clamp(0, nuovo.length), m);
    return DisposizioneCruscotto(nuovo, nascosti);
  }

  DisposizioneCruscotto mostra(ModuloCruscotto m, bool visibile) =>
      DisposizioneCruscotto(ordine, visibile ? ({...nascosti}..remove(m)) : {...nascosti, m});
}

/// Gli strumenti del Cruscotto: i preferiti stanno in prima fila, tutti gli
/// altri nella pagina "Tutti gli strumenti".
const massimoPreferiti = 4;

/// Preferiti di partenza ("coppia" vale solo con lo spazio di coppia: senza,
/// al suo posto ci sono i consigli).
const preferitiPredefiniti = ['patrimonio', 'salute', 'coppia', 'simulatore'];

/// Disposizione del Cruscotto e strumenti preferiti. Restano solo su questo
/// dispositivo (tabella locale "impostazioni"), come la sezione e il tema.
class ArchivioCruscotto {
  ArchivioCruscotto(this.db);
  final PowerSyncDatabase db;

  static const _chiaveModuli = 'cruscotto.moduli';
  static const _chiaveStrumenti = 'cruscotto.strumenti';

  Stream<String?> _valore(String chiave) => db
      .watch(
        'SELECT valore FROM impostazioni WHERE id = ?',
        parameters: [chiave],
        triggerOnTables: const {'impostazioni'},
      )
      .map((r) => r.firstOrNull?['valore'] as String?)
      .distinct();

  Future<void> _salva(String chiave, String? valore) => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
    if (valore != null) await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
  });

  /// La disposizione attuale, poi ogni cambio.
  Stream<DisposizioneCruscotto> disposizione() => _valore(_chiaveModuli).map(DisposizioneCruscotto.daTesto);

  /// Salva la disposizione; quella di partenza non si scrive, cosi' chi non
  /// l'ha mai cambiata riceve anche i moduli nuovi delle prossime versioni.
  Future<void> salvaDisposizione(DisposizioneCruscotto d) =>
      _salva(_chiaveModuli, d.predefinitaUguale ? null : d.testo);

  /// Gli strumenti preferiti (nomi interni, in ordine), poi ogni cambio.
  Stream<List<String>> preferiti() => _valore(_chiaveStrumenti).map(
    (t) => t == null
        ? preferitiPredefiniti
        : [
            for (final p in t.split(','))
              if (p.trim().isNotEmpty) p.trim(),
          ],
  );

  Future<void> salvaPreferiti(List<String> preferiti) =>
      _salva(_chiaveStrumenti, preferiti.take(massimoPreferiti).join(','));

  /// Torna alla disposizione e ai preferiti di partenza.
  Future<void> ripristina() => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id IN (?, ?)', [_chiaveModuli, _chiaveStrumenti]);
  });
}
