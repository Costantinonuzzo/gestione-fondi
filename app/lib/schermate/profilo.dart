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

/// Intestazione del profilo: iniziale, email, stato in breve e azioni dell'account.
class _Account extends StatelessWidget {
  const _Account({
    required this.email,
    required this.onCambiaPassword,
    required this.onEsci,
    required this.onElimina,
  });
  final String email;
  final VoidCallback onCambiaPassword;
  final VoidCallback onEsci;
  final VoidCallback onElimina;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final iniziale = email.isEmpty ? '?' : email[0].toUpperCase();
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colori.gradiente,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [schema.primary, schema.secondary]),
                ),
                child: Text(
                  iniziale,
                  style: testo.titleLarge?.copyWith(color: schema.onPrimary, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: testo.titleMedium?.copyWith(color: colori.testoSuGradiente),
                    ),
                    const SizedBox(height: 2),
                    const _StatoBreve(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton(onPressed: onCambiaPassword, child: const Text('Cambia password')),
              TextButton(onPressed: onEsci, child: const Text('Esci')),
              TextButton(onPressed: onElimina, child: const Text('Elimina account')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stato della sincronizzazione in una riga (i dettagli stanno in Avanzate).
class _StatoBreve extends StatelessWidget {
  const _StatoBreve();

  @override
  Widget build(BuildContext context) {
    final db = Servizi.of(context).archivio.db;
    final colore = ColoriApp.of(context).testoSuGradiente.withValues(alpha: 0.8);
    return StreamBuilder<SyncStatus>(
      stream: db.statusStream,
      initialData: db.currentStatus,
      builder: (context, s) {
        final (icona, titolo) = descriviSincronizzazione(s.data!, breve: true);
        return Row(
          children: [
            Icon(icona, size: 16, color: colore),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                titolo,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colore),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Ultima modifica rifiutata dal server, se c'e'.
class _Rifiuto extends StatelessWidget {
  const _Rifiuto();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Servizi.of(context).sinc.ultimoRifiuto,
    builder: (context, rifiuto, _) => rifiuto == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Una modifica è stata rifiutata dal server'),
                subtitle: Text(rifiuto),
              ),
            ),
          ),
  );
}

Future<void> apriAvvisi(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Avvisi')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: const [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
            child: Text(
              'Valgono su questo dispositivo. Le notifiche arrivano quando succede qualcosa '
              'che merita attenzione, senza ripetersi.',
            ),
          ),
          SezioneAvvisi(),
        ],
      ),
    ),
  ),
);

/// Le cose tecniche, lontane dall'uso di tutti i giorni.
Future<void> apriAvanzate(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaAvanzate()));

class PaginaAvanzate extends StatelessWidget {
  const PaginaAvanzate({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avanzate')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: [
          GruppoImpostazioni(
            titolo: 'Sincronizzazione',
            icona: Icons.cloud_outlined,
            children: [const _StatoConAttesa(), const _Rifiuto()],
          ),
          const GruppoImpostazioni(
            titolo: 'Diagnostica',
            icona: Icons.bug_report_outlined,
            children: [RigaRegistro(), RigaSegnalazione()],
          ),
          GruppoImpostazioni(
            titolo: 'Informazioni',
            icona: Icons.info_outline,
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Licenze'),
                  subtitle: const Text('Pacchetti e carattere usati dall\'app'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(context: context, applicationName: 'Gestione Fondi'),
                ),
              ),
            ],
          ),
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
  Future<void> _salvataggio = Future.value();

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
    bool? risparmi,
    bool? meseFinito,
  }) async {
    final servizi = Servizi.of(context);
    final s = _soglie!;
    final nuove = SoglieAvvisi(
      nuoviMovimenti: nuovi ?? s.nuoviMovimenti,
      spesaGrandeCent: grande ?? s.spesaGrandeCent,
      cointestatoCent: cointestato ?? s.cointestatoCent,
      addebitiDoppi: doppi ?? s.addebitiDoppi,
      budget: budget ?? s.budget,
      resocontoCoppia: coppia ?? s.resocontoCoppia,
      riepilogoSettimana: settimana ?? s.riepilogoSettimana,
      amici: amici ?? s.amici,
      garanzie: garanzie ?? s.garanzie,
      risparmi: risparmi ?? s.risparmi,
      riepilogoMese: meseFinito ?? s.riepilogoMese,
    );
    // subito sullo schermo; i salvataggi vanno in fila, cosi' due tocchi
    // ravvicinati non si sovrascrivono a vicenda
    setState(() => _soglie = nuove);
    final salvataggio = _salvataggio.then((_) => servizi.archivio.avvisi.impostaSoglie(nuove));
    _salvataggio = salvataggio.catchError((Object _) {});
    await salvataggio;
    await servizi.avvisi?.canale.chiediPermesso();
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
            secondary: const Icon(Icons.calendar_month_outlined),
            title: const Text('Riepilogo del mese'),
            subtitle: const Text(
              'Il primo del mese: entrate, spese, soldi messi da parte e interessi del mese finito',
            ),
            value: s.riepilogoMese,
            onChanged: (v) => _cambia(meseFinito: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.people_alt_outlined),
            title: const Text('Amici e rimborsi'),
            subtitle: const Text(
              'Il giorno del promemoria chi ti deve ancora qualcosa, i rimborsi in ritardo '
              'e i soldi che sembrano tornati',
            ),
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
          SwitchListTile(
            secondary: const Icon(Icons.savings_outlined),
            title: const Text('Prima i risparmi'),
            subtitle: const Text(
              'Quando arriva lo stipendio: quanto spostare sui risparmi secondo il piano del mese',
            ),
            value: s.risparmi,
            onChanged: (v) => _cambia(risparmi: v),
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

/// Stato della sincronizzazione con le modifiche ancora da inviare.
class _StatoConAttesa extends StatefulWidget {
  const _StatoConAttesa();

  @override
  State<_StatoConAttesa> createState() => _StatoConAttesaState();
}

class _StatoConAttesaState extends State<_StatoConAttesa> {
  Stream<int>? _attesa;

  @override
  Widget build(BuildContext context) {
    final servizi = Servizi.of(context);
    _attesa ??= servizi.sinc.osservaModificheInAttesa();
    final db = servizi.archivio.db;
    return StreamBuilder<SyncStatus>(
      stream: db.statusStream,
      initialData: db.currentStatus,
      builder: (context, s) => StreamBuilder<int>(
        stream: _attesa,
        initialData: 0,
        builder: (context, n) => _StatoSincronizzazione(s.data!, inAttesa: n.data ?? 0),
      ),
    );
  }
}

class _StatoSincronizzazione extends StatelessWidget {
  const _StatoSincronizzazione(this.stato, {this.inAttesa = 0});
  final SyncStatus stato;

  /// Modifiche salvate qui e non ancora arrivate al server.
  final int inAttesa;

  @override
  Widget build(BuildContext context) {
    final (icona, titolo) = descriviSincronizzazione(stato);
    final ultima = stato.lastSyncedAt;
    final righe = [
      if (ultima != null)
        'Ultima sincronizzazione: ${data(ultima)} '
            '${ultima.hour.toString().padLeft(2, '0')}:${ultima.minute.toString().padLeft(2, '0')}',
      if (inAttesa > 0)
        inAttesa == 1 ? '1 modifica in attesa di invio' : '$inAttesa modifiche in attesa di invio',
    ];
    return Card(
      child: ListTile(
        leading: Icon(icona),
        title: Text(titolo),
        subtitle: righe.isEmpty ? null : Text(righe.join('\n')),
      ),
    );
  }
}

/// Cosa succede uscendo: se ci sono modifiche non inviate, lo dice chiaro.
String testoUscita(int inAttesa) {
  if (inAttesa == 0) {
    return 'I dati salvati su questo dispositivo vengono cancellati: sono già tutti sul server '
        'e li ritrovi al prossimo accesso.';
  }
  final quante = inAttesa == 1
      ? 'c\'è 1 modifica non ancora inviata'
      : 'ci sono $inAttesa modifiche non ancora inviate';
  return 'Attenzione: $quante al server, probabilmente perché manca la connessione. '
      'Se esci adesso ${inAttesa == 1 ? 'va persa' : 'vanno perse'}. '
      'Meglio aspettare che la sincronizzazione finisca.';
}

/// Conferma della cancellazione dell'account: cosa sparisce e la parola ELIMINA.
class _DialogoEliminaAccount extends StatefulWidget {
  const _DialogoEliminaAccount();

  @override
  State<_DialogoEliminaAccount> createState() => _DialogoEliminaAccountState();
}

class _DialogoEliminaAccountState extends State<_DialogoEliminaAccount> {
  final _parola = TextEditingController();

  @override
  void dispose() {
    _parola.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final pronta = _parola.text.trim().toUpperCase() == 'ELIMINA';
    return AlertDialog(
      title: const Text('Eliminare l\'account?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vengono cancellati per sempre dal server il tuo account e tutti i dati dei tuoi spazi '
                'personali: conti, movimenti, scadenze, obiettivi, budget, scontrini, garanzie, viaggi, '
                'collegamenti con la banca. Anche i dati su questo dispositivo vengono cancellati.',
                style: testo.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Lo spazio di coppia, se c\'è un\'altra persona, passa a lei e resta con i suoi dati. '
                'Se ci sei solo tu, viene cancellato anche quello.',
                style: testo.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Non si può annullare. Se vuoi tenere una copia, prima esporta un backup da Profilo > Backup.',
                style: testo.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _parola,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Scrivi ELIMINA per confermare'),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: schema.error, foregroundColor: schema.onError),
          onPressed: pronta ? () => Navigator.pop(context, true) : null,
          child: const Text('Elimina per sempre'),
        ),
      ],
    );
  }
}
