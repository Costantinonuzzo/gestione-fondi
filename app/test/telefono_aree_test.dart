// Telefono: le cinque aree, le schede e le pagine piu' usate stanno nello schermo.
// Il banco comune e le istruzioni per le schermate sono in aiuti/banco_telefono.dart.
import 'package:flutter_test/flutter_test.dart';

import 'aiuti/banco_telefono.dart';

void main() {
  preparaTelefono();

  testWidgets(
    'telefono: le cinque aree e le loro schede stanno nello schermo',
    timeout: const Timeout(Duration(minutes: 8)),
    (tester) async {
      final foto = Fotografo(tester, cartellaSchermate);
      await avvia(tester);
      await giroAree(tester, foto);
      await fine(tester, foto, 'Qualcosa esce dallo schermo del telefono');
    },
  );

  testWidgets('telefono: le pagine piu\' usate stanno nello schermo', timeout: const Timeout(Duration(minutes: 8)), (
    tester,
  ) async {
    final foto = Fotografo(tester, cartellaSchermate);
    await avvia(tester);
    await giroPagine(tester, foto);
    await fine(tester, foto, 'Qualcosa esce dallo schermo del telefono');
  });
}
