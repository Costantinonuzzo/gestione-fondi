import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart';

/// Tema chiaro, scuro o come il sistema. Si sceglie in Profilo > App e vale
/// solo su questo dispositivo.
class Aspetto extends ValueNotifier<ThemeMode> {
  Aspetto(this.db) : super(ThemeMode.system);
  final PowerSyncDatabase db;

  static const _chiave = 'aspetto';

  /// Da chiamare prima di disegnare l'app, cosi' non si vede il cambio di colori.
  Future<void> carica() async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiave]);
    value = ThemeMode.values.asNameMap()[r?['valore']] ?? ThemeMode.system;
  }

  Future<void> imposta(ThemeMode modo) async {
    value = modo;
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiave, modo.name]);
    });
  }
}
