import 'dart:async';

import 'package:flutter/services.dart';
import 'package:fondi_core/fondi_core.dart' show SoglieAvvisi;
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' show SyncStatus;

import '../comune/errori.dart';
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../configurazione.dart';
import '../dati/accessibilita.dart';
import '../dati/archivio.dart';
import '../dati/aspetto.dart';
import '../dati/servizi.dart';
import '../dati/sfondo.dart';
import 'accesso.dart' show cambiaPassword;
import 'aggiornamento.dart';
import 'backup.dart';
import 'banca.dart';
import 'blocco.dart';
import 'come_iniziare.dart';
import 'registro.dart';
import 'segnalazione.dart';

part 'profilo/account.dart';
part 'profilo/avvisi.dart';
part 'profilo/avanzate.dart';

/// Account, spazi e inviti, sicurezza, banca e backup, notifiche e app.
/// Le cose tecniche (sincronizzazione, registro degli errori) stanno in Avanzate.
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
    final servizi = Servizi.of(context);
    final inAttesa = await servizi.sinc.modificheInAttesa();
    if (!mounted) return;
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uscire dall\'account?'),
        content: Text(testoUscita(inAttesa)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(inAttesa > 0 ? 'Esci comunque' : 'Esci'),
          ),
        ],
      ),
    );
    if (conferma != true || !mounted) return;
    // i dati del dispositivo vengono cancellati: anche il blocco
    await servizi.blocco?.togli();
    await servizi.sinc.esci();
  }

  /// Cancellazione dell'account: spiega cosa sparisce, chiede di scrivere
  /// ELIMINA, poi chiama il server e svuota il dispositivo.
  Future<void> _eliminaAccount() async {
    final conferma = await showDialog<bool>(context: context, builder: (_) => const _DialogoEliminaAccount());
    if (conferma != true || !mounted) return;
    final servizi = Servizi.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context, rootNavigator: true);
    const attesa = 'cancellazione-in-corso';
    // toglie la finestra d'attesa se c'e' ancora, senza toccare le pagine sotto
    void chiudiAttesa() {
      if (navigatore.mounted) navigatore.popUntil((r) => r.settings.name != attesa);
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      routeSettings: const RouteSettings(name: attesa),
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('Cancellazione in corso…')),
            ],
          ),
        ),
      ),
    );
    try {
      await servizi.blocco?.togli();
      await servizi.sinc.eliminaAccount();
      chiudiAttesa();
      messaggi.showSnackBar(const SnackBar(content: Text('Account cancellato. Ci dispiace vederti andare.')));
    } catch (e) {
      chiudiAttesa();
      messaggi.showSnackBar(SnackBar(content: Text(messaggioErrore(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final servizi = Servizi.of(context);
    final sinc = servizi.sinc;
    return Scaffold(
      appBar: AppBar(title: const Text('Profilo')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: [
          _Account(
            email: sinc.email ?? '',
            onCambiaPassword: () => cambiaPassword(context),
            onEsci: _esci,
            onElimina: _eliminaAccount,
          ),
          // una modifica rifiutata va vista subito, anche se i dettagli stanno in Avanzate
          const _Rifiuto(),
          GruppoImpostazioni(
            titolo: 'Coppia e spazi',
            icona: Icons.group_outlined,
            children: [
              for (final spazio in _spazi)
                Card(
                  child: ListTile(
                    leading: IconaModulo(
                      spazio.condiviso ? Icons.group_outlined : Icons.person_outline,
                      colore: spazio.condiviso ? ColoriApp.of(context).viola : ColoriApp.of(context).blu,
                    ),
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
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hai ricevuto un codice di invito?',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codice,
                              decoration: InputDecoration(
                                labelText: 'Codice di invito',
                                errorText: _erroreCodice,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          OutlinedButton(onPressed: _accetta, child: const Text('Entra')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (servizi.blocco case final blocco?)
            GruppoImpostazioni(
              titolo: 'Sicurezza',
              icona: Icons.lock_outline,
              children: [SezioneBlocco(blocco: blocco)],
            ),
          GruppoImpostazioni(
            titolo: 'Banca e dati',
            icona: Icons.account_balance_outlined,
            children: [
              if (servizi.banca != null)
                Card(
                  child: ListTile(
                    leading: IconaModulo(Icons.account_balance_outlined, colore: ColoriApp.of(context).blu),
                    title: const Text('Collegamento con la banca'),
                    subtitle: const Text('Movimenti automatici dai conti Revolut, in sola lettura'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => apriBanca(context),
                  ),
                ),
              const SezioneBackup(),
            ],
          ),
          if (servizi.promemoria != null || servizi.avvisi != null)
            GruppoImpostazioni(
              titolo: 'Notifiche',
              icona: Icons.notifications_none,
              children: [
                if (servizi.promemoria != null) const _Promemoria(),
                if (servizi.avvisi != null)
                  Card(
                    child: ListTile(
                      leading: IconaModulo(Icons.campaign_outlined, colore: ColoriApp.of(context).pesca),
                      title: const Text('Avvisi'),
                      subtitle: const Text(
                        'Spese grandi, budget, addebiti doppi, riepilogo della domenica, garanzie e altro',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => apriAvvisi(context),
                    ),
                  ),
              ],
            ),
          GruppoImpostazioni(
            titolo: 'App',
            icona: Icons.info_outline,
            children: [
              if (servizi.aspetto case final aspetto?) _SceltaAspetto(aspetto),
              if (servizi.accessibilita case final accessibilita?) _SceltaAccessibilita(accessibilita),
              SezioneVersione(controllo: servizi.aggiornamenti),
              Card(
                child: ListTile(
                  leading: IconaModulo(Icons.menu_book_outlined, colore: ColoriApp.of(context).menta),
                  title: const Text('Come iniziare'),
                  subtitle: const Text('La guida all\'app: spazi, conti, movimenti, pianificazione, coppia'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => apriComeIniziare(context),
                ),
              ),
              RigaSegnalazione(
                leading: IconaModulo(Icons.feedback_outlined, colore: ColoriApp.of(context).pesca),
              ),
              Card(
                child: ListTile(
                  leading: IconaModulo(Icons.tune, colore: ColoriApp.of(context).viola),
                  title: const Text('Avanzate'),
                  subtitle: const Text('Stato della sincronizzazione, registro degli errori, licenze'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => apriAvanzate(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Chiaro, scuro o automatico (come il telefono o il PC).
class _SceltaAspetto extends StatelessWidget {
  const _SceltaAspetto(this.aspetto);
  final Aspetto aspetto;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Row(
        children: [
          IconaModulo(Icons.palette_outlined, colore: ColoriApp.of(context).rosa),
          const SizedBox(width: 16),
          Expanded(child: Text('Aspetto', style: Theme.of(context).textTheme.bodyLarge)),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: aspetto,
            builder: (context, modo, _) => SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_outlined),
                  tooltip: 'Automatico, come il sistema',
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  tooltip: 'Chiaro',
                ),
                ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), tooltip: 'Scuro'),
              ],
              selected: {modo},
              onSelectionChanged: (v) => aspetto.imposta(v.first),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Testo piu' grande e contrasto alto, in aggiunta alle impostazioni del sistema.
class _SceltaAccessibilita extends StatelessWidget {
  const _SceltaAccessibilita(this.accessibilita);
  final Accessibilita accessibilita;

  @override
  Widget build(BuildContext context) => Card(
    child: ValueListenableBuilder<ImpostazioniAccessibilita>(
      valueListenable: accessibilita,
      builder: (context, v, _) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconaModulo(Icons.text_fields, colore: ColoriApp.of(context).menta),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text('Dimensione del testo', style: Theme.of(context).textTheme.bodyLarge),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<DimensioneTesto>(
                  showSelectedIcon: false,
                  // a tutta larghezza: sul telefono le tre voci non ci starebbero accanto al titolo
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    for (final d in DimensioneTesto.values) ButtonSegment(value: d, label: Text(d.nome)),
                  ],
                  selected: {v.testo},
                  onSelectionChanged: (s) => accessibilita.imposta(v.copyWith(testo: s.first)),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary: IconaModulo(Icons.contrast, colore: ColoriApp.of(context).blu),
            title: const Text('Contrasto alto'),
            subtitle: const Text(
              'Testi secondari e bordi più marcati. Si attiva anche quando lo chiede il sistema',
            ),
            value: v.altoContrasto,
            onChanged: (on) => accessibilita.imposta(v.copyWith(altoContrasto: on)),
          ),
        ],
      ),
    ),
  );
}

/// Margini delle pagine di impostazioni: colonna centrale stretta sugli schermi larghi.
EdgeInsets paddingImpostazioni(BuildContext context) {
  final larghezza = MediaQuery.sizeOf(context).width;
  final lato = larghezza > 840 ? ((larghezza - 760) / 2).clamp(16.0, double.infinity) : 16.0;
  return EdgeInsets.fromLTRB(lato, 8, lato, 24);
}

/// Icona e frase per lo stato della sincronizzazione.
(IconData, String) descriviSincronizzazione(SyncStatus stato, {bool breve = false}) => switch (stato) {
  _ when !Configurazione.sincronizzazioneConfigurata => (
    Icons.cloud_upload_outlined,
    breve ? 'Solo invio al server' : 'Solo invio al server (PowerSync non ancora configurato)',
  ),
  SyncStatus(anyError: final e?) when erroreDiRete(e) => (
    Icons.cloud_off_outlined,
    breve ? 'Senza connessione' : 'Senza connessione: le modifiche partono appena torna la rete',
  ),
  SyncStatus(anyError: != null) => (
    Icons.sync_problem,
    breve ? 'Problema di sincronizzazione' : 'Problema di sincronizzazione, nuovo tentativo in corso',
  ),
  SyncStatus(uploading: true) || SyncStatus(downloading: true) => (Icons.sync, 'Sincronizzazione in corso'),
  SyncStatus(connected: true) => (Icons.cloud_done_outlined, 'Sincronizzato in tempo reale'),
  SyncStatus(connecting: true) => (Icons.cloud_sync_outlined, 'Collegamento in corso'),
  _ => (
    Icons.cloud_off_outlined,
    breve ? 'Non collegato' : 'Non collegato: le modifiche partono appena torna la rete',
  ),
};
