/// Soldi con gli amici: chi ti deve quanto (la cena pagata per tutti, il
/// biglietto anticipato) e quanto devi tu, con i promemoria. Anche i rimborsi
/// attesi (un reso, una nota spese, l'assicurazione): sono voci "ti deve" con
/// il motivo all'inizio della descrizione, es. "Reso · Scarpe". Quando arriva
/// un'entrata col nome giusto, l'app propone di segnarla come restituita.
library;

import 'avvisi.dart';
import 'denaro.dart';
import 'regole.dart' show normalizzaTesto;

/// Perche' si aspetta un rimborso, e in quanti giorni di solito arriva.
enum MotivoRimborso {
  reso('Reso', 14),
  notaSpese('Nota spese', 30),
  assicurazione('Assicurazione', 45),
  altro('Rimborso', 30);

  const MotivoRimborso(this.etichetta, this.giorniAttesa);
  final String etichetta;
  final int giorniAttesa;
}

const _separatore = ' · ';

/// Il motivo del rimborso dalla descrizione ("Reso · Scarpe"), o null se non e' un rimborso.
MotivoRimborso? motivoRimborso(String? descrizione) {
  final d = descrizione?.trim() ?? '';
  for (final m in MotivoRimborso.values) {
    if (d == m.etichetta || d.startsWith('${m.etichetta}$_separatore')) return m;
  }
  return null;
}

/// Descrizione di un rimborso atteso: il motivo e, se c'e', il dettaglio.
String descrizioneRimborso(MotivoRimborso motivo, String? dettaglio) {
  final d = dettaglio?.trim() ?? '';
  return d.isEmpty ? motivo.etichetta : '${motivo.etichetta}$_separatore$d';
}

class Prestito {
  const Prestito({
    required this.id,
    required this.spaceId,
    required this.persona,
    required this.importoCent,
    required this.data,
    this.restituitoCent = 0,
    this.descrizione,
    this.transactionId,
    this.promemoria,
    this.saldatoIl,
  });

  final String id;
  final String spaceId;
  final String persona;

  /// Positivo: l'amico ti deve; negativo: devi tu.
  final int importoCent;

  /// Gia' tornato (sempre positivo).
  final int restituitoCent;
  final DateTime data;
  final String? descrizione;
  final String? transactionId;
  final DateTime? promemoria;
  final DateTime? saldatoIl;

  bool get tiDeve => importoCent > 0;

  /// Rimborso atteso (reso, nota spese, assicurazione) invece di un amico.
  MotivoRimborso? get motivo => tiDeve ? motivoRimborso(descrizione) : null;
  bool get rimborso => motivo != null;

  /// La descrizione senza il motivo del rimborso.
  String? get dettaglio {
    final m = motivo;
    if (m == null) return descrizione;
    final d = descrizione!.trim();
    return d == m.etichetta ? null : d.substring(m.etichetta.length + _separatore.length);
  }

  /// Quanto manca, con segno come [importoCent].
  int get restanteCent => tiDeve ? importoCent - restituitoCent : importoCent + restituitoCent;

  bool get aperto => saldatoIl == null && restanteCent != 0;
}

/// Una persona con quello che resta da sistemare.
class SaldoAmico {
  const SaldoAmico(this.persona, this.prestiti);
  final String persona;

  /// Prestiti ancora aperti, dal piu' vecchio.
  final List<Prestito> prestiti;

  /// Positivo: ti deve; negativo: gli devi.
  int get restanteCent => prestiti.fold(0, (t, p) => t + p.restanteCent);
}

class SituazioneAmici {
  const SituazioneAmici(this.persone, {this.rimborsi = const []});

  /// Persone con qualcosa di aperto, da chi deve di piu'.
  final List<SaldoAmico> persone;

  /// Rimborsi attesi ancora aperti, dal piu' vecchio.
  final List<Prestito> rimborsi;

  int get tiDevonoCent => persone.where((p) => p.restanteCent > 0).fold(0, (t, p) => t + p.restanteCent);
  int get deviCent => persone.where((p) => p.restanteCent < 0).fold(0, (t, p) => t - p.restanteCent);
  int get rimborsiCent => rimborsi.fold(0, (t, p) => t + p.restanteCent);
  bool get vuota => persone.isEmpty && rimborsi.isEmpty;
}

String _chiavePersona(String nome) => nome.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Raggruppa per persona (stesso nome senza badare a maiuscole e spazi) i prestiti aperti.
SituazioneAmici situazioneAmici(Iterable<Prestito> prestiti) {
  final perPersona = <String, List<Prestito>>{};
  final rimborsi = <Prestito>[];
  for (final p in prestiti) {
    if (!p.aperto) continue;
    if (p.rimborso) {
      rimborsi.add(p);
      continue;
    }
    (perPersona[_chiavePersona(p.persona)] ??= []).add(p);
  }
  rimborsi.sort((a, b) => a.data.compareTo(b.data));
  final persone = [
    for (final l in perPersona.values)
      SaldoAmico(l.first.persona.trim(), l..sort((a, b) => a.data.compareTo(b.data))),
  ]..sort((a, b) {
      final c = b.restanteCent.abs().compareTo(a.restanteCent.abs());
      return c != 0 ? c : a.persona.compareTo(b.persona);
    });
  return SituazioneAmici(persone, rimborsi: rimborsi);
}

String _giorno(DateTime d) => '${d.day}/${d.month}';

/// Promemoria dei prestiti aperti con la data del promemoria arrivata.
/// La chiave contiene la data: se la si sposta, l'avviso torna.
List<Avviso> avvisiAmici(Iterable<Prestito> prestiti, {required DateTime oggi}) {
  final o = DateTime(oggi.year, oggi.month, oggi.day);
  final out = <Avviso>[];
  for (final p in prestiti) {
    final quando = p.promemoria;
    if (!p.aperto || quando == null || quando.isAfter(o)) continue;
    final cosa = [
      if (p.descrizione != null && p.descrizione!.trim().isNotEmpty) p.descrizione!.trim(),
      'del ${_giorno(p.data)}',
    ].join(' ');
    final chiave = 'amico:${p.id}:${quando.year}-${quando.month}-${quando.day}';
    if (p.rimborso) {
      out.add(
        Avviso(
          chiave: chiave,
          tipo: TipoAvviso.promemoriaAmico,
          titolo: 'Il rimborso da ${p.persona.trim()} non è ancora arrivato',
          testo: '${p.descrizione!.trim()} del ${_giorno(p.data)}: mancano ${formattaEuro(p.restanteCent)}. '
              'Sollecitalo o segna che è arrivato.',
        ),
      );
      continue;
    }
    out.add(
      Avviso(
        chiave: chiave,
        tipo: TipoAvviso.promemoriaAmico,
        titolo: p.tiDeve
            ? '${p.persona.trim()} ti deve ancora ${formattaEuro(p.restanteCent)}'
            : 'Devi ancora ${formattaEuro(-p.restanteCent)} a ${p.persona.trim()}',
        testo: p.tiDeve ? 'Per $cosa. Ricordaglielo o segna che te li ha dati.' : 'Per $cosa.',
      ),
    );
  }
  return out;
}

/// Un'entrata arrivata, da confrontare con chi ti deve dei soldi.
class EntrataRecente {
  const EntrataRecente(
      {required this.id, required this.data, required this.importoCent, required this.descrizione});
  final String id;
  final DateTime data;

  /// Sempre positivo.
  final int importoCent;
  final String descrizione;
}

/// Un'entrata che sembra la restituzione (o il rimborso) di [prestito].
class Restituzione {
  const Restituzione(this.prestito, this.entrata);
  final Prestito prestito;
  final EntrataRecente entrata;

  /// Quanto segnare come tornato: l'entrata, al massimo quello che manca.
  int get importoCent =>
      entrata.importoCent < prestito.restanteCent ? entrata.importoCent : prestito.restanteCent;
}

/// Parole troppo comuni nei nomi di aziende per riconoscere un pagamento.
const _paroleComuni = {'spa', 'srl', 'snc', 'sas', 'sarl', 'ltd', 'gmbh', 'inc', 'the', 'del', 'della', 'di'};

/// Entrate che sembrano restituzioni dei prestiti aperti: il nome di chi deve
/// (o una sua parola di almeno 3 lettere) e' nella descrizione, arrivano dopo il
/// prestito e non superano quello che manca (con 1 € di margine). Ogni entrata
/// va al massimo a un prestito, prima a quello con l'importo uguale.
List<Restituzione> trovaRestituzioni(
  Iterable<Prestito> prestiti,
  Iterable<EntrataRecente> entrate, {
  Set<String> escluse = const {},
}) {
  final aperti = [
    for (final p in prestiti)
      if (p.aperto && p.tiDeve) p,
  ]..sort((a, b) => a.data.compareTo(b.data));
  final usati = <String>{};
  final out = <Restituzione>[];
  final ordinate = [
    for (final e in entrate)
      if (e.importoCent > 0 && !escluse.contains(e.id)) e,
  ]..sort((a, b) => a.data.compareTo(b.data));
  for (final e in ordinate) {
    final parole = normalizzaTesto(e.descrizione).split(' ').toSet();
    final giorno = DateTime(e.data.year, e.data.month, e.data.day);
    final candidati = [
      for (final p in aperti)
        if (!usati.contains(p.id) &&
            !giorno.isBefore(DateTime(p.data.year, p.data.month, p.data.day)) &&
            e.importoCent <= p.restanteCent + 100 &&
            normalizzaTesto(p.persona)
                .split(' ')
                .any((w) => w.length >= 3 && !_paroleComuni.contains(w) && parole.contains(w)))
          p,
    ];
    if (candidati.isEmpty) continue;
    final scelto = candidati.firstWhere(
      (p) => (p.restanteCent - e.importoCent).abs() <= 100,
      orElse: () => candidati.first,
    );
    usati.add(scelto.id);
    out.add(Restituzione(scelto, e));
  }
  return out;
}

/// Un avviso per ogni entrata che sembra una restituzione o un rimborso.
List<Avviso> avvisiRestituzioni(Iterable<Restituzione> restituzioni) => [
      for (final r in restituzioni)
        Avviso(
          chiave: 'restituzione:${r.prestito.id}:${r.entrata.id}',
          tipo: TipoAvviso.promemoriaAmico,
          titolo: r.prestito.rimborso
              ? 'È arrivato il rimborso da ${r.prestito.persona.trim()}?'
              : '${r.prestito.persona.trim()} ti ha restituito i soldi?',
          testo: '${r.entrata.descrizione.trim()}: ${formattaEuro(r.entrata.importoCent)} il '
              '${_giorno(r.entrata.data)}. Apri Amici e rimborsi per segnarlo.',
        ),
    ];
