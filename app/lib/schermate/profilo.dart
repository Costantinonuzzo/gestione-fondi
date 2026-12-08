import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' show SyncStatus;

import '../comune/errori.dart';
import '../comune/formati.dart';
import '../configurazione.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Account, stato della sincronizzazione e inviti nello spazio di coppia.
class Profilo extends StatefulWidget {
  const Profilo({super.key});

  @override
  State<Profilo> createState() => _ProfiloState();
}

class _ProfiloState extends State<Profilo> {
  StreamSubscription<List<Spazio>>? _ascoltoSpazi;
  List<Spazio> _spazi = const [];
  final _codice = TextEditingController();
  String? _erroreCodice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ascoltato qui: l'elenco sta in una ListView che puo' ricreare le righe
    _ascoltoSpazi ??= Servizi.of(context).archivio.spazi().listen((s) => setState(() => _spazi = s));
  }

  @override
  void dispose() {
    _ascoltoSpazi?.cancel();
    _codice.dispose();
    super.dispose();
  }

  Future<void> _invita(Spazio spazio) async {
    final sinc = Servizi.of(context).sinc;
    final email = TextEditingController();
    final indirizzo = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Invita in "${spazio.nome}"'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Scrivi l\'email con cui l\'altra persona si è registrata (o si registrerà) '
                'nell\'app. Riceverai un codice da mandarle: vale 7 giorni.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: email,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, email.text), child: const Text('Crea codice')),
        ],
      ),
    );
    if (indirizzo == null || !indirizzo.contains('@')) return;
    try {
      final codice = await sinc.creaInvito(spazio.id, indirizzo);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Codice di invito'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mandalo all\'altra persona: dopo l\'accesso lo incolla nel Cruscotto '
                'o nel Profilo, alla voce "Hai ricevuto un codice di invito?".',
              ),
              const SizedBox(height: 12),
              SelectableText(codice, style: const TextStyle(fontFamily: 'monospace')),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: codice)),
              child: const Text('Copia'),
            ),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fatto')),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messaggioErrore(e))));
    }
  }

  Future<void> _accetta() async {
    final sinc = Servizi.of(context).sinc;
    setState(() => _erroreCodice = null);
    try {
      await sinc.accettaInvito(_codice.text);
      _codice.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invito accettato: lo spazio arriva con la sincronizzazione.')),
      );
    } catch (e) {
      setState(() => _erroreCodice = messaggioErrore(e));
    }
  }

  Future<void> _esci() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uscire dall\'account?'),
        content: const Text(
          'I dati salvati su questo dispositivo vengono cancellati. '
          'Le modifiche non ancora inviate al server andrebbero perse.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Esci')),
        ],
      ),
    );
    if (conferma == true && mounted) await Servizi.of(context).sinc.esci();
  }

  @override
  Widget build(BuildContext context) {
    final servizi = Servizi.of(context);
    final sinc = servizi.sinc;
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Profilo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(sinc.email ?? ''),
              subtitle: const Text('Account'),
              trailing: TextButton(onPressed: _esci, child: const Text('Esci')),
            ),
          ),
          const SizedBox(height: 8),
          StreamBuilder<SyncStatus>(
            stream: servizi.archivio.db.statusStream,
            initialData: servizi.archivio.db.currentStatus,
            builder: (context, s) => _StatoSincronizzazione(s.data!),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: sinc.ultimoRifiuto,
            builder: (context, rifiuto, _) => rifiuto == null
                ? const SizedBox.shrink()
                : Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: const Text('Una modifica è stata rifiutata dal server'),
                      subtitle: Text(rifiuto),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Text('Spazi', style: testo.titleMedium),
          for (final spazio in _spazi)
            Card(
              child: ListTile(
                leading: Icon(spazio.condiviso ? Icons.group_outlined : Icons.person_outline),
                title: Text(spazio.condiviso ? spazio.nome : 'Personale'),
                subtitle: Text(spazio.condiviso ? 'Condiviso' : 'Visibile solo a te'),
                trailing: spazio.condiviso && spazio.ownerId == sinc.utenteId
                    ? OutlinedButton.icon(
                        onPressed: () => _invita(spazio),
                        icon: const Icon(Icons.person_add_alt),
                        label: const Text('Invita'),
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 16),
          Text('Hai ricevuto un codice di invito?', style: testo.titleSmall),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codice,
                  decoration: InputDecoration(labelText: 'Codice di invito', errorText: _erroreCodice),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: _accetta, child: const Text('Entra')),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatoSincronizzazione extends StatelessWidget {
  const _StatoSincronizzazione(this.stato);
  final SyncStatus stato;

  @override
  Widget build(BuildContext context) {
    final (IconData icona, String titolo) = switch (stato) {
      _ when !Configurazione.sincronizzazioneConfigurata => (
        Icons.cloud_upload_outlined,
        'Solo invio al server (PowerSync non ancora configurato)',
      ),
      SyncStatus(anyError: != null) => (
        Icons.sync_problem,
        'Problema di sincronizzazione, nuovo tentativo in corso',
      ),
      SyncStatus(uploading: true) ||
      SyncStatus(downloading: true) => (Icons.sync, 'Sincronizzazione in corso'),
      SyncStatus(connected: true) => (Icons.cloud_done_outlined, 'Sincronizzato in tempo reale'),
      SyncStatus(connecting: true) => (Icons.cloud_sync_outlined, 'Collegamento in corso'),
      _ => (Icons.cloud_off_outlined, 'Non collegato: le modifiche partono appena torna la rete'),
    };
    final ultima = stato.lastSyncedAt;
    return Card(
      child: ListTile(
        leading: Icon(icona),
        title: Text(titolo),
        subtitle: ultima == null
            ? null
            : Text(
                'Ultima sincronizzazione: ${data(ultima)} '
                '${ultima.hour.toString().padLeft(2, '0')}:${ultima.minute.toString().padLeft(2, '0')}',
              ),
      ),
    );
  }
}
