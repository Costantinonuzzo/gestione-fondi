/// Controllo degli abbonamenti e delle spese fisse: quanto costano in tutto,
/// quali sono aumentati (anche nel giro di un anno), quali bollette sono piu'
/// alte del solito, quali importi salvati sono da aggiornare, quali sembrano
/// doppi e quali non si pagano piu'.
library;

import 'giorni.dart';
import 'ricorrenze.dart';

/// Una scadenza come serve al controllo.
class VoceAbbonamento {
  const VoceAbbonamento({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.importoCent,
    required this.frequenza,
    this.spazio,
    this.categoryId,
    this.nomeCategoria,
    this.pagamenti = const [],
    this.importoStimato = false,
  });

  final String id;
  final String nome;

  /// abbonamento, bolletta, affitto, mutuo, rata, assicurazione, tassa, stipendio, altro.
  final String tipo;

  /// Negativo per le spese.
  final int importoCent;
  final Frequenza frequenza;

  /// Nome dello spazio (Personale, Casa...).
  final String? spazio;
  final String? categoryId;
  final String? nomeCategoria;

  /// Pagamenti collegati: data e importo pagato (positivo), dal piu' vecchio.
  final List<(DateTime, int)> pagamenti;

  /// L'importo cambia da un pagamento all'altro (bollette): non e' da aggiornare.
  final bool importoStimato;

  int get mensileCent => mensileEquivalenteCent(-importoCent, frequenza);
  int get annualeCent => (-importoCent * frequenza.voltePerAnno).round();
}

class Rincaro {
  const Rincaro(
    this.voce, {
    required this.primaCent,
    required this.dopoCent,
    required this.data,
    this.motivo = motivoPagamentoPrima,
  });
  final VoceAbbonamento voce;
  final int primaCent;
  final int dopoCent;

  /// Data dell'ultimo pagamento, quello piu' alto.
  final DateTime data;

  /// Con cosa si confronta l'ultimo pagamento: [motivoPagamentoPrima],
  /// [motivoAnnoScorso] (lo stesso periodo di un anno prima) o [motivoMedia]
  /// (la media delle ultime tre bollette).
  final String motivo;

  static const motivoPagamentoPrima = 'pagamento prima';
  static const motivoAnnoScorso = 'anno scorso';
  static const motivoMedia = 'media';

  double get percentuale => (dopoCent - primaCent) / primaCent;

  /// Quanto costa in piu' in un anno.
  int get inPiuAllAnnoCent => ((dopoCent - primaCent) * voce.frequenza.voltePerAnno).round();

  /// La scadenza e' ancora salvata con l'importo vecchio: la previsione e il
  /// piano la contano per meno di quanto costa.
  bool get aggiornabile => !voce.importoStimato && -voce.importoCent != dopoCent;
}

/// Una spesa fissa il cui importo salvato non e' piu' quello che si paga
/// (gli ultimi due pagamenti sono uguali tra loro e diversi dalla scadenza).
class ImportoDaAggiornare {
  const ImportoDaAggiornare(this.voce, {required this.nuovoCent, required this.dal});
  final VoceAbbonamento voce;

  /// Quanto si paga davvero (positivo).
  final int nuovoCent;

  /// Dal pagamento di questa data.
  final DateTime dal;

  int get attualeCent => -voce.importoCent;
  int get differenzaCent => nuovoCent - attualeCent;
}

/// Quanto e' cambiata una spesa fissa rispetto a circa un anno prima.
class RincaroAnnuale {
  const RincaroAnnuale(this.voce, {required this.primaCent, required this.dopoCent, required this.da});
  final VoceAbbonamento voce;

  /// Pagamento di circa un anno fa e data di quel pagamento.
  final int primaCent;
  final DateTime da;

  /// Ultimo pagamento.
  final int dopoCent;

  double get percentuale => (dopoCent - primaCent) / primaCent;
  int get inPiuAllAnnoCent => ((dopoCent - primaCent) * voce.frequenza.voltePerAnno).round();
}

class Doppione {
  const Doppione(this.motivo, this.voci);

  /// "stesso nome" o il nome della categoria in comune.
  final String motivo;
  final List<VoceAbbonamento> voci;
  bool get stessoNome => motivo == motivoStessoNome;
  int get mensileCent => voci.fold(0, (t, v) => t + v.mensileCent);

  static const motivoStessoNome = 'stesso nome';
}

class Fermo {
  const Fermo(this.voce, {required this.ultimo, required this.giorni});
  final VoceAbbonamento voce;

  /// Ultimo pagamento collegato.
  final DateTime ultimo;

  /// Giorni da allora.
  final int giorni;
}

class ControlloAbbonamenti {
  const ControlloAbbonamenti({
    required this.abbonamenti,
    required this.fisse,
    required this.rincari,
    required this.bollette,
    required this.daAggiornare,
    required this.rincariAnnuali,
    required this.doppioni,
    required this.fermi,
  });

  /// Gli abbonamenti (tipo abbonamento), dal piu' caro all'anno.
  final List<VoceAbbonamento> abbonamenti;

  /// Tutte le spese fisse (abbonamenti compresi), dalla piu' cara all'anno.
  final List<VoceAbbonamento> fisse;

  /// Spese a importo fisso il cui ultimo pagamento e' piu' alto di quello prima.
  final List<Rincaro> rincari;

  /// Bollette piu' alte dello stesso periodo dell'anno scorso o della media.
  final List<Rincaro> bollette;

  /// Importi salvati diversi da quello che si paga davvero (non gia' tra i rincari).
  final List<ImportoDaAggiornare> daAggiornare;

  /// Spese fisse cambiate rispetto a un anno prima, dalla piu' cresciuta.
  final List<RincaroAnnuale> rincariAnnuali;
  final List<Doppione> doppioni;
  final List<Fermo> fermi;

  int get abbonamentiMensiliCent => abbonamenti.fold(0, (t, v) => t + v.mensileCent);
  int get abbonamentiAnnualiCent => abbonamenti.fold(0, (t, v) => t + v.annualeCent);
  int get fisseMensiliCent => fisse.fold(0, (t, v) => t + v.mensileCent);
  int get segnalazioni =>
      rincari.length + bollette.length + daAggiornare.length + doppioni.length + fermi.length;

  /// Quanto costano in piu' all'anno, oggi, le spese fisse che un anno fa
  /// costavano [baseAnnuaCent] (negativo se nel complesso sono scese).
  int get aumentoAnnuoCent => rincariAnnuali.fold(0, (t, r) => t + r.inPiuAllAnnoCent);
  int get baseAnnuaCent =>
      rincariAnnuali.fold(0, (t, r) => t + (r.primaCent * r.voce.frequenza.voltePerAnno).round());
  double? get aumentoAnnuo => baseAnnuaCent <= 0 ? null : aumentoAnnuoCent / baseAnnuaCent;
}

String _nomeBase(String nome) {
  final parole = nome.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().split(' ');
  // "Netflix Premium" e "netflix" sono lo stesso servizio; "Abbonamento ATM" e
  // "Abbonamento Trenord" no: le parole generiche in testa non contano
  // "Canone conto" e "Canone carta" sono fatti solo di parole generiche:
  // allora conta il nome intero, cosi' non diventano un doppione
  return parole.firstWhere((p) => !_paroleGeneriche.contains(p), orElse: () => parole.join(' '));
}

/// Parole che non distinguono un servizio dall'altro, saltate in [_nomeBase].
const _paroleGeneriche = {
  'abbonamento', 'abb', 'abbonamenti', 'canone', 'quota', 'quote', 'corso', 'corsi', 'polizza',
  'assicurazione', //
  'rata', 'rate', 'tassa', 'tasse', 'bolletta', 'bollette', 'affitto', 'mutuo', 'prestito', 'contributi',
  'pagamento', 'addebito', 'fattura', 'bonifico', 'sepa', 'rid', 'carta', 'conto', 'servizio', 'spese',
  'spesa',
  'il', 'lo', 'la', 'i', 'gli', 'le', 'un', 'una', 'del', 'dello', 'della', 'dei', 'degli', 'delle', 'di',
  'da',
  'a', 'al', 'allo', 'alla', 'ai', 'agli', 'alle', 'per', 'con', 'su', 'in', 'e',
};

/// Tipi con importo fisso: un aumento si vede dal pagamento prima.
const _tipiFissi = {'abbonamento', 'assicurazione', 'affitto', 'rata', 'mutuo', 'altro'};

/// Il pagamento di circa un anno prima di [data] (tra [minimo] e [massimo]
/// giorni, il piu' vicino ai 365), o null.
(DateTime, int)? _unAnnoPrima(List<(DateTime, int)> pagamenti, DateTime data,
    {int minimo = 300, int massimo = 430}) {
  (DateTime, int)? trovato;
  var scarto = 1 << 30;
  for (final p in pagamenti) {
    final giorni = giorniTra(p.$1, data);
    if (giorni < minimo || giorni > massimo) continue;
    final s = (giorni - 365).abs();
    if (s < scarto) {
      scarto = s;
      trovato = p;
    }
  }
  return trovato;
}

/// Con cosa confrontare l'ultima bolletta: lo stesso periodo dell'anno scorso
/// se c'e' un pagamento tra 10 e 14 mesi prima (il freddo di gennaio si
/// confronta con gennaio, non con la media dell'estate), altrimenti la media
/// delle ultime tre. Null con un pagamento solo.
({int riferimentoCent, String motivo, DateTime data})? confrontoBolletta(List<(DateTime, int)> pagamenti) {
  if (pagamenti.length < 2) return null;
  final data = pagamenti.last.$1;
  final precedenti = pagamenti.sublist(0, pagamenti.length - 1);
  final annoScorso = _unAnnoPrima(precedenti, data);
  if (annoScorso != null) {
    return (riferimentoCent: annoScorso.$2, motivo: Rincaro.motivoAnnoScorso, data: annoScorso.$1);
  }
  final ultime = precedenti.length > 3 ? precedenti.sublist(precedenti.length - 3) : precedenti;
  final media = ultime.fold<int>(0, (t, p) => t + p.$2) ~/ ultime.length;
  return (
    riferimentoCent: media,
    motivo: ultime.length == 1 ? Rincaro.motivoPagamentoPrima : Rincaro.motivoMedia,
    data: ultime.first.$1,
  );
}

ControlloAbbonamenti controllaAbbonamenti(List<VoceAbbonamento> voci, {required DateTime oggi}) {
  final spese = [
    for (final v in voci)
      if (v.importoCent < 0 && v.tipo != 'stipendio') v,
  ]..sort((a, b) => b.annualeCent.compareTo(a.annualeCent));
  final abbonamenti = [
    for (final v in spese)
      if (v.tipo == 'abbonamento') v,
  ];

  final rincari = <Rincaro>[];
  for (final v in spese) {
    if (!_tipiFissi.contains(v.tipo) || v.importoStimato || v.pagamenti.length < 2) continue;
    final (data, ultimo) = v.pagamenti.last;
    final prima = v.pagamenti[v.pagamenti.length - 2].$2;
    // come nei consigli: almeno +3% e 50 centesimi
    if (prima > 0 && ultimo >= prima * 1.03 && ultimo - prima >= 50) {
      rincari.add(Rincaro(v, primaCent: prima, dopoCent: ultimo, data: data));
    }
  }
  rincari.sort((a, b) => b.inPiuAllAnnoCent.compareTo(a.inPiuAllAnnoCent));

  final bollette = <Rincaro>[];
  for (final v in spese) {
    if (!(v.tipo == 'bolletta' || v.importoStimato) || v.pagamenti.length < 2) continue;
    final c = confrontoBolletta(v.pagamenti)!;
    final (data, ultimo) = v.pagamenti.last;
    // come nei consigli: almeno +20% e 5 euro
    if (c.riferimentoCent > 0 && ultimo >= c.riferimentoCent * 1.2 && ultimo - c.riferimentoCent >= 500) {
      bollette.add(Rincaro(v, primaCent: c.riferimentoCent, dopoCent: ultimo, data: data, motivo: c.motivo));
    }
  }
  bollette.sort((a, b) => (b.dopoCent - b.primaCent).compareTo(a.dopoCent - a.primaCent));

  final daAggiornare = <ImportoDaAggiornare>[];
  for (final v in spese) {
    if (!_tipiFissi.contains(v.tipo) || v.importoStimato || v.pagamenti.length < 2) continue;
    if (rincari.any((r) => r.voce.id == v.id)) continue;
    final ultimo = v.pagamenti.last.$2;
    final penultimo = v.pagamenti[v.pagamenti.length - 2].$2;
    // due pagamenti uguali: il prezzo nuovo e' stabile
    if (ultimo > 0 && ultimo == penultimo && ultimo != -v.importoCent) {
      daAggiornare
          .add(ImportoDaAggiornare(v, nuovoCent: ultimo, dal: v.pagamenti[v.pagamenti.length - 2].$1));
    }
  }
  daAggiornare.sort((a, b) => b.differenzaCent.abs().compareTo(a.differenzaCent.abs()));

  final rincariAnnuali = <RincaroAnnuale>[];
  for (final v in spese) {
    if (!_tipiFissi.contains(v.tipo) || v.pagamenti.length < 2) continue;
    final (data, ultimo) = v.pagamenti.last;
    final riferimento = _unAnnoPrima(v.pagamenti.sublist(0, v.pagamenti.length - 1), data);
    if (riferimento == null || riferimento.$2 <= 0 || riferimento.$2 == ultimo) continue;
    rincariAnnuali.add(RincaroAnnuale(v, primaCent: riferimento.$2, dopoCent: ultimo, da: riferimento.$1));
  }
  rincariAnnuali.sort((a, b) => b.inPiuAllAnnoCent.compareTo(a.inPiuAllAnnoCent));

  final doppioni = <Doppione>[];
  final giaInsieme = <String>{};
  final perNome = <String, List<VoceAbbonamento>>{};
  for (final v in abbonamenti) {
    final k = _nomeBase(v.nome);
    if (k.length >= 3) (perNome[k] ??= []).add(v);
  }
  for (final g in perNome.values.where((g) => g.length > 1)) {
    doppioni.add(Doppione(Doppione.motivoStessoNome, g));
    giaInsieme.addAll(g.map((v) => v.id));
  }
  final perCategoria = <String, List<VoceAbbonamento>>{};
  for (final v in abbonamenti) {
    if (v.categoryId == null || giaInsieme.contains(v.id)) continue;
    (perCategoria[v.categoryId!] ??= []).add(v);
  }
  for (final g in perCategoria.values.where((g) => g.length > 1)) {
    doppioni.add(Doppione(g.first.nomeCategoria ?? 'stessa categoria', g));
  }
  doppioni.sort((a, b) => b.mensileCent.compareTo(a.mensileCent));

  final o = DateTime(oggi.year, oggi.month, oggi.day);
  final fermi = <Fermo>[];
  for (final v in abbonamenti) {
    if (v.pagamenti.isEmpty) continue;
    final ultimo = v.pagamenti.last.$1;
    final giorni = giorniTra(ultimo, o);
    // due periodi interi senza pagamenti, con un po' di margine
    if (giorni > v.frequenza.giorniPeriodo * 2 + 10) fermi.add(Fermo(v, ultimo: ultimo, giorni: giorni));
  }
  fermi.sort((a, b) => b.voce.annualeCent.compareTo(a.voce.annualeCent));

  return ControlloAbbonamenti(
    abbonamenti: abbonamenti,
    fisse: spese,
    rincari: rincari,
    bollette: bollette,
    daAggiornare: daAggiornare,
    rincariAnnuali: rincariAnnuali,
    doppioni: doppioni,
    fermi: fermi,
  );
}
