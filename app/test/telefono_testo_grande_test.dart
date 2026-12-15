// Telefono col testo grande (130%): aree e pagine stanno nello schermo.
// Il banco comune e le istruzioni per le schermate sono in aiuti/banco_telefono.dart.
import 'package:flutter_test/flutter_test.dart';

import 'aiuti/banco_telefono.dart';

void main() {
  preparaTelefono();

  testWidgets(
    'testo grande: aree e pagine stanno nello schermo al 130%',
    timeout: const Timeout(Duration(minutes: 12)),
    (tester) async {
      final foto = Fotografo(tester, cartellaSchermate == null ? null : '$cartellaSchermate/grande');
      await avvia(tester, testo: 1.3);
      await giroAree(tester, foto);
      await giroPagine(tester, foto);
      await fine(tester, foto, 'Col testo grande qualcosa esce dallo schermo');
    },
  );
}
