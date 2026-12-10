/// Piano di risparmio variabile: ogni mese quanto mettere da parte, calcolato
/// sulle entrate vere del mese, sulle spese necessarie, sulle spese annuali da
/// accantonare, sul fondo emergenza e sugli obiettivi. Nei mesi con entrate in
/// piu' (tredicesima, premi) se ne mette da parte la maggior parte; nei mesi
/// stretti l'obiettivo scende, senza chiedere soldi che servono per vivere.
library;

import 'avvisi.dart';
import 'denaro.dart';
import 'giorni.dart';
import 'ricorrenze.dart' show nomeMese;

/// Quanto spingere sul risparmio.
enum IntensitaRisparmio {
  leggero('Leggero', 0.10, 0.25, 0.5, 3),
  equilibrato('Equilibrato', 0.20, 0.40, 0.7, 6),
  forte('Forte', 0.30, 0.60, 0.9, 6);

  const IntensitaRisparmio(this.nome, this.tassoMinimo, this.quotaMargine, this.quotaExtra, this.mesiFondo);
  final String nome;

  /// Almeno questa parte delle entrate abituali, se il margine lo permette.
  final double tassoMinimo;

  /// Parte del margine (entrate meno spese necessarie) da mettere da parte.
  final double quotaMargine;

  /// Parte delle entrate in piu' del solito da mettere da parte.
  final double quotaExtra;

  /// Mesi di spese necessarie da tenere come fondo emergenza.
  final int mesiFondo;

  String get descrizione => switch (this) {
        leggero => 'Almeno il 10% delle entrate e metà degli extra. Fondo emergenza di 3 mesi.',
        equilibrato => 'Almeno il 20% delle entrate e il 70% degli extra. Fondo emergenza di 6 mesi.',
        forte => 'Almeno il 30% delle entrate e il 90% degli extra. Fondo emergenza di 6 mesi.',
      };

  static IntensitaRisparmio daNome(String? nome) =>
      values.where((v) => v.name == nome).firstOrNull ?? IntensitaRisparmio.forte;
}

/// Un obiettivo con data e quanto chiede al mese.
class ObiettivoPiano {
  const ObiettivoPiano({required this.nome, required this.alMeseCent, this.scadenza});
  final String nome;
  final int alMeseCent;
  final DateTime? scadenza;
}

/// Dove vanno i soldi messi da parte, in ordine di priorita'.
enum TipoQuota { speseAnnuali, fondoBase, obiettivo, fondoCompleto, libero }

class QuotaPiano {
  const QuotaPiano(this.tipo, this.nome, this.importoCent, {this.richiestoCent});
  final TipoQuota tipo;
  final String nome;
  final int importoCent;

  /// Quanto servirebbe (per gli obiettivi: la quota mensile per arrivare in tempo).
  final int? richiestoCent;

  bool get incompleta => richiestoCent != null && importoCent < richiestoCent!;
}

class DatiPianoRisparmio {
  const DatiPianoRisparmio({
    required this.mese,
    required this.oggi,
    required this.entrateMeseCent,
    required this.entrateAbitualiCent,
    required this.necessitaCent,
    required this.accantonamentiCent,
    required this.liquidiCent,
    this.obiettivi = const [],
    this.fondoComeObiettivo = false,
    this.messoDaParteCent = 0,
    this.desideriSpesiCent = 0,
    this.desideriMediCent = 0,
  });

  /// Primo giorno del mese del piano.
  final DateTime mese;
  final DateTime oggi;

  /// Entrate del mese: arrivate finora piu' quelle fisse ancora attese.
  final int entrateMeseCent;

  /// Entrate di un mese normale (mediana degli ultimi mesi interi).
  final int entrateAbitualiCent;

  /// Spese necessarie medie al mese (essenziali e importanti).
  final int necessitaCent;

  /// Quota mensile per le spese annuali e quelle previste (bollo, assicurazione, vacanze).
  final int accantonamentiCent;

  /// Soldi sui conti e nei risparmi (il fondo emergenza di oggi).
  final int liquidiCent;
  final List<ObiettivoPiano> obiettivi;

  /// C'e' gia' un obiettivo per il fondo emergenze: niente quota a parte.
  final bool fondoComeObiettivo;

  /// Gia' messo da parte nel mese (verso risparmi e investimenti).
  final int messoDaParteCent;

  /// Spese discrezionali gia' fatte nel mese.
  final int desideriSpesiCent;

  /// Spese discrezionali medie al mese (per le simulazioni).
  final int desideriMediCent;

  DatiPianoRisparmio copia({
    int? entrateMeseCent,
    int? entrateAbitualiCent,
    int? necessitaCent,
    int? liquidiCent,
    int? desideriMediCent,
  }) =>
      DatiPianoRisparmio(
        mese: mese,
        oggi: oggi,
        entrateMeseCent: entrateMeseCent ?? this.entrateMeseCent,
        entrateAbitualiCent: entrateAbitualiCent ?? this.entrateAbitualiCent,
        necessitaCent: necessitaCent ?? this.necessitaCent,
        accantonamentiCent: accantonamentiCent,
        liquidiCent: liquidiCent ?? this.liquidiCent,
        obiettivi: obiettivi,
        fondoComeObiettivo: fondoComeObiettivo,
        messoDaParteCent: messoDaParteCent,
        desideriSpesiCent: desideriSpesiCent,
        desideriMediCent: desideriMediCent ?? this.desideriMediCent,
      );
}

class PianoRisparmio {
  const PianoRisparmio._({
    required this.dati,
    required this.intensita,
    required this.mesiFondo,
    required this.entrateCent,
    required this.extraCent,
    required this.margineCent,
    required this.obiettivoCent,
    required this.obiettivoIntensitaCent,
    required this.quote,
    required this.liberoPerDesideriCent,
  });

  final DatiPianoRisparmio dati;
  final IntensitaRisparmio intensita;

  /// Mesi di spese necessarie che il fondo emergenza deve coprire (dall'intensita' o su misura).
  final int mesiFondo;

  /// Entrate usate per il mese (quelle vere, o le abituali se mancano).
  final int entrateCent;

  /// Entrate in piu' del solito (tredicesima, premi).
  final int extraCent;

  /// Entrate meno spese necessarie.
  final int margineCent;

  /// Da mettere da parte nel mese.
  final int obiettivoCent;

  /// Quanto chiederebbe l'intensita' da sola, prima di alzare il piano per le
  /// spese previste e gli obiettivi con data.
  final int obiettivoIntensitaCent;
  final List<QuotaPiano> quote;

  /// Il piano e' dettato dalle spese previste e dagli obiettivi con data, non
  /// dall'intensita' scelta (le tre intensita' danno lo stesso importo).
  bool get guidatoDalleRichieste => obiettivoCent > obiettivoIntensitaCent;

  /// Quanto resta per i desideri nel mese, tolti necessita' e risparmio.
  final int liberoPerDesideriCent;

  double get tasso => entrateCent <= 0 ? 0 : obiettivoCent / entrateCent;
  int get mancanteCent => obiettivoCent > dati.messoDaParteCent ? obiettivoCent - dati.messoDaParteCent : 0;
  bool get raggiunto => obiettivoCent > 0 && dati.messoDaParteCent >= obiettivoCent;
  double get avanzamento =>
      obiettivoCent <= 0 ? 0 : (dati.messoDaParteCent / obiettivoCent).clamp(0, 1).toDouble();

  /// Desideri ancora spendibili nel mese e al giorno fino a fine mese.
  int get desideriRestantiCent => liberoPerDesideriCent - dati.desideriSpesiCent;
  int get giorniRestanti {
    final fine = DateTime(dati.mese.year, dati.mese.month + 1, 0).day;
    final o = dati.oggi;
    return o.year == dati.mese.year && o.month == dati.mese.month ? fine - o.day + 1 : fine;
  }

  int get desideriAlGiornoCent => desideriRestantiCent <= 0 ? 0 : desideriRestantiCent ~/ giorniRestanti;

  /// Il margine non basta nemmeno per le spese annuali.
  bool get meseStretto => margineCent + extraCent < dati.accantonamentiCent;

  /// Gli obiettivi con data chiedono piu' di quello che resta.
  List<QuotaPiano> get obiettiviScoperti => [
        for (final q in quote)
          if (q.tipo == TipoQuota.obiettivo && q.incompleta) q,
      ];

  /// Il consiglio piu' utile del mese, in una frase.
  String get consiglio {
    if (entrateCent <= 0) return 'Servono le entrate di almeno un mese per calcolare il piano.';
    if (meseStretto) {
      return 'Mese stretto: le spese necessarie lasciano solo ${formattaEuro(margineCent + extraCent)}. '
          'Metti da parte almeno ${formattaEuro(obiettivoCent)} per le spese annuali in arrivo.';
    }
    if (extraCent > 0) {
      return 'Questo mese entrano ${formattaEuro(extraCent)} in più del solito: mettine da parte '
          '${formattaEuro((extraCent * intensita.quotaExtra).round())} subito, prima che finiscano '
          'nelle spese di tutti i giorni.';
    }
    if (raggiunto) return 'Obiettivo del mese raggiunto: quello che metti da parte in più è un bonus.';
    final scoperti = obiettiviScoperti;
    if (scoperti.isNotEmpty) {
      return 'Per "${scoperti.first.nome}" servirebbero ${formattaEuro(scoperti.first.richiestoCent!)} al mese: '
          'sposta la data o scegli un\'intensità più alta.';
    }
    return 'Sposta ${formattaEuro(mancanteCent)} sui risparmi appena arriva lo stipendio: '
        'quello che resta è tuo da spendere.';
  }
}

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

/// Calcola il piano del mese con l'[intensita] scelta.
PianoRisparmio calcolaPianoRisparmio(DatiPianoRisparmio d,
    {IntensitaRisparmio intensita = IntensitaRisparmio.forte, int? mesiFondo}) {
  // il fondo su misura (da 3 a 9 mesi) vince sui mesi dell'intensita'
  final mesiDelFondo = mesiFondo ?? intensita.mesiFondo;
  final abituali = d.entrateAbitualiCent;
  final entrate = d.entrateMeseCent > 0 ? d.entrateMeseCent : abituali;
  // extra: oltre il 15% sopra un mese normale (variazioni piccole non contano)
  final extra = abituali > 0 && entrate > abituali * 1.15 ? entrate - abituali : 0;
  final base = entrate - extra;
  final margine = base - d.necessitaCent;
  final disponibile = _max(0, margine) + extra;

  var obiettivo =
      _max((base * intensita.tassoMinimo).round(), (_max(0, margine) * intensita.quotaMargine).round());
  obiettivo = _min(obiettivo, _max(0, margine));
  obiettivo += (extra * intensita.quotaExtra).round();
  final obiettivoIntensita = _min(obiettivo, disponibile);
  // le spese annuali arriveranno comunque: si accantonano per prime, se c'e' margine
  obiettivo = _max(obiettivo, _min(d.accantonamentiCent, disponibile));
  // obiettivi con data: se il margine lo permette si alza il piano per arrivarci in tempo
  final perObiettivi = d.obiettivi.fold<int>(0, (t, o) => t + o.alMeseCent);
  final minimoFondo = d.fondoComeObiettivo ? 0 : _max(0, d.necessitaCent * 3 - d.liquidiCent);
  final richiesto = d.accantonamentiCent + perObiettivi + _min(minimoFondo, (base * 0.1).round());
  if (richiesto > obiettivo) obiettivo = _min(richiesto, _max(obiettivo, (disponibile * 0.8).round()));
  obiettivo = _min(obiettivo, disponibile);

  // ripartizione in ordine di priorita'
  var resto = obiettivo;
  final quote = <QuotaPiano>[];
  void aggiungi(TipoQuota tipo, String nome, int voluto, {int? richiesto}) {
    final v = _min(resto, _max(0, voluto));
    if (v <= 0 && richiesto == null) return;
    resto -= v;
    quote.add(QuotaPiano(tipo, nome, v, richiestoCent: richiesto));
  }

  aggiungi(TipoQuota.speseAnnuali, 'Spese annuali e previste', d.accantonamentiCent);
  if (!d.fondoComeObiettivo) {
    // con degli obiettivi il fondo prende al massimo meta' di quello che resta
    aggiungi(
      TipoQuota.fondoBase,
      'Fondo emergenza (3 mesi)',
      d.obiettivi.isEmpty ? minimoFondo : _min(minimoFondo, resto ~/ 2),
    );
  }
  final ordinati = [...d.obiettivi]
    ..sort((a, b) => (a.scadenza ?? DateTime(9999)).compareTo(b.scadenza ?? DateTime(9999)));
  for (final o in ordinati) {
    aggiungi(TipoQuota.obiettivo, o.nome, o.alMeseCent, richiesto: o.alMeseCent);
  }
  if (!d.fondoComeObiettivo && mesiDelFondo > 3) {
    final completo = _max(0, d.necessitaCent * mesiDelFondo - d.liquidiCent - minimoFondo);
    aggiungi(TipoQuota.fondoCompleto, 'Fondo emergenza ($mesiDelFondo mesi)', completo);
  }
  aggiungi(TipoQuota.libero, 'Risparmio libero o investimenti', resto);

  return PianoRisparmio._(
    dati: d,
    intensita: intensita,
    mesiFondo: mesiDelFondo,
    entrateCent: entrate,
    extraCent: extra,
    margineCent: margine,
    obiettivoCent: obiettivo,
    obiettivoIntensitaCent: obiettivoIntensita,
    quote: quote,
    liberoPerDesideriCent: _max(0, entrate - d.necessitaCent - obiettivo),
  );
}

/// Giorni dopo lo stipendio in cui, se il piano e' ancora indietro, arriva un promemoria.
const giorniPromemoriaRisparmi = 7;

/// "Prima i risparmi": appena arriva lo stipendio, quanto spostare sui
/// risparmi secondo il piano; dopo [giorniPromemoriaRisparmi] giorni, se non
/// e' stata messa da parte almeno meta', un promemoria. Niente se il piano
/// e' gia' fatto o non chiede nulla.
List<Avviso> avvisiPianoRisparmio(PianoRisparmio piano, {DateTime? stipendio, required DateTime oggi}) {
  final m = piano.dati.mese;
  if (stipendio == null || stipendio.year != m.year || stipendio.month != m.month) return const [];
  if (piano.obiettivoCent <= 0 || piano.raggiunto) return const [];
  final chiave = 'risparmi:${m.year}-${m.month.toString().padLeft(2, '0')}';
  final mese = nomeMese(m.month);
  final giorni = giorniTra(stipendio, oggi);
  if (giorni < giorniPromemoriaRisparmi) {
    return [
      Avviso(
        chiave: chiave,
        tipo: TipoAvviso.primaIRisparmi,
        titolo: 'Stipendio arrivato: prima i risparmi',
        testo: 'Sposta ${formattaEuro(piano.mancanteCent)} sui risparmi adesso: è il piano di $mese '
            '(${formattaEuro(piano.obiettivoCent)} in tutto). Quello che resta è da spendere.',
      ),
    ];
  }
  if (piano.avanzamento >= 0.5) return const [];
  return [
    Avviso(
      chiave: '$chiave:promemoria',
      tipo: TipoAvviso.primaIRisparmi,
      titolo: 'Il piano di risparmio è indietro',
      testo: 'Mancano ${formattaEuro(piano.mancanteCent)} al piano di $mese: spostali ora, '
          'prima che finiscano nelle spese di tutti i giorni.',
    ),
  ];
}

/// Le ipotesi di un "E se...": tutte rispetto a oggi.
class IpotesiSe {
  const IpotesiSe({
    this.entrateCent = 0,
    this.speseFisseCent = 0,
    this.taglioDesideri = 0,
    this.unaTantumCent = 0,
  });

  /// Entrate in piu' (o in meno) al mese: un aumento, un lavoro nuovo, il part-time.
  final int entrateCent;

  /// Spese necessarie in piu' (o in meno) al mese: affitto, una rata, un abbonamento.
  final int speseFisseCent;

  /// Parte dei desideri tagliata (0,2 = un quinto in meno).
  final double taglioDesideri;

  /// Una spesa grande da pagare subito, dai risparmi.
  final int unaTantumCent;

  bool get vuota => entrateCent == 0 && speseFisseCent == 0 && taglioDesideri == 0 && unaTantumCent == 0;
}

/// Un numero prima e dopo le ipotesi.
class PrimaDopo<T extends num> {
  const PrimaDopo(this.prima, this.dopo);
  final T prima;
  final T dopo;
  num get differenza => dopo - prima;
}

class RisultatoSe {
  const RisultatoSe({
    required this.ipotesi,
    required this.pianoPrima,
    required this.pianoDopo,
    required this.restanoAlMese,
    required this.inUnAnno,
    required this.mesiFondo,
    required this.obiettiviInTempo,
  });

  final IpotesiSe ipotesi;
  final PianoRisparmio pianoPrima;
  final PianoRisparmio pianoDopo;

  /// Quanto resta ogni mese dopo spese necessarie e desideri.
  final PrimaDopo<int> restanoAlMese;

  /// Risparmi in piu' fra 12 mesi: quello che resta, tolte le spese annuali e la spesa una tantum.
  final PrimaDopo<int> inUnAnno;

  /// Mesi di spese necessarie coperti dai soldi liquidi.
  final PrimaDopo<double> mesiFondo;

  /// Obiettivi con data che il piano riesce a coprire.
  final PrimaDopo<int> obiettiviInTempo;

  /// Il piano dopo le ipotesi chiede piu' di quello che resta ogni mese.
  bool get pianoInSalita => pianoDopo.obiettivoCent > restanoAlMese.dopo;

  /// Quanto manca al mese per seguire il piano (0 se ci si sta dentro).
  int get mancaPerIlPiano =>
      pianoInSalita ? pianoDopo.obiettivoCent - (restanoAlMese.dopo < 0 ? 0 : restanoAlMese.dopo) : 0;
}

/// Simula le [ipotesi] sui dati del piano di oggi con l'[intensita] scelta.
/// Il confronto e' su un mese normale (entrate abituali, senza extra).
RisultatoSe simulaSe(
  DatiPianoRisparmio d,
  IpotesiSe ipotesi, {
  IntensitaRisparmio intensita = IntensitaRisparmio.forte,
  int? mesiFondo,
}) {
  final normali = d.entrateAbitualiCent > 0 ? d.entrateAbitualiCent : d.entrateMeseCent;
  final oggi = d.copia(entrateMeseCent: normali, entrateAbitualiCent: normali);
  final entrateDopo = _max(0, normali + ipotesi.entrateCent);
  final dopo = oggi.copia(
    entrateMeseCent: entrateDopo,
    entrateAbitualiCent: entrateDopo,
    necessitaCent: _max(0, d.necessitaCent + ipotesi.speseFisseCent),
    liquidiCent: d.liquidiCent - ipotesi.unaTantumCent,
    desideriMediCent: (d.desideriMediCent * (1 - ipotesi.taglioDesideri.clamp(0, 1))).round(),
  );
  final prima = calcolaPianoRisparmio(oggi, intensita: intensita, mesiFondo: mesiFondo);
  final simulato = calcolaPianoRisparmio(dopo, intensita: intensita, mesiFondo: mesiFondo);
  int resta(DatiPianoRisparmio x) => x.entrateAbitualiCent - x.necessitaCent - x.desideriMediCent;
  // in un anno: quello che resta tolte le spese annuali (bollo, assicurazione...) che arriveranno
  int anno(DatiPianoRisparmio x) => (resta(x) - x.accantonamentiCent) * 12;
  double mesi(DatiPianoRisparmio x) =>
      x.necessitaCent <= 0 ? 0 : (x.liquidiCent < 0 ? 0 : x.liquidiCent) / x.necessitaCent;
  int inTempo(PianoRisparmio p) =>
      p.quote.where((q) => q.tipo == TipoQuota.obiettivo && !q.incompleta).length;
  return RisultatoSe(
    ipotesi: ipotesi,
    pianoPrima: prima,
    pianoDopo: simulato,
    restanoAlMese: PrimaDopo(resta(oggi), resta(dopo)),
    inUnAnno: PrimaDopo(anno(oggi), anno(dopo) - ipotesi.unaTantumCent),
    mesiFondo: PrimaDopo(mesi(oggi), mesi(dopo)),
    obiettiviInTempo: PrimaDopo(inTempo(prima), inTempo(simulato)),
  );
}
