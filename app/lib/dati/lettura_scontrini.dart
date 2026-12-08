import 'dart:io';
import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

/// Foto di uno scontrino con quello che se ne e' letto.
class FotoScontrino {
  const FotoScontrino({required this.byte, required this.estensione, required this.lettura});
  final Uint8List byte;
  final String estensione;
  final LetturaScontrino lettura;
}

/// Fotografa (o sceglie dalla galleria) uno scontrino e ne legge totale, data
/// e negozio sul dispositivo, senza mandare la foto a nessun servizio.
abstract class LettoreScontrini {
  /// null se la persona annulla.
  Future<FotoScontrino?> scatta({bool galleria = false});
}

/// Il lettore del telefono (solo Android: il riconoscimento del testo di ML Kit
/// gira sul dispositivo, col modello incluso nell'app).
LettoreScontrini? lettoreDelDispositivo() => Platform.isAndroid ? LettoreTelefono() : null;

class LettoreTelefono implements LettoreScontrini {
  @override
  Future<FotoScontrino?> scatta({bool galleria = false}) async {
    final x = await ImagePicker().pickImage(
      source: galleria ? ImageSource.gallery : ImageSource.camera,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    if (x == null) return null;
    final byte = await x.readAsBytes();
    final nome = x.name.toLowerCase();
    final estensione = nome.contains('.') ? nome.split('.').last : 'jpg';
    final riconoscitore = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final testo = await riconoscitore.processImage(InputImage.fromFilePath(x.path));
      final pezzi = [
        for (final b in testo.blocks)
          for (final l in b.lines)
            PezzoTesto(
              l.text,
              sinistra: l.boundingBox.left,
              alto: l.boundingBox.top,
              basso: l.boundingBox.bottom,
            ),
      ];
      return FotoScontrino(
        byte: byte,
        estensione: estensione,
        lettura: leggiTestoScontrino(ricomponiRighe(pezzi), oggi: DateTime.now()),
      );
    } catch (_) {
      // se il riconoscimento non va, la foto resta utile come scontrino allegato
      return FotoScontrino(byte: byte, estensione: estensione, lettura: const LetturaScontrino());
    } finally {
      await riconoscitore.close();
    }
  }
}
