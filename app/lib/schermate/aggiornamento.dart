import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../dati/aggiornamenti.dart';

/// Apre un indirizzo nel browser; restituisce false se non ci riesce.
typedef ApriPagina = Future<bool> Function(Uri indirizzo);

Future<bool> _apriNelBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

/// Se c'è una versione nuova chiede se aggiornare; "Aggiorna" apre la pagina
/// della release. Con [forza] controlla subito e dice anche se non c'è nulla.
Future<void> proponiAggiornamento(
  BuildContext context,
  ControlloAggiornamenti controllo, {
  bool forza = false,
  ApriPagina apri = _apriNelBrowser,
}) async {
  final messaggi = ScaffoldMessenger.maybeOf(context);
  final v = await controllo.daProporre(forza: forza);
  if (!context.mounted) return;
  if (v == null) {
    if (forza) {
      messaggi?.showSnackBar(
        SnackBar(
          content: Text(
            controllo.raggiungibile == false
                ? 'Non riesco a controllare gli aggiornamenti adesso: riprova più tardi'
                : 'Hai già l\'ultima versione',
          ),
        ),
      );
    }
    return;
  }
  final aggiorna = await showDialog<bool>(
    context: context,
    builder: (_) => DialogoAggiornamento(versione: v, installata: controllo.versione),
  );
  if (aggiorna == true) {
    if (!await apri(v.pagina)) {
      messaggi?.showSnackBar(SnackBar(content: Text('Apri questo indirizzo nel browser: ${v.pagina}')));
    }
  } else {
    await controllo.rimanda(v);
  }
}

class DialogoAggiornamento extends StatelessWidget {
  const DialogoAggiornamento({super.key, required this.versione, required this.installata});
  final VersioneDisponibile versione;
  final int installata;

  @override
  Widget build(BuildContext context) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    return AlertDialog(
      icon: const Icon(Icons.system_update_alt),
      title: const Text('È disponibile una nuova versione'),
      content: Text(
        'Versione ${versione.numero} (hai la $installata).\n\n'
        '${android ? 'Dalla pagina scarica GestioneFondi-Android.apk e installalo sopra quella attuale.' : 'Dalla pagina scarica GestioneFondi-Windows.zip, chiudi l\'app ed estrai lo zip al posto della cartella attuale.'} '
        'I tuoi dati restano.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Più tardi')),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Aggiorna'),
        ),
      ],
    );
  }
}

/// Riga del profilo con la versione installata e il controllo a mano.
class SezioneVersione extends StatelessWidget {
  const SezioneVersione({super.key, required this.controllo});
  final ControlloAggiornamenti? controllo;

  @override
  Widget build(BuildContext context) {
    final c = controllo;
    final attivo = c != null && c.attivo;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text(attivo ? 'Versione ${c.versione}' : 'Versione di sviluppo'),
        subtitle: Text(
          attivo
              ? 'All\'apertura l\'app controlla se ce n\'è una più nuova'
              : 'Questa copia non è stata scaricata dalle Releases di GitHub',
        ),
        trailing: attivo
            ? TextButton(
                onPressed: () => proponiAggiornamento(context, c, forza: true),
                child: const Text('Controlla aggiornamenti'),
              )
            : null,
      ),
    );
  }
}
