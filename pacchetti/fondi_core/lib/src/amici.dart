/// Soldi con gli amici: chi ti deve quanto (la cena pagata per tutti, il
/// biglietto anticipato) e quanto devi tu, con i promemoria.
library;

import 'avvisi.dart';
import 'denaro.dart';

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
  const SituazioneAmici(this.persone);

  /// Persone con qualcosa di aperto, da chi deve di piu'.
  final List<SaldoAmico> persone;

  int get tiDevonoCent => persone.where((p) => p.restanteCent > 0).fold(0, (t, p) => t + p.restanteCent);
  int get deviCent => persone.where((p) => p.restanteCent < 0).fold(0, (t, p) => t - p.restanteCent);
  bool get vuota => persone.isEmpty;
}

String _chiavePersona(String nome) => nome.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Raggruppa per persona (stesso nome senza badare a maiuscole e spazi) i prestiti aperti.
SituazioneAmici situazioneAmici(Iterable<Prestito> prestiti) {
  final perPersona = <String, List<Prestito>>{};
  for (final p in prestiti) {
    if (!p.aperto) continue;
    (perPersona[_chiavePersona(p.persona)] ??= []).add(p);
  }
  final persone = [
    for (final l in perPersona.values)
      SaldoAmico(l.first.persona.trim(), l..sort((a, b) => a.data.compareTo(b.data))),
  ]..sort((a, b) {
      final c = b.restanteCent.abs().compareTo(a.restanteCent.abs());
      return c != 0 ? c : a.persona.compareTo(b.persona);
    });
  return SituazioneAmici(persone);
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
    out.add(
      Avviso(
        chiave: 'amico:${p.id}:${quando.year}-${quando.month}-${quando.day}',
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
