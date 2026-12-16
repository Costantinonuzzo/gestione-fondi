import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../dati/aggiornamenti.dart';

/// Apre un indirizzo nel browser; restituisce false se non ci riesce.
typedef ApriPagina = Future<bool> Function(Uri indirizzo);

Future<bool> _apriNelBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

/// Se c'è una versione nuova chiede se aggiornare; "Aggiorna" scarica nel
/// browser l'installer (Windows) o l'APK (Android), oppure apre la pagina
/// della release. Con [forza] controlla subito e dice anche se non c'è nulla.
///
/// Su Windows l'installer chiude l'app, la aggiorna e la riapre.
/// Il repository è privato: il download passa dal browser, dove l'utente ha
/// già fatto l'accesso a GitHub.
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
    final file = v.scarica;
    if (file != null && await apri(file)) {
      messaggi?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 10),
          content: Text(
            defaultTargetPlatform == TargetPlatform.android
                ? 'Quando il download finisce, apri il file e installalo.'
                : 'Quando il download finisce, apri GestioneFondi-Setup.exe: l\'app si aggiorna e si riapre.',
          ),
        ),
      );
    } else if (!await apri(v.pagina)) {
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

  /// Su Windows: l'app gira dalla cartella dello zip e non dall'installazione.
  static bool get _daZip {
    if (kIsWeb || !Platform.isWindows) return false;
    return !Platform.resolvedExecutable.toLowerCase().contains(r'\programs\gestione fondi\');
  }

  @override
  Widget build(BuildContext context) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final diretto = versione.scarica != null;
    final come = switch ((android, diretto)) {
      (true, true) => 'Con "Aggiorna" scarichi il nuovo APK: aprilo e installalo sopra quello attuale.',
      (true, false) => 'Dalla pagina scarica GestioneFondi-Android.apk e installalo sopra quello attuale.',
      (false, true) =>
        'Con "Aggiorna" scarichi il programma di installazione: aprilo e l\'app si aggiorna e si riapre da sola.'
            '${_daZip ? ' Da lì in poi aprila dal menu Start o dall\'icona sul desktop: la cartella dello zip si può cancellare.' : ''}',
      (false, false) =>
        'Dalla pagina scarica GestioneFondi-Setup.exe e aprilo: l\'app si aggiorna e si riapre da sola.',
    };
    return AlertDialog(
      icon: const Icon(Icons.system_update_alt),
      title: const Text('È disponibile una nuova versione'),
      content: Text('Versione ${versione.numero} (hai la $installata).\n\n$come I tuoi dati restano.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Più tardi')),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: Icon(diretto ? Icons.download : Icons.open_in_new),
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
    final bottone = attivo
        ? TextButton(
            onPressed: () => proponiAggiornamento(context, c, forza: true),
            child: const Text('Controlla aggiornamenti'),
          )
        : null;
    final nota = Text(
      attivo
          ? 'All\'apertura l\'app controlla se ce n\'è una più nuova'
          : 'Questa copia non è stata scaricata dalle Releases di GitHub',
    );
    // sul telefono il bottone a destra stringeva il testo a una parola per riga:
    // sotto la nota, invece
    final stretto = MediaQuery.sizeOf(context).width < 600;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text(attivo ? 'Versione ${c.versione}' : 'Versione di sviluppo'),
        subtitle: stretto && bottone != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  nota,
                  Padding(padding: const EdgeInsets.only(top: 4), child: bottone),
                ],
              )
            : nota,
        trailing: stretto ? null : bottone,
      ),
    );
  }
}
