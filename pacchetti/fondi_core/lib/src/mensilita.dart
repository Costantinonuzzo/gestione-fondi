/// Tredicesima e quattordicesima: trovarle nei movimenti, proporle come
/// entrate previste e riconoscerle anche quando arrivano nello stesso bonifico
/// dello stipendio.
library;

import 'giorni.dart';
import 'regole.dart';
import 'rilevamento.dart';

enum MensilitaExtra {
  tredicesima('Tredicesima', 12, 'entrata.lavoro.mensilita_bonus.tredicesima'),
  quattordicesima('Quattordicesima', 7, 'entrata.lavoro.mensilita_bonus.quattordicesima');

  const MensilitaExtra(this.nome, this.meseTipico, this.categoria);
  final String nome;

  /// Mese in cui arriva di solito (la quattordicesima a giugno o luglio, secondo il contratto).
  final int meseTipico;

  /// Categoria di sistema.
  final String categoria;

  /// Mesi in cui cercarla nei movimenti.
  List<int> get mesi => this == tredicesima ? const [12] : const [6, 7];
}

/// La mensilita' di una categoria (anche una sua sottocategoria), o null.
MensilitaExtra? mensilitaDaCategoria(String? chiave) {
  if (chiave == null) return null;
  for (final m in MensilitaExtra.values) {
    if (chiave == m.categoria || chiave.startsWith('${m.categoria}.')) return m;
  }
  return null;
}

/// Una scadenza d'entrata e' uno stipendio o una pensione (che hanno la tredicesima).
bool eStipendio({required String? chiaveCategoria, required String nome}) {
  final c = chiaveCategoria ?? '';
  if (c.startsWith('entrata.lavoro.mensilita_bonus')) return false;
  final n = normalizzaTesto(nome);
  return c.startsWith('entrata.lavoro.stipendio') ||
      c.contains('pensione') ||
      n.contains('stipendio') ||
      n.contains('pensione');
}

/// Un bonifico dello stipendio che contiene anche la mensilita': almeno
/// lo stipendio normale piu' meta' della mensilita'.
bool contieneMensilita(
        {required int pagamentoCent, required int stipendioCent, required int mensilitaCent}) =>
    pagamentoCent.abs() >= stipendioCent.abs() + mensilitaCent.abs() ~/ 2;

int _mediana(List<int> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

class PropostaMensilita {
  const PropostaMensilita({
    required this.tipo,
    required this.data,
    required this.importoCent,
    required this.trovata,
    required this.insiemeAlloStipendio,
    this.movimenti = const [],
  });

  final MensilitaExtra tipo;

  /// Giorno in cui e' arrivata l'ultima volta (o in cui e' attesa).
  final DateTime data;
  final int importoCent;

  /// Trovata nei movimenti; altrimenti e' una stima pari a uno stipendio.
  final bool trovata;

  /// Arrivata nello stesso bonifico dello stipendio.
  final bool insiemeAlloStipendio;

  /// Movimenti separati da collegare.
  final List<String> movimenti;
}

/// Tredicesima e quattordicesima da proporre per uno stipendio.
///
/// [pagamentiStipendio]: i bonifici dello stipendio con il loro importo.
/// [entrate]: le altre entrate dell'ultimo anno, per trovarle quando arrivano
/// a parte (con la parola "tredicesima" o "quattordicesima" o nella categoria).
/// [chiaviCategorie]: chiave della categoria di ogni movimento.
/// La tredicesima si propone sempre (stimata come uno stipendio se non si
/// trova), la quattordicesima solo se si trova: non tutti i contratti la hanno.
List<PropostaMensilita> proponiMensilita({
  required int stipendioCent,
  required DateTime inizioStipendio,
  required List<(DateTime, int)> pagamentiStipendio,
  required List<MovimentoStorico> entrate,
  required DateTime oggi,
  Map<String, String> chiaviCategorie = const {},
  Set<MensilitaExtra> giaPresenti = const {},
}) {
  final o = soloGiorno(oggi);
  final dal = DateTime(o.year - 1, o.month, o.day);
  final normali = [
    for (final (_, v) in pagamentiStipendio)
      if (v > 0) v,
  ];
  final abituale = normali.length >= 3 ? _mediana(normali) : stipendioCent;
  final out = <PropostaMensilita>[];
  for (final tipo in MensilitaExtra.values) {
    if (giaPresenti.contains(tipo)) continue;
    // arrivata a parte
    final aParte = [
      for (final m in entrate)
        if (m.importoCent > 0 &&
            !m.data.isBefore(dal) &&
            (normalizzaTesto(m.descrizione).contains(tipo.name) ||
                mensilitaDaCategoria(chiaviCategorie[m.id]) == tipo))
          m,
    ]..sort((a, b) => b.data.compareTo(a.data));
    if (aParte.isNotEmpty) {
      final ultima = aParte.first;
      out.add(
        PropostaMensilita(
          tipo: tipo,
          data: soloGiorno(ultima.data),
          importoCent: ultima.importoCent,
          trovata: true,
          insiemeAlloStipendio: false,
          movimenti: [
            for (final m in aParte)
              if (m.recurrenceId == null) m.id,
          ],
        ),
      );
      continue;
    }
    // arrivata insieme allo stipendio: un bonifico molto piu' alto del solito nei mesi giusti
    if (normali.length >= 3) {
      (DateTime, int)? trovato;
      for (final (d, v) in pagamentiStipendio) {
        if (d.isBefore(dal) || !tipo.mesi.contains(d.month)) continue;
        if (v >= abituale * 1.6 && (trovato == null || d.isAfter(trovato.$1))) trovato = (d, v);
      }
      if (trovato != null) {
        out.add(
          PropostaMensilita(
            tipo: tipo,
            data: soloGiorno(trovato.$1),
            importoCent: trovato.$2 - abituale,
            trovata: true,
            insiemeAlloStipendio: true,
          ),
        );
        continue;
      }
    }
    if (tipo == MensilitaExtra.tredicesima) {
      // stima: uno stipendio, a meta' dicembre o nel giorno dello stipendio
      final giorno = inizioStipendio.day > 28 ? 28 : inizioStipendio.day;
      out.add(
        PropostaMensilita(
          tipo: tipo,
          data: DateTime(o.month == 12 && o.day > giorno ? o.year + 1 : o.year, 12, giorno),
          importoCent: abituale,
          trovata: false,
          insiemeAlloStipendio: false,
        ),
      );
    }
  }
  return out;
}

/// Pagamenti di una mensilita' arrivati dentro i bonifici dello stipendio: per
/// ogni data di [attese] (le scadenze della mensilita') un bonifico dello
/// stipendio entro 25 giorni che la contiene. Restituisce data e parte della
/// mensilita' (il bonifico meno lo stipendio [stipendioCent]).
List<(DateTime, int)> mensilitaNeiBonifici({
  required List<DateTime> attese,
  required int mensilitaCent,
  required int stipendioCent,
  required List<(DateTime, int)> pagamentiStipendio,
}) {
  final out = <(DateTime, int)>[];
  final usati = <DateTime>{};
  for (final a in attese) {
    for (final (d, v) in pagamentiStipendio) {
      if (usati.contains(d) || giorniTra(a, d).abs() > 25) continue;
      if (!contieneMensilita(pagamentoCent: v, stipendioCent: stipendioCent, mensilitaCent: mensilitaCent)) {
        continue;
      }
      usati.add(d);
      out.add((d, v - stipendioCent));
      break;
    }
  }
  return out;
}
