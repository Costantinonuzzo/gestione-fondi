import 'dart:convert' show utf8;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../comune/formati.dart';
import '../configurazione.dart';
import '../dati/banca.dart';
import 'profilo.dart' show paddingImpostazioni;

const etichettaChiavePropria = 'Usa la tua applicazione Enable Banking';
const indirizzoEnableBanking = 'https://enablebanking.com/cp/applications';

/// L'indirizzo di ritorno della funzione banca, se il server non ne indica un altro
/// (lo dice solo la versione della funzione con la rotta "stato").
const indirizzoRitornoPredefinito = '${Configurazione.supabaseUrl}/functions/v1/banca/ritorno';

/// Pagine del sito che Enable Banking chiede quando si crea un'applicazione.
const indirizzoPrivacy = 'https://costantinonuzzo.github.io/gestione-fondi/privacy.html';
const indirizzoTermini = 'https://costantinonuzzo.github.io/gestione-fondi/termini.html';

Future<bool> _apriNelBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

/// Il contenuto del file .pem scelto dall'utente (null se annulla).
Future<String?> _scegliFilePem() async {
  final f = await FilePicker.pickFile(dialogTitle: 'Scegli il file .pem');
  if (f == null) return null;
  return utf8.decode(await f.readAsBytes(), allowMalformed: true);
}

Future<void> apriChiavePropria(BuildContext context, SincronizzatoreBanca banca) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaChiavePropria(banca: banca)));

/// La propria applicazione Enable Banking: ogni utente puo' leggere i propri conti
/// gratis con una applicazione sua, invece di aspettare l'abilitazione di chi gestisce l'app.
/// L'ID e la chiave vanno al server, che li prova e salva la chiave cifrata.
class PaginaChiavePropria extends StatefulWidget {
  const PaginaChiavePropria({
    super.key,
    required this.banca,
    this.apriIndirizzo = _apriNelBrowser,
    this.scegliFile = _scegliFilePem,
  });
  final SincronizzatoreBanca banca;
  final Future<bool> Function(Uri indirizzo) apriIndirizzo;
  final Future<String?> Function() scegliFile;

  @override
  State<PaginaChiavePropria> createState() => _PaginaChiavePropriaState();
}

class _PaginaChiavePropriaState extends State<PaginaChiavePropria> {
  final _modulo = GlobalKey<FormState>();
  final _appId = TextEditingController();
  final _chiave = TextEditingController();
  bool _invio = false;

  static final _formaId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    if (widget.banca.stato.value == null) widget.banca.caricaStato();
  }

  @override
  void dispose() {
    _appId.dispose();
    _chiave.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    if (!_modulo.currentState!.validate()) return;
    final messaggi = ScaffoldMessenger.of(context);
    setState(() => _invio = true);
    try {
      await widget.banca.ponte.salvaCredenziali(appId: _appId.text.trim(), chiave: _chiave.text.trim());
      await widget.banca.caricaStato();
      _chiave.clear();
      _appId.clear();
      messaggi.showSnackBar(
        const SnackBar(content: Text('Applicazione salvata: ora puoi collegare i tuoi conti da Banca.')),
      );
    } on ErroreBanca catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.messaggio)));
    } finally {
      if (mounted) setState(() => _invio = false);
    }
  }

  Future<void> _rimuovi() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Togliere la tua applicazione?'),
        content: const Text(
          'I conti collegati con questa applicazione verranno scollegati; i movimenti già importati restano. '
          'Potrai inserirla di nuovo quando vuoi.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Rimuovi')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messaggi = ScaffoldMessenger.of(context);
    setState(() => _invio = true);
    try {
      await widget.banca.ponte.rimuoviCredenziali();
      await widget.banca.caricaStato();
      try {
        await widget.banca.ricarica();
      } on ErroreBanca catch (_) {
        // l'elenco si rilegge alla prossima apertura
      }
      messaggi.showSnackBar(const SnackBar(content: Text('Applicazione rimossa.')));
    } on ErroreBanca catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.messaggio)));
    } finally {
      if (mounted) setState(() => _invio = false);
    }
  }

  Future<void> _copia(String indirizzo) async {
    await Clipboard.setData(ClipboardData(text: indirizzo));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Indirizzo copiato')));
  }

  Future<void> _daFile() async {
    final testo = await widget.scegliFile();
    if (testo != null && mounted) setState(() => _chiave.text = testo.trim());
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('La tua applicazione Enable Banking')),
      body: ValueListenableBuilder<StatoBanca?>(
        valueListenable: widget.banca.stato,
        builder: (context, stato, _) {
          final propria = stato?.chiavePropria;
          final ritorno = stato?.ritorno ?? indirizzoRitornoPredefinito;
          return Form(
            key: _modulo,
            child: ListView(
              padding: paddingImpostazioni(context),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 8, 4, 16),
                  child: Text(
                    'Enable Banking è gratuito per leggere i propri conti con una propria applicazione. '
                    'Ti registri con l\'email, crei l\'applicazione, colleghi i tuoi conti e incolli qui il suo ID '
                    'e la sua chiave: da quel momento l\'app legge i tuoi conti con la tua applicazione, senza '
                    'passare da nessun altro. La chiave viaggia e viene salvata cifrata, e non compare più in chiaro.',
                  ),
                ),
                if (propria != null) ...[
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.vpn_key_outlined),
                      title: const Text('Applicazione salvata'),
                      subtitle: Text(
                        'ID ${propria.appId}${propria.dal != null ? ' · dal ${data(propria.dal!)}' : ''}',
                      ),
                      trailing: TextButton(onPressed: _invio ? null : _rimuovi, child: const Text('Rimuovi')),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
                    child: Text(
                      'Per cambiare applicazione incolla qui sotto i nuovi dati e salva: sostituiscono quelli attuali.',
                      style: testo.bodySmall,
                    ),
                  ),
                ],
                Text('Come si fa', style: testo.titleMedium),
                const SizedBox(height: 8),
                _Passo(
                  1,
                  'Vai su enablebanking.com e registrati con la tua email: arriva un link di accesso, senza password.',
                  azione: OutlinedButton.icon(
                    onPressed: () => widget.apriIndirizzo(Uri.parse(indirizzoEnableBanking)),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Apri Enable Banking'),
                  ),
                ),
                _Passo(
                  2,
                  'In "Applications" crea una nuova applicazione: ambiente Production, un nome a piacere e '
                  'questi tre indirizzi:',
                  dettaglio: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (etichetta, indirizzo) in [
                        ('Redirect URL', ritorno),
                        ('Privacy policy URL', indirizzoPrivacy),
                        ('Terms of service URL', indirizzoTermini),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(etichetta, style: testo.labelMedium),
                                    SelectableText(
                                      indirizzo,
                                      style: testo.bodySmall?.copyWith(fontFamily: 'monospace'),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => _copia(indirizzo),
                                icon: const Icon(Icons.copy),
                                tooltip: 'Copia: $etichetta',
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const _Passo(
                  3,
                  'Fai generare la chiave al browser e scarica il file .pem: il suo nome è l\'ID dell\'applicazione. '
                  'Conservalo: Enable Banking non lo mostra più.',
                ),
                const _Passo(
                  4,
                  'Nell\'applicazione premi "Activate by linking accounts" e collega i tuoi conti, autenticandoti con '
                  'la tua banca: nell\'uso gratuito si leggono solo i conti collegati qui.',
                ),
                const _Passo(
                  5,
                  'Incolla qui sotto l\'ID e il contenuto del file .pem e salva. Poi, in Banca, premi "Collega" sul '
                  'tuo conto e scegli la tua banca.',
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _appId,
                  decoration: const InputDecoration(
                    labelText: 'ID dell\'applicazione',
                    helperText: 'Come il nome del file .pem, senza ".pem"',
                    border: OutlineInputBorder(),
                  ),
                  autocorrect: false,
                  validator: (v) => _formaId.hasMatch((v ?? '').trim())
                      ? null
                      : 'L\'ID è una sigla come 1a2b3c4d-1234-1234-1234-123456789abc',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _chiave,
                  decoration: const InputDecoration(
                    labelText: 'Chiave privata (contenuto del file .pem)',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                  minLines: 4,
                  maxLines: 8,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: testo.bodySmall?.copyWith(fontFamily: 'monospace'),
                  validator: (v) => (v ?? '').contains('PRIVATE KEY')
                      ? null
                      : 'Incolla tutto il file .pem, comprese le righe BEGIN e END',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _invio ? null : _daFile,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('Scegli il file .pem'),
                    ),
                    FilledButton.icon(
                      onPressed: _invio ? null : _salva,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_invio ? 'Salvataggio…' : 'Salva'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                  child: Text(
                    'Puoi rimuovere l\'applicazione quando vuoi. I consensi dati alla banca durano al massimo 180 '
                    'giorni e li revochi anche dal pannello di Enable Banking.',
                    style: testo.bodySmall,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Passo extends StatelessWidget {
  const _Passo(this.numero, this.testo, {this.dettaglio, this.azione});
  final int numero;
  final String testo;
  final Widget? dettaglio;
  final Widget? azione;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: schema.primaryContainer,
            child: Text(
              '$numero',
              style: TextStyle(color: schema.onPrimaryContainer, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(testo),
                if (dettaglio != null) Padding(padding: const EdgeInsets.only(top: 4), child: dettaglio),
                if (azione != null) Padding(padding: const EdgeInsets.only(top: 6), child: azione),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
