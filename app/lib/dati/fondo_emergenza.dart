import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Le risposte sulla propria situazione per il fondo emergenza su misura,
/// salvate su questo dispositivo.
class ArchivioFondoEmergenza {
  ArchivioFondoEmergenza(this.archivio);

  final Archivio archivio;

  static const _chiave = 'fondo_emergenza_profilo';

  Future<ProfiloFondo> profilo() async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiave]);
    final v = r?['valore'] as String?;
    if (v == null) return const ProfiloFondo();
    try {
      final j = jsonDecode(v);
      return j is Map ? ProfiloFondo.fromJson(Map<String, Object?>.from(j)) : const ProfiloFondo();
    } on FormatException {
      return const ProfiloFondo();
    }
  }

  /// Salva le risposte (senza risposte si torna al consiglio generico).
  Future<void> salvaProfilo(ProfiloFondo p) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave]);
    if (!p.senzaRisposte) {
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        _chiave,
        jsonEncode(p.toJson()),
      ]);
    }
  });

  /// Mesi del fondo scelti dalle risposte (null: nessuna risposta, si usano quelli dell'intensita').
  Future<int?> mesiScelti() async {
    final p = await profilo();
    return p.senzaRisposte ? null : calcolaFondoSuMisura(p).mesi;
  }
}
