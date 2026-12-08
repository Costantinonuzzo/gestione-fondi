import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/errori.dart';
import '../dati/backup.dart';
import '../dati/servizi.dart';

/// Salva i byte di un file scelto dall'utente; restituisce dove (null = annullato).
typedef SalvaBackup = Future<String?> Function(String nome, Uint8List byte);

/// Fa scegliere un file di backup; null = annullato.
typedef ScegliBackup = Future<Uint8List?> Function();

final _quando = DateFormat("d MMMM yyyy 'alle' HH:mm", 'it_IT');

Future<String?> _salvaConDialogo(String nome, Uint8List byte) async {
  final uri = await FilePicker.saveFile(
    dialogTitle: 'Salva il backup',
    fileName: nome,
    bytes: byte,
    mimeType: 'application/zip',
    darwinOptions: const DarwinOptions(saveExtensions: ['zip']),
    windowsOptions: const WindowsOptions(saveExtensions: ['zip']),
    linuxOptions: const LinuxOptions(saveExtensions: ['zip']),
  );
  if (uri == null) return null;
  return uri.scheme == 'file' ? uri.toFilePath() : nome;
}

Future<Uint8List?> _scegliConDialogo() async {
  final f = await FilePicker.pickFile(
    dialogTitle: 'Scegli il file di backup (.zip)',
    type: FileType.custom,
    allowedExtensions: const ['zip'],
  );
  return f?.readAsBytes();
}

/// Sezione del profilo: backup completo e ripristino.
class SezioneBackup extends StatelessWidget {
  const SezioneBackup({super.key, this.salva, this.scegli, this.oggi});
  final SalvaBackup? salva;
  final ScegliBackup? scegli;
  final DateTime Function()? oggi;

  ArchivioBackup _archivio(BuildContext context) {
    final servizi = Servizi.of(context);
    return ArchivioBackup(servizi.archivio, scontrini: servizi.scontrini);
  }

  /// Mostra una rotella finche' [lavoro] non finisce.
  static Future<T> _conAttesa<T>(BuildContext context, String testo, Future<T> Function() lavoro) async {
    final navigatore = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox.square(dimension: 24, child: CircularProgressIndicator()),
              const SizedBox(width: 16),
              Expanded(child: Text(testo)),
            ],
          ),
        ),
      ),
    );
    try {
      return await lavoro();
    } finally {
      navigatore.pop();
    }
  }

  Future<void> _crea(BuildContext context) async {
    final archivio = _archivio(context);
    final messaggi = ScaffoldMessenger.of(context);
    final adesso = (oggi ?? DateTime.now)();
    try {
      final file = await _conAttesa(
        context,
        'Preparo il backup…',
        () => archivio.crea(adesso: adesso, comprimi: ZLibEncoder(raw: true).convert),
      );
      final nome = 'Backup_Gestione_Fondi_${DateFormat('yyyy-MM-dd').format(adesso)}.zip';
      final dove = await (salva ?? _salvaConDialogo)(nome, file.byte);
      if (dove == null) return;
      messaggi.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(
            [
              'Backup salvato: $dove (${file.movimenti} movimenti, ${file.scontrini} scontrini).',
              if (file.scontriniMancanti > 0)
                '${file.scontriniMancanti} scontrini non sono su questo dispositivo e non si sono potuti '
                    'scaricare: riprova con la connessione attiva.',
            ].join(' '),
          ),
        ),
      );
    } catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('Backup non creato: ${messaggioErrore(e)}')));
    }
  }

  Future<void> _ripristina(BuildContext context) async {
    final archivio = _archivio(context);
    final messaggi = ScaffoldMessenger.of(context);
    final decomprimi = ZLibDecoder(raw: true).convert;
    try {
      final byte = await (scegli ?? _scegliConDialogo)();
      if (byte == null || !context.mounted) return;
      final backup = archivio.leggi(byte, decomprimi: decomprimi);
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ripristinare il backup?'),
          content: SizedBox(
            width: 440,
            child: Text(
              'Backup del ${_quando.format(backup.creatoIl)}, con ${backup.movimenti} movimenti.\n\n'
              'Vengono aggiunti i dati che qui mancano, anche in un account nuovo: lo spazio '
              'personale va nel tuo, quello di coppia nel vostro (o in uno nuovo). '
              'I dati già presenti restano come sono, quindi puoi ripristinare più volte '
              'senza creare doppioni.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ripristina')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      final esito = await _conAttesa(
        context,
        'Ripristino i dati…',
        () => archivio.ripristina(byte, decomprimi: decomprimi),
      );
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ripristino completato'),
          content: SizedBox(
            width: 440,
            child: Text(
              [
                if (esito.righe == 0)
                  'Non mancava nulla: tutti i dati del backup sono già presenti.'
                else
                  'Aggiunti ${esito.movimenti} movimenti e ${esito.righe - esito.movimenti} altri dati '
                      '(conti, categorie, scadenze, piani…).',
                if (esito.scontrini > 0) 'Scontrini rimessi: ${esito.scontrini}.',
                if (esito.spaziCreati > 0)
                  'Creato lo spazio di coppia: invita di nuovo l\'altra persona dal Profilo.',
                if (esito.scartate > 0)
                  '${esito.scartate} dati sono stati saltati perché qui non hanno dove andare '
                      '(es. voci dell\'altra persona, che non è ancora nello spazio).',
                'I dati arrivano al server e agli altri dispositivi con la sincronizzazione.',
              ].join('\n\n'),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fatto'))],
        ),
      );
    } on FormatException catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('Ripristino non riuscito: ${messaggioErrore(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: const Text('Crea un backup completo'),
            subtitle: const Text(
              'Un file .zip con tutti i dati (conti, movimenti, categorie, scadenze, piani, '
              'etichette), i movimenti in Excel e le foto degli scontrini.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _crea(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('Ripristina da un backup'),
            subtitle: const Text('Aggiunge i dati che mancano, anche in un account o progetto nuovo.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _ripristina(context),
          ),
        ],
      ),
    );
  }
}
