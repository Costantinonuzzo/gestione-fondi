import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../dati/servizi.dart';

class Accesso extends StatefulWidget {
  const Accesso({super.key});

  @override
  State<Accesso> createState() => _AccessoState();
}

class _AccessoState extends State<Accesso> {
  final _modulo = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nome = TextEditingController();
  bool _registrazione = false;
  bool _attesa = false;
  String? _errore;
  String? _avviso;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _nome.dispose();
    super.dispose();
  }

  Future<void> _invia() async {
    if (!_modulo.currentState!.validate()) return;
    final sinc = Servizi.of(context).sinc;
    setState(() {
      _attesa = true;
      _errore = null;
      _avviso = null;
    });
    try {
      if (_registrazione) {
        final daConfermare = await sinc.registrati(_email.text, _password.text, _nome.text);
        if (daConfermare) {
          _avviso = 'Ti abbiamo inviato un\'email: apri il link di conferma, poi accedi.';
          _registrazione = false;
        }
      } else {
        await sinc.accedi(_email.text, _password.text);
      }
    } on AuthException catch (e) {
      _errore = _traduci(e.message);
    } catch (e) {
      _errore = 'Connessione non riuscita. Controlla la rete e riprova.';
    } finally {
      if (mounted) setState(() => _attesa = false);
    }
  }

  String _traduci(String messaggio) {
    final m = messaggio.toLowerCase();
    if (m.contains('invalid login')) return 'Email o password non corretti.';
    if (m.contains('email not confirmed')) return 'Conferma prima l\'email dal link che ti abbiamo inviato.';
    if (m.contains('already registered')) return 'Esiste gia\' un account con questa email: accedi.';
    if (m.contains('password')) return 'La password deve avere almeno 8 caratteri.';
    return messaggio;
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _modulo,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 56,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text('Gestione Fondi', textAlign: TextAlign.center, style: testo.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    _registrazione ? 'Crea il tuo account' : 'Accedi per continuare',
                    textAlign: TextAlign.center,
                    style: testo.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  if (_registrazione) ...[
                    TextFormField(
                      controller: _nome,
                      decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
                      textInputAction: TextInputAction.next,
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Inserisci il tuo nome' : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _email,
                    decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v ?? '').contains('@') ? null : 'Email non valida',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _invia(),
                    validator: (v) => (v ?? '').length < 8 ? 'Almeno 8 caratteri' : null,
                  ),
                  const SizedBox(height: 16),
                  if (_errore != null)
                    Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  if (_avviso != null) Text(_avviso!),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _attesa ? null : _invia,
                    child: Text(_attesa ? 'Attendi...' : (_registrazione ? 'Crea account' : 'Accedi')),
                  ),
                  if (!_registrazione)
                    TextButton(
                      onPressed: _attesa ? null : () => recuperaPassword(context, email: _email.text),
                      child: const Text('Password dimenticata?'),
                    ),
                  TextButton(
                    onPressed: _attesa
                        ? null
                        : () => setState(() {
                            _registrazione = !_registrazione;
                            _errore = null;
                          }),
                    child: Text(
                      _registrazione ? 'Hai gia\' un account? Accedi' : 'Non hai un account? Registrati',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Password dimenticata: codice per email, poi la password nuova. Col codice
/// giusto si entra anche nell'app.
Future<void> recuperaPassword(BuildContext context, {String email = ''}) => showDialog<void>(
  context: context,
  builder: (_) => _Recupero(email: email),
);

/// Cambia la password di chi e' gia' dentro.
Future<void> cambiaPassword(BuildContext context) async {
  final sinc = Servizi.of(context).sinc;
  final messaggi = ScaffoldMessenger.of(context);
  final nuova = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: const Text('Cambia password'),
        content: TextField(
          controller: nuova,
          autofocus: true,
          obscureText: true,
          onChanged: (_) => aggiorna(() {}),
          decoration: const InputDecoration(labelText: 'Nuova password', helperText: 'Almeno 8 caratteri'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: nuova.text.length < 8 ? null : () => Navigator.pop(context, true),
            child: const Text('Cambia'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await sinc.cambiaPassword(nuova.text);
    messaggi.showSnackBar(const SnackBar(content: Text('Password cambiata')));
  } on AuthException catch (e) {
    messaggi.showSnackBar(SnackBar(content: Text('Password non cambiata: ${e.message}')));
  } catch (_) {
    messaggi.showSnackBar(const SnackBar(content: Text('Connessione non riuscita. Riprova.')));
  }
}

class _Recupero extends StatefulWidget {
  const _Recupero({required this.email});
  final String email;

  @override
  State<_Recupero> createState() => _RecuperoState();
}

class _RecuperoState extends State<_Recupero> {
  late final _email = TextEditingController(text: widget.email.trim());
  final _codice = TextEditingController();
  final _password = TextEditingController();
  bool _inviato = false;
  bool _attesa = false;
  String? _errore;

  @override
  void dispose() {
    _email.dispose();
    _codice.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _lavora(Future<void> Function() lavoro) async {
    setState(() {
      _attesa = true;
      _errore = null;
    });
    try {
      await lavoro();
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      _errore = m.contains('expired') || m.contains('invalid')
          ? 'Codice sbagliato o scaduto: controlla l\'ultima email o chiedine un altro.'
          : m.contains('rate') || m.contains('seconds')
          ? 'Troppe richieste: aspetta qualche minuto e riprova.'
          : e.message;
    } catch (_) {
      _errore = 'Connessione non riuscita. Controlla la rete e riprova.';
    } finally {
      if (mounted) setState(() => _attesa = false);
    }
  }

  Future<void> _invia() => _lavora(() async {
    if (!_email.text.contains('@')) throw const AuthException('Email non valida');
    await Servizi.of(context).sinc.inviaCodiceRecupero(_email.text);
    _inviato = true;
  });

  Future<void> _cambia() => _lavora(() async {
    if (_password.text.length < 8) throw const AuthException('La password deve avere almeno 8 caratteri.');
    final navigatore = Navigator.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    await Servizi.of(context).sinc.recuperaConCodice(_email.text, _codice.text, _password.text);
    navigatore.pop();
    messaggi.showSnackBar(const SnackBar(content: Text('Password cambiata: sei dentro')));
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Password dimenticata'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _email,
            enabled: !_inviato,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          if (_inviato) ...[
            const SizedBox(height: 12),
            Text(
              'Ti abbiamo mandato un\'email con un codice: scrivilo qui insieme alla password nuova.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _codice,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Codice dall\'email'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Nuova password',
                helperText: 'Almeno 8 caratteri',
              ),
              onSubmitted: (_) => _cambia(),
            ),
          ],
          if (_errore != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      if (_inviato) TextButton(onPressed: _attesa ? null : _invia, child: const Text('Rimanda il codice')),
      FilledButton(
        onPressed: _attesa ? null : (_inviato ? _cambia : _invia),
        child: Text(_inviato ? 'Cambia password' : 'Mandami il codice'),
      ),
    ],
  );
}
