/// Investimenti: le posizioni di un conto titoli (ETF, azioni, fondi,
/// obbligazioni, titoli di Stato, cripto), quanto valgono, quanto hanno
/// reso, le imposte stimate se si vendesse oggi e com'e' composto il
/// portafoglio. Nessun consiglio: solo i conti.
library;

import 'dart:math' as math;

import 'giacenze.dart' show aliquotaBolloDeposito;

/// Imposta sostitutiva sulle plusvalenze e sui redditi di capitale (azioni,
/// ETF, fondi, obbligazioni societarie): 26%.
const aliquotaRedditiFinanziari = 0.26;

/// Titoli di Stato italiani ed equiparati (paesi in white list): 12,5%.
const aliquotaTitoliStato = 0.125;

/// Cripto-attivita': 33% dal 1° gennaio 2026 (legge di bilancio 2025,
/// confermata dalla manovra 2026).
const aliquotaCripto = 0.33;

/// Dopo quanti giorni un prezzo scritto a mano si considera vecchio.
const giorniPrezzoVecchio = 30;

/// Oltre questa quota una singola posizione pesa molto sul portafoglio.
const quotaConcentrazione = 40.0;

enum TipoStrumento {
  etf('ETF', aliquotaRedditiFinanziari),
  azione('Azione', aliquotaRedditiFinanziari),
  fondo('Fondo', aliquotaRedditiFinanziari),
  obbligazione('Obbligazione', aliquotaRedditiFinanziari),
  titoloStato('Titolo di Stato', aliquotaTitoliStato),
  cripto('Cripto', aliquotaCripto),
  altro('Altro', aliquotaRedditiFinanziari);

  const TipoStrumento(this.nome, this.aliquota);
  final String nome;

  /// Aliquota sulla plusvalenza, se si vendesse.
  final double aliquota;

  static TipoStrumento daNome(String? n) =>
      TipoStrumento.values.where((t) => t.name == n).firstOrNull ?? TipoStrumento.altro;
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Una posizione: quante unita' si hanno, a che prezzo medio sono state
/// comprate e quanto vale una unita' oggi. I prezzi sono in centesimi per
/// unita'; la quantita' puo' avere decimali (ETF frazionati, cripto).
class Posizione {
  const Posizione({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.quantita,
    required this.prezzoCaricoCent,
    required this.prezzoCent,
    this.codice,
    this.dataPrezzo,
    this.dataAcquisto,
    this.cedoleCent = 0,
  });

  final String id;
  final String nome;
  final TipoStrumento tipo;

  /// ISIN o ticker, facoltativo.
  final String? codice;
  final double quantita;

  /// Prezzo medio di carico di una unita' (commissioni comprese, se si vuole).
  final int prezzoCaricoCent;

  /// Ultimo prezzo noto di una unita'.
  final int prezzoCent;

  /// Giorno dell'ultimo prezzo.
  final DateTime? dataPrezzo;

  /// Primo acquisto, per il rendimento annuo.
  final DateTime? dataAcquisto;

  /// Cedole e dividendi gia' incassati (netti), che si sommano al guadagno.
  final int cedoleCent;

  int get investitoCent => (quantita * prezzoCaricoCent).round();
  int get valoreCent => (quantita * prezzoCent).round();

  /// Plusvalenza (o minusvalenza) latente: quanto si guadagnerebbe vendendo oggi, lordo.
  int get guadagnoCent => valoreCent - investitoCent;

  /// Guadagno con le cedole incassate.
  int get guadagnoTotaleCent => guadagnoCent + cedoleCent;

  /// Rendimento complessivo sull'investito, in percentuale; null senza investito.
  double? get rendimento => investitoCent <= 0 ? null : guadagnoTotaleCent / investitoCent * 100;

  /// Rendimento annuo composto dal primo acquisto; null se non si sa quando
  /// e' stato comprato, se sono passati meno di 30 giorni o se il valore e' zero.
  double? rendimentoAnnuo(DateTime oggi) {
    final da = dataAcquisto;
    if (da == null || investitoCent <= 0) return null;
    final giorni = oggi.difference(da).inDays;
    if (giorni < 30) return null;
    final finale = valoreCent + cedoleCent;
    if (finale <= 0) return -100;
    return (math.pow(finale / investitoCent, 365 / giorni) - 1) * 100;
  }

  /// Imposta se si vendesse oggi: aliquota del tipo sulla plusvalenza, zero in perdita.
  int get impostaStimataCent => guadagnoCent > 0 ? (guadagnoCent * tipo.aliquota).round() : 0;

  /// Quanto resterebbe vendendo oggi, tolta l'imposta.
  int get nettoCent => valoreCent - impostaStimataCent;

  /// Se il prezzo e' piu' vecchio di [giorniPrezzoVecchio] (o non si sa di quando e').
  bool prezzoVecchio(DateTime oggi) =>
      dataPrezzo == null || oggi.difference(dataPrezzo!).inDays > giorniPrezzoVecchio;

  Posizione copyWith({
    String? nome,
    TipoStrumento? tipo,
    String? codice,
    bool togliCodice = false,
    double? quantita,
    int? prezzoCaricoCent,
    int? prezzoCent,
    DateTime? dataPrezzo,
    DateTime? dataAcquisto,
    bool togliDataAcquisto = false,
    int? cedoleCent,
  }) =>
      Posizione(
        id: id,
        nome: nome ?? this.nome,
        tipo: tipo ?? this.tipo,
        codice: togliCodice ? null : codice ?? this.codice,
        quantita: quantita ?? this.quantita,
        prezzoCaricoCent: prezzoCaricoCent ?? this.prezzoCaricoCent,
        prezzoCent: prezzoCent ?? this.prezzoCent,
        dataPrezzo: dataPrezzo ?? this.dataPrezzo,
        dataAcquisto: togliDataAcquisto ? null : dataAcquisto ?? this.dataAcquisto,
        cedoleCent: cedoleCent ?? this.cedoleCent,
      );

  /// Un altro acquisto: la quantita' cresce e il prezzo medio di carico si
  /// aggiorna come media ponderata; il nuovo prezzo diventa quello di oggi.
  Posizione dopoAcquisto(double quantitaNuova, int prezzoCent, {DateTime? giorno}) {
    if (quantitaNuova <= 0) throw ArgumentError.value(quantitaNuova, 'quantitaNuova', 'deve essere positiva');
    final totale = quantita + quantitaNuova;
    return copyWith(
      quantita: totale,
      prezzoCaricoCent: prezzoMedioDopoAcquisto(quantita, prezzoCaricoCent, quantitaNuova, prezzoCent),
      prezzoCent: prezzoCent,
      dataPrezzo: giorno ?? dataPrezzo,
      dataAcquisto: dataAcquisto ?? giorno,
    );
  }

  /// Una vendita: quanto si incassa, la plusvalenza realizzata rispetto al
  /// prezzo medio di carico, l'imposta e cosa resta della posizione (null se
  /// venduta tutta).
  Vendita vendita(double quantitaVenduta, int prezzoVenditaCent, {DateTime? giorno}) {
    if (quantitaVenduta <= 0 || quantitaVenduta > quantita + 1e-9) {
      throw ArgumentError.value(quantitaVenduta, 'quantitaVenduta', 'fra zero e la quantita\' che si ha');
    }
    final ricavo = (quantitaVenduta * prezzoVenditaCent).round();
    final costo = (quantitaVenduta * prezzoCaricoCent).round();
    final plusvalenza = ricavo - costo;
    final imposta = plusvalenza > 0 ? (plusvalenza * tipo.aliquota).round() : 0;
    final resto = quantita - quantitaVenduta;
    return Vendita(
      ricavoCent: ricavo,
      costoCent: costo,
      plusvalenzaCent: plusvalenza,
      impostaCent: imposta,
      residua: resto < 1e-9
          ? null
          : copyWith(quantita: resto, prezzoCent: prezzoVenditaCent, dataPrezzo: giorno ?? dataPrezzo),
    );
  }

  Map<String, Object?> comeMappa() => {
        'id': id,
        'nome': nome,
        'tipo': tipo.name,
        if (codice != null && codice!.isNotEmpty) 'codice': codice,
        'quantita': quantita,
        'carico': prezzoCaricoCent,
        'prezzo': prezzoCent,
        if (dataPrezzo != null) 'data_prezzo': _data(dataPrezzo!),
        if (dataAcquisto != null) 'acquisto': _data(dataAcquisto!),
        if (cedoleCent != 0) 'cedole': cedoleCent,
      };

  static Posizione? daMappa(Object? m) {
    if (m is! Map) return null;
    final id = m['id'];
    final nome = m['nome'];
    final quantita = m['quantita'];
    final carico = m['carico'];
    final prezzo = m['prezzo'];
    if (id is! String || nome is! String || quantita is! num || carico is! num || prezzo is! num) return null;
    return Posizione(
      id: id,
      nome: nome,
      tipo: TipoStrumento.daNome(m['tipo'] as String?),
      codice: m['codice'] as String?,
      quantita: quantita.toDouble(),
      prezzoCaricoCent: carico.toInt(),
      prezzoCent: prezzo.toInt(),
      dataPrezzo: DateTime.tryParse(m['data_prezzo'] as String? ?? ''),
      dataAcquisto: DateTime.tryParse(m['acquisto'] as String? ?? ''),
      cedoleCent: (m['cedole'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Prezzo medio di carico dopo aver comprato altre [quantitaNuova] unita' a [prezzoNuovoCent].
int prezzoMedioDopoAcquisto(
    double quantita, int prezzoCaricoCent, double quantitaNuova, int prezzoNuovoCent) {
  final totale = quantita + quantitaNuova;
  if (totale <= 0) return prezzoNuovoCent;
  return ((quantita * prezzoCaricoCent + quantitaNuova * prezzoNuovoCent) / totale).round();
}

/// L'esito di una vendita.
class Vendita {
  const Vendita({
    required this.ricavoCent,
    required this.costoCent,
    required this.plusvalenzaCent,
    required this.impostaCent,
    required this.residua,
  });
  final int ricavoCent;
  final int costoCent;

  /// Positiva: plusvalenza tassata; negativa: minusvalenza (si puo' usare per
  /// compensare altre plusvalenze entro quattro anni, ma qui non si compensa).
  final int plusvalenzaCent;
  final int impostaCent;
  int get nettoCent => ricavoCent - impostaCent;

  /// Cosa resta della posizione; null se venduta tutta.
  final Posizione? residua;
}

/// Il peso di un tipo di strumento sul portafoglio.
class QuotaTipo {
  const QuotaTipo(this.tipo, this.valoreCent, this.quota);
  final TipoStrumento tipo;
  final int valoreCent;

  /// Percentuale sul valore del portafoglio.
  final double quota;
}

/// Tutte le posizioni di un conto titoli, con i totali.
class Portafoglio {
  Portafoglio(List<Posizione> posizioni, {required this.oggi})
      : posizioni =
            List.unmodifiable(posizioni.toList()..sort((a, b) => b.valoreCent.compareTo(a.valoreCent)));

  /// Dalla piu' grande alla piu' piccola per valore.
  final List<Posizione> posizioni;
  final DateTime oggi;

  bool get vuoto => posizioni.isEmpty;
  int get investitoCent => posizioni.fold(0, (t, p) => t + p.investitoCent);
  int get valoreCent => posizioni.fold(0, (t, p) => t + p.valoreCent);
  int get cedoleCent => posizioni.fold(0, (t, p) => t + p.cedoleCent);
  int get guadagnoCent => valoreCent - investitoCent;
  int get guadagnoTotaleCent => guadagnoCent + cedoleCent;
  double? get rendimento => investitoCent <= 0 ? null : guadagnoTotaleCent / investitoCent * 100;

  /// Imposte se si vendesse tutto oggi: posizione per posizione, senza
  /// compensare le minusvalenze con le plusvalenze (stima prudente).
  int get impostaStimataCent => posizioni.fold(0, (t, p) => t + p.impostaStimataCent);
  int get nettoCent => valoreCent - impostaStimataCent;

  /// Imposta di bollo sul deposito titoli: 0,20% l'anno del valore.
  int get bolloAnnuoCent => (valoreCent * aliquotaBolloDeposito).round();

  /// Rendimento annuo composto del portafoglio, approssimato: le posizioni
  /// con una data di acquisto, pesate su quanto si e' investito in ciascuna.
  /// Null se nessuna posizione ha la data o tutte sono troppo recenti.
  double? get rendimentoAnnuo {
    var peso = 0, somma = 0.0;
    for (final p in posizioni) {
      final r = p.rendimentoAnnuo(oggi);
      if (r == null) continue;
      peso += p.investitoCent;
      somma += r * p.investitoCent;
    }
    return peso == 0 ? null : somma / peso;
  }

  /// Peso di ogni posizione sul valore, in percentuale, nell'ordine di [posizioni].
  List<double> get pesi {
    final v = valoreCent;
    return [for (final p in posizioni) v <= 0 ? 0.0 : p.valoreCent / v * 100];
  }

  /// La posizione piu' grande e il suo peso; null se il portafoglio e' vuoto.
  (Posizione, double)? get piuGrande => posizioni.isEmpty ? null : (posizioni.first, pesi.first);

  /// Se una sola posizione supera [quotaConcentrazione] del portafoglio (con almeno due posizioni).
  bool get concentrato => posizioni.length > 1 && (piuGrande?.$2 ?? 0) >= quotaConcentrazione;

  /// Valore e quota per tipo di strumento, dal piu' grande.
  List<QuotaTipo> perTipo() {
    final v = valoreCent;
    final somme = <TipoStrumento, int>{};
    for (final p in posizioni) {
      somme.update(p.tipo, (t) => t + p.valoreCent, ifAbsent: () => p.valoreCent);
    }
    final out = [for (final e in somme.entries) QuotaTipo(e.key, e.value, v <= 0 ? 0 : e.value / v * 100)];
    out.sort((a, b) => b.valoreCent.compareTo(a.valoreCent));
    return out;
  }

  /// Le posizioni col prezzo piu' vecchio di [giorniPrezzoVecchio].
  List<Posizione> get prezziVecchi => [
        for (final p in posizioni)
          if (p.prezzoVecchio(oggi)) p
      ];

  /// Il giorno del prezzo meno recente; null se nessuna posizione ha la data.
  DateTime? get prezziAggiornatiAl {
    DateTime? min;
    for (final p in posizioni) {
      final d = p.dataPrezzo;
      if (d != null && (min == null || d.isBefore(min))) min = d;
    }
    return min;
  }

  /// Quanto pesa il portafoglio sul patrimonio netto, in percentuale; null se
  /// il patrimonio non e' positivo.
  double? pesoSulPatrimonio(int patrimonioCent) =>
      patrimonioCent <= 0 ? null : valoreCent / patrimonioCent * 100;

  List<Object?> comeJson() => [for (final p in posizioni) p.comeMappa()];

  static List<Posizione> daJson(Object? j) => j is List
      ? [
          for (final m in j)
            if (Posizione.daMappa(m) case final p?) p
        ]
      : const [];
}
