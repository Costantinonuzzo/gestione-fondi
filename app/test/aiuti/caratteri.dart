// I caratteri veri (Inter e le icone Material) per i test che disegnano le
// schermate: senza, il carattere dei test ha lettere larghe uguali e i testi
// escono dai bordi (overflow) anche dove nell'app stanno benissimo.
import 'dart:io';

import 'package:flutter/services.dart';

Future<void> caricaCaratteriDiProva() async {
  final inter = FontLoader('Inter');
  for (final peso in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final f = File('assets/font/Inter-$peso.ttf');
    if (f.existsSync()) inter.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  }
  await inter.load();
  final icone = fileIconeMaterial();
  if (icone != null) {
    final caricatore = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icone.readAsBytesSync())));
    await caricatore.load();
  }
}

/// Il carattere delle icone sta nella cache di Flutter.
File? fileIconeMaterial() {
  final radici = <String>[];
  if (Platform.environment['FLUTTER_ROOT'] case final r?) radici.add(r);
  var d = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    radici.add(d.path);
    d = d.parent;
  }
  for (final r in radici) {
    for (final f in [
      File('$r/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'),
      File('$r/artifacts/material_fonts/MaterialIcons-Regular.otf'),
    ]) {
      if (f.existsSync()) return f;
    }
  }
  return null;
}
