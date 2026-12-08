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
