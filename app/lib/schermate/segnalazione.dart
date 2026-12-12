import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import 'profilo.dart' show paddingImpostazioni;
import '../dati/aggiornamenti.dart' show versioneApp;
import '../dati/registro.dart';
import '../dati/segnalazioni.dart';
import '../dati/servizi.dart';

/// Apre il modulo; [testo] e [atteso] arrivano gia' scritti (es. la richiesta di abilitare la banca).
Future<void> apriSegnalazione(BuildContext context, {String? testo, String? atteso}) => Navigator.of(context)
    .push(
      MaterialPageRoute<void>(
        builder: (_) => PaginaSegnalazione(testo: testo, atteso: atteso),
      ),
    );

/// Riga del Profilo che apre il modulo e dice se c'e' qualcosa in attesa di rete.
class RigaSegnalazione extends StatelessWidget {
  const RigaSegnalazione({super.key, this.leading});
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final segnalazioni = Servizi.of(context).segnalazioni;
    return StreamBuilder<int>(
      stream: segnalazioni?.inCoda(),
      initialData: 0,
      builder: (context, n) {
        final inCoda = n.data ?? 0;
        return Card(
          child: ListTile(
            leading: leading ?? const Icon(Icons.feedback_outlined),
            title: const Text('Segnala un problema'),
            subtitle: Text(
              inCoda == 0
                  ? 'Qualcosa non va? Scrivilo qui: arriva a chi sviluppa l\'app'
                  : (inCoda == 1
                        ? '1 segnalazione in attesa di rete: parte da sola'
                        : '$inCoda segnalazioni in attesa di rete: partono da sole'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => apriSegnalazione(context),
          ),
        );
      },
    );
  }
}

/// Il modulo: cosa e' successo, cosa ci si aspettava, registro allegato o no.
class PaginaSegnalazione extends StatefulWidget {
  const PaginaSegnalazione({super.key, this.versione = versioneApp, this.testo, this.atteso});
  final int versione;

  /// Campi gia' compilati all'apertura (l'utente li puo' cambiare).
  final String? testo;
  final String? atteso;

  @override
  State<PaginaSegnalazione> createState() => _PaginaSegnalazioneState();
}

class _PaginaSegnalazioneState extends State<PaginaSegnalazione> {
  final _modulo = GlobalKey<FormState>();
  late final _testo = TextEditingController(text: widget.testo);
  late final _atteso = TextEditingController(text: widget.atteso);
  bool _conRegistro = true;
  bool _invio = false;

  @override
  void dispose() {
    _testo.dispose();
    _atteso.dispose();
    super.dispose();
  }

  Future<void> _invia() async {
    if (!_modulo.currentState!.validate()) return;
    final segnalazioni = Servizi.of(context).segnalazioni;
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context);
    setState(() => _invio = true);
    try {
      final esito = segnalazioni == null
          ? EsitoSegnalazione.inCoda
          : await segnalazioni.invia(testo: _testo.text, atteso: _atteso.text, conRegistro: _conRegistro);
      navigatore.pop();
      messaggi.showSnackBar(
        SnackBar(
          content: Text(switch (esito) {
            EsitoSegnalazione.inviata => 'Grazie! Segnalazione inviata.',
            EsitoSegnalazione.inCoda =>
              segnalazioni?.errore.value == null
                  ? 'Segnalazione salvata: parte da sola appena c\'è la rete.'
                  : 'Segnalazione salvata, parte da sola appena possibile (${segnalazioni!.errore.value}).',
          }),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _invio = false);
      messaggi.showSnackBar(SnackBar(content: Text('Segnalazione non salvata: $e')));
    }
  }

  /// La versione installata: quella che conosce l'archivio, altrimenti quella della build.
  int get _versione => Servizi.of(context).segnalazioni?.versione ?? widget.versione;

  Future<void> _copia() async {
    await Clipboard.setData(
      ClipboardData(
        text: ArchivioSegnalazioni.testoDaCopiare(
          testo: _testo.text,
          atteso: _atteso.text,
          conRegistro: _conRegistro,
          versione: _versione,
        ),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Testo copiato: incollalo nel messaggio a chi ti aiuta')));
  }

  @override
  Widget build(BuildContext context) {
    final righe = Registro.voci.length;
    final versione = _versione;
    return Scaffold(
      appBar: AppBar(title: const Text('Segnala un problema')),
      body: Form(
        key: _modulo,
        child: ListView(
          padding: paddingImpostazioni(context),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 8, 4, 16),
              child: Text(
                'Racconta cosa è successo: più dettagli dai (dove eri, cosa hai premuto, cosa è comparso), '
                'prima si trova la causa. Legge solo chi sviluppa l\'app.',
              ),
            ),
            TextFormField(
              controller: _testo,
              decoration: const InputDecoration(
                labelText: 'Cosa è successo?',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              minLines: 4,
              maxLines: 8,
              maxLength: 4000,
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Scrivi cosa è successo' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _atteso,
              decoration: const InputDecoration(
                labelText: 'Cosa ti aspettavi? (facoltativo)',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              minLines: 2,
              maxLines: 5,
              maxLength: 4000,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 8),
            Card(
              child: SwitchListTile(
                value: _conRegistro,
                onChanged: (v) => setState(() => _conRegistro = v),
                title: const Text('Allega il registro degli errori'),
                subtitle: Text(
                  righe == 0
                      ? 'È vuoto: nessun errore registrato su questo dispositivo'
                      : '$righe ${righe == 1 ? 'riga' : 'righe'} di messaggi tecnici, senza i tuoi movimenti',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
              child: Text(
                'Partono anche ${versione > 0 ? 'la versione dell\'app ($versione)' : 'la versione dell\'app'} '
                'e il sistema che usi; l\'email del tuo account serve solo per risponderti.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            FilledButton.icon(
              onPressed: _invio ? null : _invia,
              icon: const Icon(Icons.send_outlined),
              label: Text(_invio ? 'Invio…' : 'Invia'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _copia,
              icon: const Icon(Icons.copy),
              label: const Text('Copia il testo'),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                '"Copia il testo" prepara lo stesso contenuto da incollare in un\'email o in una chat.',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
