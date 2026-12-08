import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../dati/archivio.dart';
import '../dati/scontrini.dart';

/// File scelto dall'utente, prima di allegarlo.
typedef FileScelto = ({Uint8List byte, String estensione});

bool get _telefono =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

String _estensione(String nome) => p.extension(nome).replaceFirst('.', '').toLowerCase();

/// Foto ridotta a una dimensione che resta leggibile ma pesa poco.
Future<FileScelto?> _daImagePicker(ImageSource fonte) async {
  final x = await ImagePicker().pickImage(source: fonte, maxWidth: 1800, maxHeight: 1800, imageQuality: 80);
  if (x == null) return null;
  final ext = _estensione(x.name);
  return (byte: await x.readAsBytes(), estensione: ext.isEmpty ? 'jpg' : ext);
}

Future<FileScelto?> _daFile() async {
  final f = await FilePicker.pickFile(
    dialogTitle: 'Scegli la foto o il PDF dello scontrino',
    type: FileType.custom,
    allowedExtensions: mimeScontrino.keys.toList(),
  );
  if (f == null) return null;
  return (byte: await f.readAsBytes(), estensione: _estensione(f.name));
}

/// Scontrini del movimento: miniature, aggiunta da fotocamera, galleria o file.
class SezioneScontrini extends StatefulWidget {
  const SezioneScontrini({super.key, required this.m, required this.scontrini});
  final VoceMovimento m;
  final ArchivioScontrini scontrini;

  @override
  State<SezioneScontrini> createState() => _SezioneScontriniState();
}

class _SezioneScontriniState extends State<SezioneScontrini> {
  late final Stream<List<Scontrino>> _elenco = widget.scontrini.diMovimento(widget.m.id);
  final _file = <String, Future<File?>>{};
  bool _salvo = false;

  Future<File?> _fileDi(Scontrino s) => _file[s.id] ??= widget.scontrini.file(s);

  Future<void> _aggiungi(Future<FileScelto?> Function() scegli) async {
    final messaggi = ScaffoldMessenger.of(context);
    try {
      final scelto = await scegli();
      if (scelto == null) return;
      setState(() => _salvo = true);
      await widget.scontrini.aggiungi(
        spaceId: widget.m.spaceId,
        transactionId: widget.m.id,
        byte: scelto.byte,
        estensione: scelto.estensione,
      );
    } on ArgumentError catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('${e.message}')));
    } catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('Scontrino non aggiunto: $e')));
    } finally {
      if (mounted) setState(() => _salvo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fotocamera = _telefono && ImagePicker().supportsImageSource(ImageSource.camera);
    return StreamBuilder<List<Scontrino>>(
      stream: _elenco,
      builder: (context, s) {
        final elenco = s.data ?? const <Scontrino>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Scontrini', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            if (elenco.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final x in elenco)
                      MiniaturaScontrino(
                        key: ValueKey(x.id),
                        scontrino: x,
                        file: _fileDi(x),
                        onTap: () => apriScontrino(context, x, _fileDi(x), widget.scontrini),
                      ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (fotocamera)
                  OutlinedButton.icon(
                    onPressed: _salvo ? null : () => _aggiungi(() => _daImagePicker(ImageSource.camera)),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Scatta foto'),
                  ),
                if (_telefono)
                  OutlinedButton.icon(
                    onPressed: _salvo ? null : () => _aggiungi(() => _daImagePicker(ImageSource.gallery)),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Dalla galleria'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _salvo ? null : () => _aggiungi(_daFile),
                    icon: const Icon(Icons.attach_file),
                    label: const Text('Allega foto o PDF'),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class MiniaturaScontrino extends StatelessWidget {
  const MiniaturaScontrino({super.key, required this.scontrino, required this.file, this.onTap});
  final Scontrino scontrino;
  final Future<File?> file;
  final VoidCallback? onTap;

  static const lato = 88.0;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    Widget segnaposto(IconData icona, [String? testo]) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icona, color: schema.onSurfaceVariant),
        if (testo != null)
          Text(testo, style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.center),
      ],
    );
    return Tooltip(
      message: scontrino.daInviare ? 'Scontrino (non ancora inviato al server)' : 'Scontrino',
      child: Material(
        color: schema.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: lato,
            height: lato,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (scontrino.pdf)
                  segnaposto(Icons.picture_as_pdf_outlined, 'PDF')
                else
                  FutureBuilder<File?>(
                    future: file,
                    builder: (context, f) {
                      if (f.connectionState != ConnectionState.done) {
                        return const Center(
                          child: SizedBox.square(dimension: 20, child: CircularProgressIndicator()),
                        );
                      }
                      if (f.data == null) return segnaposto(Icons.cloud_off_outlined, 'Non disponibile');
                      return Image.file(
                        f.data!,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        errorBuilder: (_, _, _) => segnaposto(Icons.broken_image_outlined),
                      );
                    },
                  ),
                if (scontrino.daInviare)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Icon(Icons.cloud_upload_outlined, size: 18, color: schema.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scontrino a tutto schermo, con zoom ed eliminazione.
Future<void> apriScontrino(
  BuildContext context,
  Scontrino s,
  Future<File?> file,
  ArchivioScontrini archivio,
) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: const Text('Scontrino'),
          actions: [
            IconButton(
              tooltip: 'Elimina scontrino',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final navigatore = Navigator.of(context);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Eliminare lo scontrino?'),
                    content: const Text('Il file viene cancellato anche dagli altri dispositivi.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Annulla'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Elimina'),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                await archivio.elimina(s);
                navigatore.pop();
              },
            ),
          ],
        ),
        body: FutureBuilder<File?>(
          future: file,
          builder: (context, f) {
            if (f.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final file = f.data;
            if (file == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Il file non è su questo dispositivo e ora non si riesce a scaricarlo. '
                    'Controlla la connessione, oppure aspetta che l\'altro dispositivo lo invii.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (s.pdf) {
              return Center(
                child: FilledButton.icon(
                  onPressed: () => launchUrl(Uri.file(file.path)),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Apri il PDF'),
                ),
              );
            }
            return InteractiveViewer(maxScale: 6, child: Center(child: Image.file(file)));
          },
        ),
      ),
    ),
  );
}
