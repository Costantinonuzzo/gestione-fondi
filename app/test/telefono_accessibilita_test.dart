// Telefono: nomi per lo screen reader, bersagli da 48 punti, contrasto dei testi.
// Il banco comune e le istruzioni per le schermate sono in aiuti/banco_telefono.dart.
import 'package:flutter_test/flutter_test.dart';

import 'aiuti/banco_telefono.dart';

void main() {
  preparaTelefono();

  testWidgets(
    'accessibilita\': nomi per lo screen reader, bersagli da 48 punti, contrasto dei testi',
    timeout: const Timeout(Duration(minutes: 12)),
    (tester) async {
      // Va chiuso prima della fine del test (non in addTearDown): il framework controlla
      // gli handle aperti subito dopo il corpo del test.
      final semantica = tester.ensureSemantics();
      try {
        final foto = Fotografo(tester, cartellaSchermate == null ? null : '$cartellaSchermate/a11y', controlli: true);
        await avvia(tester);
        await giroAree(tester, foto);
        await giroPagine(tester, foto);
        await fine(tester, foto, 'Problemi di accessibilita\'');
      } finally {
        semantica.dispose();
      }
    },
  );
}
