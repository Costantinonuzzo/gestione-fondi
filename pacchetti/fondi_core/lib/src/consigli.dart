/// Consigli finanziari generati da regole trasparenti sui movimenti.
///
/// Ogni consiglio porta con sé il dato da cui nasce ([Consiglio.dato]).
/// Sono informazioni generali, non consulenza finanziaria personalizzata.
library;

import 'abbonamenti.dart' show Rincaro, confrontoBolletta;
import 'denaro.dart';
import 'fondo_emergenza.dart';
import 'regole.dart';
import 'ricorrenze.dart';
import 'stagionalita.dart';

enum TonoConsiglio {
  /// Qualcosa da guardare subito (risparmio negativo, rincari, fondo scoperto).
  attenzione,

  /// Un'idea per spendere meno o organizzarsi meglio.
  suggerimento,

  /// Una conferma: le cose vanno bene.
  positivo,
}

/// Cosa può fare l'app quando si tocca il consiglio.
enum AzioneConsiglio {
  /// Apre l'editor di un obiettivo "Fondo emergenze" con l'importo proposto.
  creaFondoEmergenze,

  /// Apre la sezione Scadenze.
  apriScadenze,

  /// Apre il dettaglio della categoria ([Consiglio.categoryId]).
  apriCategoria,

  /// Apre le spese detraibili per il 730.
  apriDetraibili,

  /// Aggiorna l'importo della scadenza [Consiglio.riferimentoId] a
  /// [Consiglio.importoCent]: il prezzo e' cambiato e la scadenza non lo sa.
  aggiornaScadenza,

  /// Apre la pagina Banca (il saldo di un conto collegato non corrisponde).
  apriBanca,
}

class Consiglio {
  const Consiglio({
    required this.chiave,
    required this.tipo,
    required this.tono,
    required this.priorita,
    required this.titolo,
    required this.testo,
    required this.dato,
    required this.periodo,
    this.azione,
    this.importoCent,
    this.categoryId,
    this.riferimentoId,
  });

  /// Identifica il consiglio per nasconderlo: cambia quando cambia il fatto
  /// (un nuovo mese, un nuovo rincaro), così un consiglio nascosto non torna
  /// uguale ma uno nuovo sì.
  final String chiave;

  /// Famiglia del consiglio, es. `fondo_emergenza`, `categoria_in_crescita`.
  final String tipo;
  final TonoConsiglio tono;

  /// Più alto = più importante. I primi tre sono i "punti di attenzione".
  final int priorita;
  final String titolo;
  final String testo;

  /// Il dato da cui nasce, mostrato come "Perché".
  final String dato;

  /// Primo giorno del mese a cui si riferisce.
  final DateTime periodo;
  final AzioneConsiglio? azione;

  /// Importo proposto dall'azione (es. l'obiettivo del fondo emergenze, il
  /// nuovo importo della scadenza).
  final int? importoCent;
  final String? categoryId;

  /// La scadenza a cui si riferisce (per [AzioneConsiglio.aggiornaScadenza]).
  final String? riferimentoId;

  @override
  String toString() => 'Consiglio($chiave, $priorita, $titolo)';
}

/// Entrate e spese di un mese completo.
class MeseConsigli {
  const MeseConsigli({
    required this.mese,
    required this.entrateCent,
    required this.usciteCent,
    this.essenzialiCent = 0,
    this.importantiCent = 0,
    this.perCategoria = const {},
  });

  /// Primo giorno del mese.
  final DateTime mese;
  final int entrateCent;

  /// Spese nette (positive), giroconti esclusi.
  final int usciteCent;

  /// Parte delle spese in categorie essenziali (casa, utenze, spesa, salute...).
  final int essenzialiCent;

  /// Parte delle spese in categorie importanti ma non essenziali (telefono,
  /// carburante, vestiti, manutenzione): con le essenziali fanno le necessita'.
  final int importantiCent;

  /// Spesa netta (positiva) per categoria di secondo livello.
  final Map<String, int> perCategoria;

  bool get vuoto => entrateCent == 0 && usciteCent == 0;
}

/// Una scadenza con i pagamenti già collegati.
class RicorrenzaConsigli {
  const RicorrenzaConsigli({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.importoCent,
    required this.frequenza,
    this.categoryId,
    this.nomeCategoria,
    this.pagamenti = const [],
  });

  final String id;
  final String nome;

  /// abbonamento, bolletta, affitto, mutuo, rata, assicurazione, tassa, stipendio, altro.
  final String tipo;

  /// Importo previsto, negativo per le spese.
  final int importoCent;
  final Frequenza frequenza;
  final String? categoryId;
  final String? nomeCategoria;

  /// Pagamenti collegati: data e importo pagato (positivo), dal più vecchio.
  final List<(DateTime, int)> pagamenti;

  bool get spesa => importoCent < 0;
}

/// Una spesa singola (non di una scadenza), per trovare quelle insolite.
class SpesaConsigli {
  const SpesaConsigli({
    required this.id,
    required this.data,
    required this.descrizione,
    required this.importoCent,
    this.categoryId,
  });

  final String id;
  final DateTime data;
  final String descrizione;

  /// Positivo.
  final int importoCent;
  final String? categoryId;
}

/// Tutto quello che serve alle regole, già letto dal database.
class DatiConsigli {
  const DatiConsigli({
    required this.oggi,
    required this.mesi,
    this.nomiCategorie = const {},
    this.saldoCorrentiCent = 0,
    this.saldoRisparmiCent = 0,
    this.ricorrenze = const [],
    this.annoDetraibili,
    this.detraibili = const {},
    this.spese = const [],
    this.entrateAbitualiCent = 0,
    this.prossimeScadenzeCent = 0,
    this.fondoSuMisura,
    this.stagionalita,
  });

  /// Scadenze da pagare nei prossimi 30 giorni (positivo), per vedere se il
  /// saldo dei conti correnti le copre.
  final int prossimeScadenzeCent;

  /// Quanti mesi di spese deve coprire il fondo emergenza secondo la
  /// situazione (null: consiglio generico, da 3 a 6 mesi).
  final FondoSuMisura? fondoSuMisura;

  /// Com'e' di solito ogni mese dell'anno (null con meno di un anno di dati).
  final Stagionalita? stagionalita;

  /// Spese singole degli ultimi mesi (senza scadenza), dal piu' vecchio.
  final List<SpesaConsigli> spese;

  final DateTime oggi;

  /// Mesi completi (il mese in corso escluso), dal più vecchio; di solito gli ultimi 6.
  /// Un primo mese cominciato a meta' arriva vuoto: racconta solo un pezzo di mese.
  final List<MeseConsigli> mesi;

  /// Entrate di un mese normale, le stesse del piano di risparmio, cosi' salute
  /// e piano parlano dello stesso mese (0 = non note: media dei mesi).
  final int entrateAbitualiCent;
  final Map<String, String> nomiCategorie;

  /// Saldo dei conti correnti (soldi per le spese di tutti i giorni).
  final int saldoCorrentiCent;

  /// Saldo di salvadanai e conti di risparmio.
  final int saldoRisparmiCent;
  final List<RicorrenzaConsigli> ricorrenze;

  /// Anno fiscale delle spese detraibili (quello del prossimo 730).
  final int? annoDetraibili;

  /// Spesa per voce del 730 (es. "Spese sanitarie") nell'anno [annoDetraibili].
  final Map<String, int> detraibili;
}

String _mese(DateTime m) => '${nomeMese(m.month)} ${m.year}';
String _e(int cent) => formattaEuro(cent);

/// Euro arrotondati per eccesso alle decine, senza centesimi: "1.230 €".
String _eTondo(int cent) => formattaEuro(arrotondaDieci(cent)).replaceFirst(',00', '');

/// Arrotonda per eccesso a 10 € (in centesimi).
int arrotondaDieci(int cent) => ((cent + 999) ~/ 1000) * 1000;

String _percento(double x) => '${(x * 100).round()}%';

/// Numero con una cifra decimale all'italiana: 2,4.
String _decimale(double x) {
  final s = x.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s.replaceFirst('.', ',');
}

String _soglia(DateTime oggi) => '${oggi.year}-${oggi.month.toString().padLeft(2, '0')}';

/// Genera i consigli, dal più importante.
List<Consiglio> generaConsigli(DatiConsigli d) {
  // si parte dal primo mese con movimenti: prima l'app non aveva dati
  final primo = d.mesi.indexWhere((m) => !m.vuoto);
  final mesi = primo < 0 ? const <MeseConsigli>[] : d.mesi.sublist(primo);
  final meseCorrente = DateTime(d.oggi.year, d.oggi.month);
  final out = <Consiglio>[
    ..._fondoEmergenza(d, mesi, meseCorrente),
    ..._tassoRisparmio(mesi),
    ..._categorieInCrescita(d, mesi),
    ..._abbonamenti(d, meseCorrente),
    ..._rincari(d),
    ..._detraibili(d, meseCorrente),
    ..._speseAnomale(d),
    ..._stagionalita(d, meseCorrente),
  ];
  out.sort((a, b) => b.priorita.compareTo(a.priorita));
  return out;
}

/// Testo del negozio per confrontare le spese: la prima parola senza numeri se
/// e' lunga (cosi' "ESSELUNGA 1234 MILANO" e "ESSELUNGA 99 ROMA" vanno
/// insieme), altrimenti le prime due ("bar centrale").
String testoNegozio(String descrizione) {
  final parole = [
    for (final p in normalizzaTesto(descrizione).split(' '))
      if (p.isNotEmpty && !RegExp(r'\d').hasMatch(p)) p,
  ];
  if (parole.isEmpty) return '';
  return parole.first.length >= 5 ? parole.first : parole.take(2).join(' ');
}

/// Spese degli ultimi 30 giorni molto piu' alte del solito nello stesso negozio:
/// almeno 2,5 volte la mediana delle spese precedenti (almeno 4) e 30 € in piu'.
List<SpesaAnomala> trovaSpeseAnomale(List<SpesaConsigli> spese, {required DateTime oggi}) {
  final o = DateTime(oggi.year, oggi.month, oggi.day);
  final dal = DateTime(o.year, o.month, o.day - 30);
  final perNegozio = <String, List<SpesaConsigli>>{};
  for (final x in spese) {
    final t = testoNegozio(x.descrizione);
    if (t.isEmpty || x.importoCent <= 0) continue;
    (perNegozio[t] ??= []).add(x);
  }
  final out = <SpesaAnomala>[];
  for (final e in perNegozio.entries) {
    final elenco = e.value..sort((a, b) => a.data.compareTo(b.data));
    for (var i = 0; i < elenco.length; i++) {
      final x = elenco[i];
      if (x.data.isBefore(dal) || x.data.isAfter(o)) continue;
      final prima = [
        for (final p in elenco.take(i))
          if (p.data.isBefore(x.data)) p.importoCent,
      ]..sort();
      if (prima.length < 4) continue;
      final mediana = prima[prima.length ~/ 2];
      if (x.importoCent >= mediana * 2.5 && x.importoCent - mediana >= 3000) {
        out.add(SpesaAnomala(x, mediana, prima.length));
      }
    }
  }
  out.sort((a, b) => (b.spesa.importoCent - b.solitoCent).compareTo(a.spesa.importoCent - a.solitoCent));
  return out;
}

class SpesaAnomala {
  const SpesaAnomala(this.spesa, this.solitoCent, this.confronti);
  final SpesaConsigli spesa;

  /// Spesa abituale nello stesso negozio (mediana).
  final int solitoCent;
  final int confronti;

  double get volte => solitoCent <= 0 ? 0 : spesa.importoCent / solitoCent;
}

List<Consiglio> _speseAnomale(DatiConsigli d) => [
      for (final a in trovaSpeseAnomale(d.spese, oggi: d.oggi).take(3))
        Consiglio(
          chiave: 'spesa_anomala:${a.spesa.id}',
          tipo: 'spesa_anomala',
          tono: TonoConsiglio.attenzione,
          priorita: 50 + ((a.spesa.importoCent - a.solitoCent) ~/ 5000).clamp(0, 20),
          titolo: 'Spesa insolita: ${a.spesa.descrizione.trim()} ${_e(a.spesa.importoCent)}',
          testo: 'Di solito lì spendi circa ${_e(a.solitoCent)}. Se non era prevista, controlla che '
              'l\'importo sia giusto e che non sia un addebito sbagliato.',
          dato:
              'Il ${a.spesa.data.day} ${nomeMese(a.spesa.data.month)}: ${_decimale(a.volte)} volte la spesa '
              'abituale (mediana di ${a.confronti} spese)',
          periodo: DateTime(a.spesa.data.year, a.spesa.data.month),
          categoryId: a.spesa.categoryId,
        ),
    ];

/// RF-70 e RF-74: risparmi liquidi contro 3-6 mesi di spese essenziali.
List<Consiglio> _fondoEmergenza(DatiConsigli d, List<MeseConsigli> mesi, DateTime meseCorrente) {
  if (mesi.isEmpty) return const [];
  final ultimi = mesi.length > 6 ? mesi.sublist(mesi.length - 6) : mesi;
  final essenziali = ultimi.fold<int>(0, (t, m) => t + m.essenzialiCent) ~/ ultimi.length;
  final uscite = ultimi.fold<int>(0, (t, m) => t + m.usciteCent) ~/ ultimi.length;
  // senza categorie essenziali si usa la spesa totale, dicendolo
  final soloEssenziali = essenziali > 0;
  final base = soloEssenziali ? essenziali : uscite;
  if (base <= 0) return const [];
  final etichetta = soloEssenziali ? 'spese essenziali' : 'spese';
  final liquidi = (d.saldoCorrentiCent < 0 ? 0 : d.saldoCorrentiCent) + d.saldoRisparmiCent;
  final coperti = liquidi / base;
  final periodo = ultimi.length == 1 ? 'nell\'ultimo mese' : 'negli ultimi ${ultimi.length} mesi';
  final dato = 'Saldo dei conti ${_e(liquidi)} · $etichetta medie ${_e(base)} al mese $periodo'
      '${soloEssenziali ? ' (casa, utenze, spesa, salute, trasporti...)' : ''}';
  final chiave = 'fondo_emergenza:${_soglia(meseCorrente)}';
  // su misura: i mesi dalle risposte sulla propria situazione; se no da 3 a 6
  final suMisura = d.fondoSuMisura?.suMisura ?? false;
  final mesiConsigliati = suMisura ? d.fondoSuMisura!.mesi : 6;
  final consigliato = suMisura ? '$mesiConsigliati mesi' : 'da 3 a 6 mesi';
  if (coperti < 3) {
    final obiettivo = arrotondaDieci(base * 3);
    return [
      Consiglio(
        chiave: chiave,
        tipo: 'fondo_emergenza',
        tono: TonoConsiglio.attenzione,
        priorita: coperti < 1 ? 95 : 85,
        titolo: coperti < 0.1
            ? 'Fondo emergenza: ancora da costruire'
            : 'Fondo emergenza: copre ${_decimale(coperti)} ${coperti >= 0.95 && coperti < 1.05 ? 'mese' : 'mesi'}',
        testo: 'Per gli imprevisti conviene avere da parte $consigliato di $etichetta'
            '${suMisura ? ' (su misura per la tua situazione)' : ''}, '
            'per cominciare almeno ${_eTondo(obiettivo)}: ne mancano ${_eTondo(obiettivo - liquidi)}. '
            'Un obiettivo di risparmio ti aiuta ad arrivarci un po\' al mese.',
        dato: dato,
        periodo: meseCorrente,
        azione: AzioneConsiglio.creaFondoEmergenze,
        importoCent: suMisura ? arrotondaDieci(base * mesiConsigliati) : obiettivo,
      ),
    ];
  }
  if (suMisura && coperti < mesiConsigliati) {
    final obiettivo = arrotondaDieci(base * mesiConsigliati);
    return [
      Consiglio(
        chiave: chiave,
        tipo: 'fondo_emergenza',
        tono: TonoConsiglio.suggerimento,
        priorita: 60,
        titolo: 'Fondo emergenza: ${_decimale(coperti)} mesi, per te ne servono $mesiConsigliati',
        testo: 'Con la tua situazione conviene avere da parte $mesiConsigliati mesi di $etichetta, '
            'cioè ${_eTondo(obiettivo)}: ne mancano ${_eTondo(obiettivo - liquidi)}.',
        dato: dato,
        periodo: meseCorrente,
        azione: AzioneConsiglio.creaFondoEmergenze,
        importoCent: obiettivo,
      ),
    ];
  }
  // oltre i mesi consigliati, più il mese da pagare: liquidità che potrebbe lavorare
  final ferma = liquidi - base * mesiConsigliati - uscite;
  if (coperti > mesiConsigliati && ferma >= 100000) {
    return [
      Consiglio(
        chiave: 'liquidita_ferma:${_soglia(meseCorrente)}',
        tipo: 'liquidita_ferma',
        tono: TonoConsiglio.suggerimento,
        priorita: 50,
        titolo: 'Circa ${_eTondo(ferma)} fermi oltre il fondo emergenza',
        testo: 'Il fondo emergenza è coperto (${_decimale(coperti)} mesi) e oltre alle spese del mese '
            'restano circa ${_eTondo(ferma)} sui conti. Puoi dargli uno scopo con un obiettivo '
            'di risparmio, oppure valutare un conto deposito.',
        dato: dato,
        periodo: meseCorrente,
      ),
    ];
  }
  return [
    Consiglio(
      chiave: chiave,
      tipo: 'fondo_emergenza',
      tono: TonoConsiglio.positivo,
      priorita: 20,
      titolo: 'Fondo emergenza a posto: ${_decimale(coperti)} mesi',
      testo: suMisura
          ? 'I conti coprono i $mesiConsigliati mesi di $etichetta su misura per la tua situazione.'
          : 'I conti coprono da 3 a 6 mesi di $etichetta: è la riserva consigliata per gli imprevisti.',
      dato: dato,
      periodo: meseCorrente,
    ),
  ];
}

/// "del mese prima" / "dei 3 mesi prima".
String _deiMesiPrima(int n) => n == 1 ? 'del mese prima' : 'dei $n mesi prima';

/// RF-71: tasso di risparmio dell'ultimo mese contro la media dei 6 precedenti.
List<Consiglio> _tassoRisparmio(List<MeseConsigli> mesi) {
  if (mesi.isEmpty) return const [];
  final ultimo = mesi.last;
  if (ultimo.entrateCent <= 0) return const [];
  final tasso = (ultimo.entrateCent - ultimo.usciteCent) / ultimo.entrateCent;
  final prima = [
    for (final m in mesi.sublist(mesi.length - 1 - (mesi.length - 1).clamp(0, 6), mesi.length - 1))
      if (m.entrateCent > 0) m,
  ];
  final entratePrima = prima.fold<int>(0, (t, m) => t + m.entrateCent);
  final media =
      prima.isEmpty ? null : (entratePrima - prima.fold<int>(0, (t, m) => t + m.usciteCent)) / entratePrima;
  final nome = _mese(ultimo.mese);
  final chiave = 'tasso_risparmio:${_soglia(ultimo.mese)}';
  final dato = 'Entrate ${_e(ultimo.entrateCent)} · uscite ${_e(ultimo.usciteCent)} a $nome'
      '${media == null ? '' : ' · media ${_deiMesiPrima(prima.length)}: ${_percento(media)}'}';
  if (tasso < 0) {
    return [
      Consiglio(
        chiave: chiave,
        tipo: 'tasso_risparmio',
        tono: TonoConsiglio.attenzione,
        priorita: 80,
        titolo: 'A $nome è uscito più di quanto è entrato',
        testo: 'Le uscite hanno superato le entrate di ${_e(ultimo.usciteCent - ultimo.entrateCent)}. '
            'Se non era una spesa straordinaria, guarda le categorie cresciute di più.',
        dato: dato,
        periodo: ultimo.mese,
      ),
    ];
  }
  if (media != null && tasso < media - 0.05) {
    // risparmiare comunque un quinto delle entrate non è un allarme
    final ancoraBuono = tasso >= 0.2;
    return [
      Consiglio(
        chiave: chiave,
        tipo: 'tasso_risparmio',
        tono: ancoraBuono ? TonoConsiglio.suggerimento : TonoConsiglio.attenzione,
        priorita: ancoraBuono ? 40 : 65,
        titolo: 'Risparmio in calo a $nome: ${_percento(tasso)}',
        testo: 'Hai messo da parte il ${_percento(tasso)} delle entrate, contro il ${_percento(media)} '
            '${prima.length == 1 ? 'del mese prima' : 'dei mesi prima'}.',
        dato: dato,
        periodo: ultimo.mese,
      ),
    ];
  }
  final meglio = media != null && tasso > media + 0.05;
  return [
    Consiglio(
      chiave: chiave,
      tipo: 'tasso_risparmio',
      tono: TonoConsiglio.positivo,
      priorita: meglio ? 30 : 15,
      titolo: meglio
          ? 'Risparmio in crescita a $nome: ${_percento(tasso)}'
          : 'A $nome hai risparmiato il ${_percento(tasso)} delle entrate',
      testo: meglio
          ? prima.length == 1
              ? 'Meglio del mese prima (${_percento(media)}).'
              : 'Meglio della media dei mesi prima (${_percento(media)}).'
          : 'Un buon riferimento è almeno il 10-20% delle entrate.',
      dato: dato,
      periodo: ultimo.mese,
    ),
  ];
}

/// RF-72: categorie cresciute di almeno il 30% (e 30 €) sulla media dei 3 mesi prima.
List<Consiglio> _categorieInCrescita(DatiConsigli d, List<MeseConsigli> mesi) {
  if (mesi.length < 3) return const [];
  final ultimo = mesi.last;
  final prima = mesi.sublist(mesi.length - 1 - (mesi.length - 1).clamp(0, 3), mesi.length - 1);
  final candidati = <(String, int, int)>[];
  for (final e in ultimo.perCategoria.entries) {
    final media = prima.fold<int>(0, (t, m) => t + (m.perCategoria[e.key] ?? 0)) ~/ prima.length;
    if (media <= 0) continue;
    final diff = e.value - media;
    if (e.value >= media * 1.3 && diff >= 3000) candidati.add((e.key, e.value, media));
  }
  candidati.sort((a, b) => (b.$2 - b.$3).compareTo(a.$2 - a.$3));
  final nome = _mese(ultimo.mese);
  return [
    for (final (id, speso, media) in candidati.take(3))
      Consiglio(
        chiave: 'categoria_in_crescita:${_soglia(ultimo.mese)}:$id',
        tipo: 'categoria_in_crescita',
        tono: TonoConsiglio.attenzione,
        // più è grande l'aumento, più sale (fino a 75)
        priorita: 55 + ((speso - media) ~/ 5000).clamp(0, 20),
        // su una base quasi nulla (o con aumenti di dieci volte) la percentuale non
        // dice niente: meglio i due importi
        titolo: media < 2000 || speso >= media * 10
            ? '${d.nomiCategorie[id] ?? 'Una categoria'}: da ${_e(media)} a ${_e(speso)} a $nome'
            : '${d.nomiCategorie[id] ?? 'Una categoria'}: +${_percento((speso - media) / media)} a $nome',
        testo: 'Hai speso ${_e(speso)}, cioè ${_e(speso - media)} in più della media '
            '${_deiMesiPrima(prima.length)}.',
        dato: 'Media ${prima.map((m) => nomeMese(m.mese.month)).join(', ')}: ${_e(media)} al mese',
        periodo: ultimo.mese,
        azione: AzioneConsiglio.apriCategoria,
        categoryId: id,
      ),
  ];
}

/// RF-73: abbonamenti doppi nella stessa categoria e costo annuo degli abbonamenti.
List<Consiglio> _abbonamenti(DatiConsigli d, DateTime meseCorrente) {
  final abbonamenti = [
    for (final r in d.ricorrenze)
      if (r.spesa && r.tipo == 'abbonamento') r,
  ];
  final out = <Consiglio>[];
  final perCategoria = <String, List<RicorrenzaConsigli>>{};
  for (final r in abbonamenti) {
    if (r.categoryId case final c?) (perCategoria[c] ??= []).add(r);
  }
  for (final MapEntry(key: categoria, value: elenco) in perCategoria.entries) {
    if (elenco.length < 2) continue;
    final mensile = elenco.fold<int>(0, (t, r) => t - mensileEquivalenteCent(r.importoCent, r.frequenza));
    final nomi = [for (final r in elenco) r.nome];
    final ids = [for (final r in elenco) r.id]..sort();
    final cosa = elenco.first.nomeCategoria ?? d.nomiCategorie[categoria] ?? 'stesso tipo';
    out.add(
      Consiglio(
        chiave: 'abbonamenti_doppi:${ids.join('+')}',
        tipo: 'abbonamenti_doppi',
        tono: TonoConsiglio.suggerimento,
        priorita: 45,
        titolo: '${elenco.length} abbonamenti di $cosa',
        testo: '${nomi.sublist(0, nomi.length - 1).join(', ')} e ${nomi.last} costano insieme '
            '${_e(mensile)} al mese. Ti servono tutti?',
        dato: 'Scadenze attive nella stessa categoria',
        periodo: meseCorrente,
        azione: AzioneConsiglio.apriScadenze,
      ),
    );
  }
  if (abbonamenti.length >= 2) {
    final mensile = abbonamenti.fold<int>(
      0,
      (t, r) => t - mensileEquivalenteCent(r.importoCent, r.frequenza),
    );
    out.add(
      Consiglio(
        chiave: 'abbonamenti_totale:${meseCorrente.year}',
        tipo: 'abbonamenti_totale',
        tono: TonoConsiglio.suggerimento,
        priorita: 25,
        titolo: 'Abbonamenti: ${_e(mensile * 12)} all\'anno',
        testo: '${abbonamenti.length} abbonamenti attivi, ${_e(mensile)} al mese. Una volta l\'anno '
            'conviene ripassarli e disdire quelli che usi poco.',
        dato: abbonamenti.map((r) => r.nome).join(', '),
        periodo: meseCorrente,
        azione: AzioneConsiglio.apriScadenze,
      ),
    );
  }
  return out;
}

/// Mesi dell'anno in cui si spende di solito di piu' (regali a dicembre,
/// viaggi d'estate, riscaldamento): un avviso nel mese caro e, dal 15 del
/// mese prima, uno per prepararsi.
List<Consiglio> _stagionalita(DatiConsigli d, DateTime meseCorrente) {
  final s = d.stagionalita;
  if (s == null) return const [];
  final out = <Consiglio>[];
  void avvisa(DateTime mese, {required bool prossimo}) {
    final m = s.perMese(mese.month);
    if (!m.caro) return;
    final perche = [
      for (final c in m.categorie.take(2))
        if (d.nomiCategorie[c.id] case final nome?) '$nome (+${_e(c.extraCent)})',
    ];
    out.add(
      Consiglio(
        chiave: 'stagionalita:${mese.year}-${mese.month.toString().padLeft(2, '0')}',
        tipo: 'stagionalita',
        tono: TonoConsiglio.suggerimento,
        priorita: prossimo ? 35 : 42,
        titolo: prossimo
            ? 'A ${m.nome} di solito spendi ${_e(m.extraCent)} in più'
            : 'Questo mese di solito spendi ${_e(m.extraCent)} in più',
        testo: 'Negli anni passati a ${m.nome} le uscite sono state in media ${_e(m.mediaCent)}, contro '
            '${_e(s.mediaMensileCent)} di un mese normale'
            '${perche.isEmpty ? '' : ': soprattutto ${perche.join(' e ')}'}. '
            '${prossimo ? 'Mettere da parte qualcosa adesso evita di arrivarci corti.' : 'La previsione di fine mese ne tiene già conto.'}',
        dato: 'Media delle uscite per mese dell\'anno su ${s.mesiOsservati} mesi'
            '${s.affidabile ? '' : ' (ancora pochi: ogni mese è stato visto una volta sola)'}',
        periodo: mese,
        importoCent: m.extraCent,
      ),
    );
  }

  avvisa(meseCorrente, prossimo: false);
  if (d.oggi.day >= 15) avvisa(DateTime(meseCorrente.year, meseCorrente.month + 1), prossimo: true);
  return out;
}

/// RF-73: rincari di abbonamenti e canoni, bollette più alte del solito.
List<Consiglio> _rincari(DatiConsigli d) {
  final out = <Consiglio>[];
  for (final r in d.ricorrenze) {
    if (!r.spesa || r.pagamenti.length < 2 || r.tipo == 'stipendio') continue;
    final (data, ultimo) = r.pagamenti.last;
    final precedenti = r.pagamenti.sublist(0, r.pagamenti.length - 1);
    final mese = DateTime(data.year, data.month);
    final chiave = 'rincaro:${r.id}:${data.toIso8601String().substring(0, 10)}';
    if (r.tipo == 'bolletta') {
      // le bollette variano: si confronta con lo stesso periodo dell'anno scorso
      // (se c'e') o con la media delle ultime tre
      final c = confrontoBolletta(r.pagamenti)!;
      final media = c.riferimentoCent;
      final annoScorso = c.motivo == Rincaro.motivoAnnoScorso;
      if (media > 0 && ultimo >= media * 1.2 && ultimo - media >= 500) {
        final ultime = precedenti.length > 3 ? precedenti.sublist(precedenti.length - 3) : precedenti;
        out.add(
          Consiglio(
            chiave: chiave,
            tipo: 'bolletta_alta',
            tono: TonoConsiglio.attenzione,
            priorita: 55,
            titolo: media < 1000
                ? '${r.nome}: ultima bolletta più alta (da ${_e(media)} a ${_e(ultimo)})'
                : '${r.nome}: ultima bolletta più alta (+${_percento((ultimo - media) / media)})',
            testo:
                'Hai pagato ${_e(ultimo)} contro ${annoScorso ? 'i ${_e(media)} dello stesso periodo dell\'anno scorso' : 'una media di ${_e(media)}'}. '
                'Controlla i consumi o se è cambiata l\'offerta: a volte conviene confrontare altre tariffe.',
            dato: annoScorso
                ? 'Un anno fa (${c.data.day} ${nomeMese(c.data.month)} ${c.data.year}): ${_e(media)} · '
                    'ora: ${_e(ultimo)}'
                : 'Ultimi pagamenti: ${[...ultime, r.pagamenti.last].map((p) => _e(p.$2)).join(' · ')}',
            periodo: mese,
            azione: AzioneConsiglio.apriScadenze,
          ),
        );
      }
      continue;
    }
    // importo fisso: basta un aumento rispetto al pagamento prima
    final prima = precedenti.last.$2;
    if (prima > 0 && ultimo >= prima * 1.03 && ultimo - prima >= 50) {
      // la scadenza e' ancora salvata col prezzo vecchio: previsione e piano la contano per meno
      final daAggiornare = -r.importoCent != ultimo;
      out.add(
        Consiglio(
          chiave: chiave,
          tipo: 'rincaro',
          tono: TonoConsiglio.attenzione,
          priorita: 60,
          titolo: '${r.nome} è aumentato: da ${_e(prima)} a ${_e(ultimo)}',
          testo: 'Sono ${_e(((ultimo - prima) * r.frequenza.voltePerAnno).round())} in più all\'anno. '
              'Se non ti torna, controlla la comunicazione del fornitore o valuta un\'alternativa.'
              '${daAggiornare ? ' La scadenza è ancora salvata a ${_e(-r.importoCent)}.' : ''}',
          dato:
              'Pagamento del ${data.day} ${nomeMese(data.month)} ${data.year} (+${_percento((ultimo - prima) / prima)})',
          periodo: mese,
          azione: daAggiornare ? AzioneConsiglio.aggiornaScadenza : AzioneConsiglio.apriScadenze,
          importoCent: daAggiornare ? ultimo : null,
          riferimentoId: r.id,
        ),
      );
    }
  }
  return out;
}

/// RF-75: spese detraibili raccolte per il 730.
List<Consiglio> _detraibili(DatiConsigli d, DateTime meseCorrente) {
  final anno = d.annoDetraibili;
  final voci = d.detraibili.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (anno == null || voci.isEmpty) return const [];
  final totale = voci.fold<int>(0, (t, e) => t + e.value);
  // da aprile a settembre si presenta il 730: il promemoria sale
  final stagione = meseCorrente.year == anno + 1 && meseCorrente.month >= 4 && meseCorrente.month <= 9;
  return [
    Consiglio(
      chiave: 'spese_730:$anno',
      tipo: 'spese_730',
      tono: TonoConsiglio.suggerimento,
      priorita: stagione ? 58 : 22,
      titolo: 'Spese detraibili $anno: ${_e(totale)}',
      testo:
          '${stagione ? 'È il periodo del 730: controlla che queste spese compaiano nel precompilato. ' : ''}'
          'Conserva scontrini parlanti e fatture, servono per la detrazione.',
      dato: voci.map((e) => '${e.key} ${_e(e.value)}').join(' · '),
      periodo: meseCorrente,
      azione: AzioneConsiglio.apriDetraibili,
    ),
  ];
}
