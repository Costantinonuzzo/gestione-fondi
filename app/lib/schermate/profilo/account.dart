// Profilo: intestazione, pagina Account (password, uscita, eliminazione).
part of '../profilo.dart';

/// Intestazione del profilo: iniziale, email e stato in breve. Un tocco apre
/// la pagina Account (password, uscita, eliminazione).
class _Account extends StatelessWidget {
  const _Account({required this.email});
  final String email;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final iniziale = email.isEmpty ? '?' : email[0].toUpperCase();
    final forma = BorderRadius.circular(24);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        borderRadius: forma,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colori.gradiente,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: forma,
          onTap: () => apriAccount(context),
          child: Semantics(
            button: true,
            hint: 'Apre la pagina Account: password, uscita, eliminazione',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
              child: Row(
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
                  Icon(Icons.chevron_right, color: colori.testoSuGradiente),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> apriAccount(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaAccount()));

/// La pagina Account: email, cambio password, uscita e, in fondo e in rosso,
/// l'eliminazione dell'account.
class PaginaAccount extends StatelessWidget {
  const PaginaAccount({super.key});

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final email = Servizi.of(context).sinc.email ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: [
          GruppoImpostazioni(
            titolo: 'Accesso',
            icona: Icons.key_outlined,
            children: [
              Card(
                child: ListTile(
                  leading: IconaModulo(Icons.alternate_email),
                  title: Text(email.isEmpty ? 'Email non disponibile' : email),
                  subtitle: const Text('L\'email con cui entri nell\'app'),
                ),
              ),
              Card(
                child: ListTile(
                  leading: IconaModulo(Icons.password),
                  title: const Text('Cambia password'),
                  subtitle: const Text('Ti mandiamo un codice all\'email'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => cambiaPassword(context),
                ),
              ),
              Card(
                child: ListTile(
                  leading: IconaModulo(Icons.logout),
                  title: const Text('Esci'),
                  subtitle: const Text('Da questo dispositivo: i dati restano sul server'),
                  onTap: () => _esci(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          // in fondo, staccata e in rosso: non si tocca per sbaglio
          Card(
            child: ListTile(
              leading: IconaModulo(Icons.delete_forever_outlined, colore: schema.error),
              title: Text('Elimina account', style: TextStyle(color: schema.error)),
              subtitle: const Text('Cancella per sempre l\'account e i dati dei tuoi spazi'),
              onTap: () => _eliminaAccount(context),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

Future<void> _esci(BuildContext context) async {
  final servizi = Servizi.of(context);
  final navigatore = Navigator.of(context);
  final inAttesa = await servizi.sinc.modificheInAttesa();
  if (!context.mounted) return;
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
  if (conferma != true || !context.mounted) return;
  // l'accesso prende il posto dell'app: le pagine aperte sopra si chiudono
  navigatore.popUntil((r) => r.isFirst);
  // i dati del dispositivo vengono cancellati: anche il blocco
  await servizi.blocco?.togli();
  await servizi.sinc.esci();
}

/// Cancellazione dell'account: spiega cosa sparisce, chiede di scrivere
/// ELIMINA, poi chiama il server e svuota il dispositivo.
Future<void> _eliminaAccount(BuildContext context) async {
  final conferma = await showDialog<bool>(context: context, builder: (_) => const _DialogoEliminaAccount());
  if (conferma != true || !context.mounted) return;
  final servizi = Servizi.of(context);
  final messaggi = ScaffoldMessenger.of(context);
  final navigatore = Navigator.of(context, rootNavigator: true);
  const attesa = 'cancellazione-in-corso';
  // toglie la finestra d'attesa se c'e' ancora, senza toccare le pagine sotto
  void chiudiAttesa() {
    if (navigatore.mounted) navigatore.popUntil((r) => r.settings.name != attesa);
  }

  unawaited(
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
    ),
  );
  try {
    await servizi.blocco?.togli();
    await servizi.sinc.eliminaAccount();
    chiudiAttesa();
    // l'accesso prende il posto dell'app: anche la pagina Account si chiude
    if (navigatore.mounted) navigatore.popUntil((r) => r.isFirst);
    messaggi.showSnackBar(const SnackBar(content: Text('Account cancellato. Ci dispiace vederti andare.')));
  } catch (e) {
    chiudiAttesa();
    messaggi.showSnackBar(SnackBar(content: Text(messaggioErrore(e))));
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
