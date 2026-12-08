/// Controllo degli abbonamenti e delle spese fisse: quanto costano in tutto,
/// quali sono aumentati, quali sembrano doppi e quali non si pagano piu'.
library;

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

  int get mensileCent => mensileEquivalenteCent(-importoCent, frequenza);
  int get annualeCent => (-importoCent * frequenza.voltePerAnno).round();
}

class Rincaro {
  const Rincaro(this.voce, {required this.primaCent, required this.dopoCent, required this.data});
  final VoceAbbonamento voce;
  final int primaCent;
  final int dopoCent;
  final DateTime data;

  double get percentuale => (dopoCent - primaCent) / primaCent;

  /// Quanto costa in piu' in un anno.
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
    required this.doppioni,
    required this.fermi,
  });

  /// Gli abbonamenti (tipo abbonamento), dal piu' caro all'anno.
  final List<VoceAbbonamento> abbonamenti;

  /// Tutte le spese fisse (abbonamenti compresi), dalla piu' cara all'anno.
  final List<VoceAbbonamento> fisse;
  final List<Rincaro> rincari;
  final List<Doppione> doppioni;
  final List<Fermo> fermi;

  int get abbonamentiMensiliCent => abbonamenti.fold(0, (t, v) => t + v.mensileCent);
  int get abbonamentiAnnualiCent => abbonamenti.fold(0, (t, v) => t + v.annualeCent);
  int get fisseMensiliCent => fisse.fold(0, (t, v) => t + v.mensileCent);
  int get segnalazioni => rincari.length + doppioni.length + fermi.length;
}

String _nomeBase(String nome) {
  final parole = nome.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().split(' ');
  // "Netflix Premium" e "netflix" sono lo stesso servizio
  return parole.isEmpty ? '' : parole.first;
}

/// Tipi con importo fisso: un aumento si vede dal pagamento prima.
const _tipiFissi = {'abbonamento', 'assicurazione', 'affitto', 'rata', 'mutuo', 'altro'};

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
    if (!_tipiFissi.contains(v.tipo) || v.pagamenti.length < 2) continue;
    final (data, ultimo) = v.pagamenti.last;
    final prima = v.pagamenti[v.pagamenti.length - 2].$2;
    // come nei consigli: almeno +3% e 50 centesimi
    if (prima > 0 && ultimo >= prima * 1.03 && ultimo - prima >= 50) {
      rincari.add(Rincaro(v, primaCent: prima, dopoCent: ultimo, data: data));
    }
  }
  rincari.sort((a, b) => b.inPiuAllAnnoCent.compareTo(a.inPiuAllAnnoCent));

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
    final giorni = o.difference(DateTime(ultimo.year, ultimo.month, ultimo.day)).inDays;
    // due periodi interi senza pagamenti, con un po' di margine
    if (giorni > v.frequenza.giorniPeriodo * 2 + 10) fermi.add(Fermo(v, ultimo: ultimo, giorni: giorni));
  }
  fermi.sort((a, b) => b.voce.annualeCent.compareTo(a.voce.annualeCent));

  return ControlloAbbonamenti(
    abbonamenti: abbonamenti,
    fisse: spese,
    rincari: rincari,
    doppioni: doppioni,
    fermi: fermi,
  );
}
