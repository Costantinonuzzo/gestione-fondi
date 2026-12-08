import 'dart:async';

import 'package:flutter/services.dart';
import 'package:fondi_core/fondi_core.dart' show SoglieAvvisi;
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' show SyncStatus;

import '../comune/errori.dart';
import '../comune/formati.dart';
import '../configurazione.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import '../dati/sfondo.dart';
import 'accesso.dart' show cambiaPassword;
import 'aggiornamento.dart';
import 'backup.dart';
import 'banca.dart';
import 'blocco.dart';
import 'registro.dart';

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
    if (conferma != true || !mounted) return;
    final servizi = Servizi.of(context);
    // i dati del dispositivo vengono cancellati: anche il blocco
    await servizi.blocco?.togli();
    await servizi.sinc.esci();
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
              trailing: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: () => cambiaPassword(context), child: const Text('Cambia password')),
                  TextButton(onPressed: _esci, child: const Text('Esci')),
                ],
              ),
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
          if (servizi.blocco case final blocco?) ...[
            const SizedBox(height: 16),
            Text('Blocco dell\'app', style: testo.titleMedium),
            SezioneBlocco(blocco: blocco),
          ],
          const SizedBox(height: 16),
          Text('Backup dei dati', style: testo.titleMedium),
          const SezioneBackup(),
          if (servizi.banca != null) ...[
            const SizedBox(height: 16),
            Text('Banca', style: testo.titleMedium),
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance_outlined),
                title: const Text('Collegamento con la banca'),
                subtitle: const Text('Movimenti automatici dai conti Revolut, in sola lettura'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => apriBanca(context),
              ),
            ),
          ],
          if (servizi.promemoria != null) ...[
            const SizedBox(height: 16),
            Text('Promemoria', style: testo.titleMedium),
            const _Promemoria(),
          ],
          if (servizi.avvisi != null) ...[
            const SizedBox(height: 16),
            Text('Avvisi', style: testo.titleMedium),
            const SezioneAvvisi(),
          ],
          const SizedBox(height: 16),
          Text('App', style: testo.titleMedium),
          SezioneVersione(controllo: servizi.aggiornamenti),
          const RigaRegistro(),
        ],
      ),
    );
  }
}

/// Avvisi su movimenti e budget, su questo dispositivo.
class SezioneAvvisi extends StatefulWidget {
  const SezioneAvvisi({super.key});

  @override
  State<SezioneAvvisi> createState() => _SezioneAvvisiState();
}

class _SezioneAvvisiState extends State<SezioneAvvisi> {
  SoglieAvvisi? _soglie;
  bool _sfondo = true;

  static const _grandi = [0, 5000, 10000, 15000, 20000, 30000, 50000];
  static const _cointestato = [0, 2000, 5000, 10000, 20000];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_soglie == null) unawaited(_carica());
  }

  Future<void> _carica() async {
    final a = Servizi.of(context).archivio.avvisi;
    final soglie = await a.soglie();
    final sfondo = await a.inSfondo();
    if (mounted) {
      setState(() {
        _soglie = soglie;
        _sfondo = sfondo;
      });
    }
  }

  Future<void> _cambia({
    bool? nuovi,
    int? grande,
    int? cointestato,
    bool? doppi,
    bool? budget,
    bool? coppia,
    bool? settimana,
    bool? amici,
    bool? garanzie,
  }) async {
    final servizi = Servizi.of(context);
    final s = _soglie!;
    await servizi.archivio.avvisi.impostaSoglie(
      SoglieAvvisi(
        nuoviMovimenti: nuovi ?? s.nuoviMovimenti,
        spesaGrandeCent: grande ?? s.spesaGrandeCent,
        cointestatoCent: cointestato ?? s.cointestatoCent,
        addebitiDoppi: doppi ?? s.addebitiDoppi,
        budget: budget ?? s.budget,
        resocontoCoppia: coppia ?? s.resocontoCoppia,
        riepilogoSettimana: settimana ?? s.riepilogoSettimana,
        amici: amici ?? s.amici,
        garanzie: garanzie ?? s.garanzie,
      ),
    );
    await servizi.avvisi?.canale.chiediPermesso();
    await _carica();
  }

  Future<void> _cambiaSfondo(bool attivo) async {
    final servizi = Servizi.of(context);
    await servizi.archivio.avvisi.impostaInSfondo(attivo);
    await LavoroInSfondo.imposta(attivo: attivo);
    await _carica();
  }

  String _soglia(int cent) => cent == 0 ? 'Mai' : 'Da ${euro(cent).replaceFirst(',00', '')}';

  Widget _scelta(int valore, List<int> scelte, ValueChanged<int> cambia) => DropdownButton<int>(
    value: scelte.contains(valore) ? valore : null,
    hint: Text(_soglia(valore)),
    onChanged: (v) {
      if (v != null) cambia(v);
    },
    items: [for (final v in scelte) DropdownMenuItem(value: v, child: Text(_soglia(v)))],
  );

  @override
  Widget build(BuildContext context) {
    final s = _soglie;
    if (s == null) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.fiber_new_outlined),
            title: const Text('Movimenti nuovi'),
            subtitle: const Text('Un riepilogo quando arrivano movimenti dalla banca e l\'app non è aperta'),
            value: s.nuoviMovimenti,
            onChanged: (v) => _cambia(nuovi: v),
          ),
          ListTile(
            leading: const Icon(Icons.priority_high),
            title: const Text('Spese grandi'),
            subtitle: const Text('Su qualsiasi conto, tranne bollette e abbonamenti già noti'),
            trailing: _scelta(s.spesaGrandeCent, _grandi, (v) => _cambia(grande: v)),
          ),
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: const Text('Spese sul conto cointestato'),
            subtitle: const Text('Quelle che non hai inserito tu, così sai cosa esce dal conto comune'),
            trailing: _scelta(s.cointestatoCent, _cointestato, (v) => _cambia(cointestato: v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.content_copy_outlined),
            title: const Text('Possibili addebiti doppi'),
            subtitle: const Text('Stesso importo e stessa descrizione sullo stesso conto entro 2 giorni'),
            value: s.addebitiDoppi,
            onChanged: (v) => _cambia(doppi: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.pie_chart_outline),
            title: const Text('Budget'),
            subtitle: const Text(
              'Quando una categoria arriva all\'80% del limite del mese e quando lo supera',
            ),
            value: s.budget,
            onChanged: (v) => _cambia(budget: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.favorite_outline),
            title: const Text('Resoconto di coppia'),
            subtitle: const Text('A inizio mese: quanto avete speso insieme il mese prima e chi deve a chi'),
            value: s.resocontoCoppia,
            onChanged: (v) => _cambia(coppia: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.date_range_outlined),
            title: const Text('Riepilogo della settimana'),
            subtitle: const Text(
              'La domenica sera: quanto hai speso, le categorie più pesanti e cosa arriva la settimana dopo',
            ),
            value: s.riepilogoSettimana,
            onChanged: (v) => _cambia(settimana: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.people_alt_outlined),
            title: const Text('Soldi con gli amici'),
            subtitle: const Text('Il giorno del promemoria: chi ti deve ancora qualcosa (o a chi devi tu)'),
            value: s.amici,
            onChanged: (v) => _cambia(amici: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.verified_user_outlined),
            title: const Text('Garanzie in scadenza'),
            subtitle: const Text('Un mese prima che scada la garanzia di un prodotto comprato'),
            value: s.garanzie,
            onChanged: (v) => _cambia(garanzie: v),
          ),
          if (LavoroInSfondo.supportato)
            SwitchListTile(
              secondary: const Icon(Icons.sync),
              title: const Text('Controlla anche ad app chiusa'),
              subtitle: const Text(
                'Circa ogni 6 ore il telefono legge i movimenti dalla banca e manda gli avvisi, '
                'anche senza aprire l\'app',
              ),
              value: _sfondo,
              onChanged: _cambiaSfondo,
            ),
        ],
      ),
    );
  }
}

/// Promemoria delle scadenze su questo dispositivo.
class _Promemoria extends StatefulWidget {
  const _Promemoria();

  @override
  State<_Promemoria> createState() => _PromemoriaState();
}

class _PromemoriaState extends State<_Promemoria> {
  bool? _attivi;
  int _ora = 9;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_attivi == null) unawaited(_carica());
  }

  Future<void> _carica() async {
    final p = Servizi.of(context).archivio.promemoria;
    final attivi = await p.attivi();
    final ora = await p.ora();
    if (mounted) {
      setState(() {
        _attivi = attivi;
        _ora = ora;
      });
    }
  }

  Future<void> _cambia({bool? attivi, int? ora}) async {
    final servizi = Servizi.of(context);
    final p = servizi.archivio.promemoria;
    if (attivi != null) {
      await p.impostaAttivi(attivi);
      if (attivi) await servizi.promemoria?.canale.chiediPermesso();
    }
    if (ora != null) await p.impostaOra(ora);
    await _carica();
    await servizi.promemoria?.aggiorna();
  }

  Future<void> _prova() async {
    final gestore = Servizi.of(context).promemoria;
    final messaggi = ScaffoldMessenger.of(context);
    final permesso = await gestore?.prova() ?? false;
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          permesso
              ? 'Notifica di prova inviata.'
              : 'Le notifiche sono bloccate: abilitale nelle impostazioni del telefono per questa app.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final attivi = _attivi;
    if (attivi == null) return const SizedBox.shrink();
    final programmabile = Servizi.of(context).promemoria?.canale.programmabile ?? false;
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Promemoria delle scadenze'),
            subtitle: Text(
              'Ti avvisa prima di bollette, abbonamenti, affitto e le altre scadenze, nei giorni scelti '
              'in ciascuna (di solito 7 giorni e 1 giorno prima).'
              '${programmabile ? '' : ' Su questo computer gli avvisi arrivano quando l\'app è aperta.'}',
            ),
            value: attivi,
            onChanged: (v) => _cambia(attivi: v),
          ),
          ListTile(
            enabled: attivi,
            leading: const Icon(Icons.schedule),
            title: const Text('Ora degli avvisi'),
            trailing: DropdownButton<int>(
              value: _ora,
              onChanged: attivi ? (v) => _cambia(ora: v) : null,
              items: [
                for (final o in const [7, 8, 9, 10, 12, 14, 18, 20, 21])
                  DropdownMenuItem(value: o, child: Text('${o.toString().padLeft(2, '0')}:00')),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextButton.icon(
                onPressed: attivi ? _prova : null,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Prova una notifica'),
              ),
            ),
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
