import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'backup.dart';
import 'registro.dart';

/// Impostazioni del backup automatico di questo dispositivo.
class ImpostazioniBackupAuto {
  const ImpostazioniBackupAuto({this.cartella, this.ultimo, this.ogniGiorni = 7, this.tieni = 8});

  /// Cartella dove salvarli; null = spento.
  final String? cartella;
  final DateTime? ultimo;
  final int ogniGiorni;

  /// Quanti backup automatici tenere: i piu' vecchi si cancellano.
  final int tieni;

  bool get attivo => cartella != null;
}

/// Backup completo salvato da solo in una cartella (sul PC), ogni [ogniGiorni]
/// giorni, tenendo gli ultimi [tieni]. Utile anche se il server avesse problemi.
class BackupAutomatico {
  BackupAutomatico(this.backup, {DateTime Function()? adesso}) : _adesso = adesso ?? DateTime.now;

  final ArchivioBackup backup;
  final DateTime Function() _adesso;
  Future<String?>? _inCorso;

  static const prefisso = 'GestioneFondi_backup_';
  static const _cartella = 'backup_auto_cartella';
  static const _ultimo = 'backup_auto_ultimo';
  static const _ogni = 'backup_auto_ogni';

  /// Sul telefono le cartelle scelte dall'utente non si scrivono direttamente:
  /// li' resta il backup a mano.
  static bool get supportato => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<String?> _leggi(String chiave) async =>
      (await backup.archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
            chiave,
          ]))?['valore']
          as String?;

  Future<void> _scrivi(String chiave, String? valore) => backup.archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
    if (valore != null) {
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
    }
  });

  Future<ImpostazioniBackupAuto> impostazioni() async => ImpostazioniBackupAuto(
    cartella: await _leggi(_cartella),
    ultimo: DateTime.tryParse(await _leggi(_ultimo) ?? ''),
    ogniGiorni: int.tryParse(await _leggi(_ogni) ?? '') ?? 7,
  );

  /// Accende (con una cartella) o spegne (null) il backup automatico.
  Future<void> imposta({required String? cartella, int? ogniGiorni}) async {
    await _scrivi(_cartella, cartella);
    if (ogniGiorni != null) await _scrivi(_ogni, '$ogniGiorni');
  }

  /// Fa il backup se e' acceso e se l'ultimo e' piu' vecchio di [ogniGiorni]
  /// (o subito con [forza]). Restituisce il file creato, null se non serviva.
  Future<String?> forse({bool forza = false, List<int> Function(List<int>)? comprimi}) =>
      _inCorso ??= _forse(forza, comprimi).whenComplete(() => _inCorso = null);

  Future<String?> _forse(bool forza, List<int> Function(List<int>)? comprimi) async {
    final i = await impostazioni();
    final cartella = i.cartella;
    if (cartella == null || backup.archivio.utenteId() == null) return null;
    final adesso = _adesso();
    final ultimo = i.ultimo;
    if (!forza && ultimo != null && adesso.difference(ultimo) < Duration(days: i.ogniGiorni)) return null;

    final dir = Directory(cartella);
    await dir.create(recursive: true);
    final file = await backup.crea(adesso: adesso, comprimi: comprimi ?? ZLibEncoder(raw: true).convert);
    String due(int n) => n.toString().padLeft(2, '0');
    final nome =
        '$prefisso${adesso.year}-${due(adesso.month)}-${due(adesso.day)}_${due(adesso.hour)}${due(adesso.minute)}.zip';
    final percorso = p.join(dir.path, nome);
    // scritto a parte e poi rinominato: un backup a meta' non sostituisce mai uno buono
    final temporaneo = File('$percorso.tmp');
    await temporaneo.writeAsBytes(file.byte, flush: true);
    await temporaneo.rename(percorso);
    await _scrivi(_ultimo, adesso.toIso8601String());
    await _pulisci(dir, i.tieni);
    return percorso;
  }

  /// I backup automatici nella cartella, dal piu' recente.
  Future<List<File>> elenco() async {
    final cartella = (await impostazioni()).cartella;
    if (cartella == null || !await Directory(cartella).exists()) return const [];
    return _automatici(Directory(cartella));
  }

  Future<List<File>> _automatici(Directory dir) async {
    final file = [
      await for (final f in dir.list())
        if (f is File && p.basename(f.path).startsWith(prefisso) && f.path.endsWith('.zip')) f,
    ]..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return file;
  }

  Future<void> _pulisci(Directory dir, int tieni) async {
    final file = await _automatici(dir);
    for (final f in file.skip(tieni)) {
      try {
        await f.delete();
      } on FileSystemException catch (e) {
        Registro.avviso('Backup vecchio non cancellato', e);
      }
    }
  }
}
