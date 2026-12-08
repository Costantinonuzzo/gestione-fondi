import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Il formato dell'estratto di un'altra banca, ricordato per la prossima volta:
/// quali colonne usare e in quale conto salvare.
class FormatoRicordato {
  const FormatoRicordato(this.mappatura, {this.contoId});
  final MappaturaEstratto mappatura;
  final String? contoId;
}

String _chiave(String impronta) => 'formato_estratto:$impronta';

extension ArchivioEstratti on Archivio {
  /// Il formato usato l'ultima volta per un file con la stessa intestazione.
  Future<FormatoRicordato?> formatoEstratto(TabellaEstratto tabella) async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
      _chiave(tabella.impronta),
    ]);
    final testo = r?['valore'] as String?;
    if (testo == null) return null;
    try {
      final json = (jsonDecode(testo) as Map).cast<String, Object?>();
      final mappatura = MappaturaEstratto.daJson((json['colonne'] as Map).cast<String, Object?>());
      if (mappatura.colonne.values.any((c) => c >= tabella.colonne)) return null;
      return FormatoRicordato(mappatura, contoId: json['conto'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> ricordaFormatoEstratto(
    TabellaEstratto tabella,
    MappaturaEstratto mappatura, {
    String? contoId,
  }) {
    final chiave = _chiave(tabella.impronta);
    return db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        chiave,
        jsonEncode({'colonne': mappatura.comeJson(), 'conto': ?contoId}),
      ]);
    });
  }
}
