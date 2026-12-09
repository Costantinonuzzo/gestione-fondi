import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/blocco.dart';
import '../dati/servizi.dart';

/// Copre l'app con la schermata del PIN quando il blocco e' attivo.
/// Va in MaterialApp.builder, sopra le pagine e le finestre aperte.
class CopriBlocco extends StatefulWidget {
  const CopriBlocco({super.key, required this.child});
  final Widget child;

  @override
  State<CopriBlocco> createState() => _CopriBloccoState();
}

class _CopriBloccoState extends State<CopriBlocco> {
  AppLifecycleListener? _vita;
  GestoreBlocco? _blocco;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final blocco = Servizi.maybeOf(context)?.blocco;
    if (blocco == _blocco) return;
    _blocco = blocco;
    _vita?.dispose();
    _vita = blocco == null ? null : AppLifecycleListener(onHide: blocco.fuori, onShow: blocco.dentro);
  }

  @override
  void dispose() {
    _vita?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blocco = _blocco;
    if (blocco == null) return widget.child;
    return ListenableBuilder(
      listenable: blocco,
      builder: (context, _) {
        final coperto = !blocco.caricato || blocco.bloccato;
        return Stack(
          children: [
            Offstage(
              offstage: coperto,
              child: ExcludeSemantics(excluding: coperto, child: widget.child),
            ),
            if (!blocco.caricato)
              Positioned.fill(child: ColoredBox(color: Theme.of(context).colorScheme.surface))
            else if (blocco.bloccato)
              Positioned.fill(
                // un Navigator proprio: la schermata puo' aprire finestre anche sopra l'app
                child: HeroControllerScope.none(
                  child: Navigator(
                    onGenerateRoute: (_) =>
                        MaterialPageRoute<void>(builder: (_) => SchermataBlocco(blocco: blocco)),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class SchermataBlocco extends StatefulWidget {
  const SchermataBlocco({super.key, required this.blocco});
  final GestoreBlocco blocco;

  @override
  State<SchermataBlocco> createState() => _SchermataBloccoState();
}

class _SchermataBloccoState extends State<SchermataBlocco> {
  final _pin = TextEditingController();
  final _fuoco = FocusNode();
  String? _errore;
  Timer? _conto;

  GestoreBlocco get _b => widget.blocco;
  bool get _conBiometria => _b.impostazioni.biometria && _b.biometria != null;

  @override
  void initState() {
    super.initState();
    if (_conBiometria) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _conImpronta());
    }
  }

  Future<void> _conImpronta() async {
    await _b.sbloccaConBiometria();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _conto?.cancel();
    _pin.dispose();
    _fuoco.dispose();
    super.dispose();
  }

  void _prova() {
    if (_pin.text.isEmpty) return;
    if (_b.sbloccaConPin(_pin.text)) return;
    _pin.clear();
    setState(() => _errore = _b.attesa > 0 ? null : 'PIN sbagliato');
    if (_b.attesa > 0) {
      _conto?.cancel();
      _conto = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() {});
        if (_b.attesa == 0) t.cancel();
      });
    }
    _fuoco.requestFocus();
  }

  Future<void> _dimenticato() async {
    final servizi = Servizi.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hai dimenticato il PIN?'),
        content: const SizedBox(
          width: 420,
          child: Text(
            'Puoi uscire dall\'account: il blocco viene tolto e i dati su questo dispositivo '
            'cancellati. Poi accedi di nuovo con email e password e i dati tornano dal server. '
            'Le modifiche fatte senza connessione e non ancora inviate andrebbero perse.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Esci dall\'account'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _b.togli();
    await servizi.sinc.esci();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final attesa = _b.attesa;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                Text('Gestione Fondi', style: testo.headlineSmall),
                const SizedBox(height: 4),
                const Text('Inserisci il PIN per continuare'),
                const SizedBox(height: 24),
                TextField(
                  key: const Key('pin_sblocco'),
                  controller: _pin,
                  focusNode: _fuoco,
                  // con l'impronta la tastiera non serve subito
                  autofocus: !_conBiometria,
                  obscureText: true,
                  enabled: attesa == 0,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: testo.headlineSmall?.copyWith(letterSpacing: 8),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    counterText: '',
                    errorText: attesa > 0 ? 'Troppi tentativi: riprova tra $attesa secondi' : _errore,
                  ),
                  onSubmitted: (_) => _prova(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: attesa == 0 ? _prova : null, child: const Text('Sblocca')),
                ),
                if (_conBiometria) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _conImpronta,
                      icon: const Icon(Icons.fingerprint),
                      label: Text('Usa ${_b.biometria!.nome}'),
                    ),
                  ),
                  if (_b.problemaBiometria case final problema?) ...[
                    const SizedBox(height: 8),
                    Text(problema, textAlign: TextAlign.center, style: testo.bodySmall),
                  ],
                ],
                const SizedBox(height: 16),
                TextButton(onPressed: _dimenticato, child: const Text('Hai dimenticato il PIN?')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chiede un PIN nuovo due volte (e quello attuale, se [conAttuale]).
/// Restituisce il PIN nuovo, o null se annullato.
Future<String?> chiediNuovoPin(BuildContext context, GestoreBlocco blocco, {bool conAttuale = false}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NuovoPin(blocco: blocco, conAttuale: conAttuale),
  );
}

class _NuovoPin extends StatefulWidget {
  const _NuovoPin({required this.blocco, required this.conAttuale});
  final GestoreBlocco blocco;
  final bool conAttuale;

  @override
  State<_NuovoPin> createState() => _NuovoPinState();
}

class _NuovoPinState extends State<_NuovoPin> {
  final _attuale = TextEditingController();
  final _nuovo = TextEditingController();
  final _ripeti = TextEditingController();
  String? _erroreAttuale, _erroreNuovo, _erroreRipeti;

  @override
  void dispose() {
    _attuale.dispose();
    _nuovo.dispose();
    _ripeti.dispose();
    super.dispose();
  }

  void _conferma() {
    setState(() {
      _erroreAttuale = widget.conAttuale && !widget.blocco.verificaPin(_attuale.text)
          ? 'PIN sbagliato'
          : null;
      _erroreNuovo = pinValido(_nuovo.text) ? null : 'Da 4 a 8 cifre';
      _erroreRipeti = _ripeti.text == _nuovo.text ? null : 'I due PIN non coincidono';
    });
    if (_erroreAttuale == null && _erroreNuovo == null && _erroreRipeti == null) {
      Navigator.pop(context, _nuovo.text);
    }
  }

  Widget _campo(String etichetta, TextEditingController c, String? errore, {Key? key, bool fuoco = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: key,
          controller: c,
          autofocus: fuoco,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: etichetta, errorText: errore, counterText: ''),
          onSubmitted: (_) => _conferma(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.conAttuale ? 'Cambia il PIN' : 'Scegli un PIN'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.conAttuale)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Da 4 a 8 cifre. Vale solo su questo dispositivo: sugli altri lo imposti a parte.',
                ),
              ),
            if (widget.conAttuale)
              _campo('PIN attuale', _attuale, _erroreAttuale, key: const Key('pin_attuale'), fuoco: true),
            _campo('Nuovo PIN', _nuovo, _erroreNuovo, key: const Key('pin_nuovo'), fuoco: !widget.conAttuale),
            _campo('Ripeti il PIN', _ripeti, _erroreRipeti, key: const Key('pin_ripeti')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _conferma, child: const Text('Salva')),
      ],
    );
  }
}

/// Chiede il PIN attuale; true se e' giusto.
Future<bool> confermaPin(BuildContext context, GestoreBlocco blocco, String titolo) async {
  final c = TextEditingController();
  String? errore;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) {
        void prova() {
          if (blocco.verificaPin(c.text)) {
            Navigator.pop(context, true);
          } else {
            aggiorna(() => errore = 'PIN sbagliato');
          }
        }

        return AlertDialog(
          title: Text(titolo),
          content: SizedBox(
            width: 360,
            child: TextField(
              key: const Key('pin_conferma'),
              controller: c,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: 'PIN attuale', errorText: errore, counterText: ''),
              onSubmitted: (_) => prova(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
            FilledButton(onPressed: prova, child: const Text('Conferma')),
          ],
        );
      },
    ),
  );
  return ok == true;
}

/// Impostazioni del blocco nel Profilo.
class SezioneBlocco extends StatefulWidget {
  const SezioneBlocco({super.key, required this.blocco});
  final GestoreBlocco blocco;

  @override
  State<SezioneBlocco> createState() => _SezioneBloccoState();
}

class _SezioneBloccoState extends State<SezioneBlocco> {
  late final Future<bool> _biometria = widget.blocco.biometria?.disponibile() ?? Future.value(false);

  static const _tempi = {0: 'Subito', 1: 'Dopo 1 minuto', 5: 'Dopo 5 minuti', 15: 'Dopo 15 minuti'};

  Future<void> _attiva(bool on) async {
    final b = widget.blocco;
    final messaggi = ScaffoldMessenger.of(context);
    if (on) {
      final pin = await chiediNuovoPin(context, b);
      if (pin == null) return;
      await b.impostaPin(pin);
      messaggi.showSnackBar(
        const SnackBar(content: Text('Blocco attivo: all\'apertura l\'app chiede il PIN.')),
      );
      // subito anche l'impronta, se il dispositivo ce l'ha: il PIN resta di riserva
      if (!mounted || !await _biometria || b.impostazioni.biometria || !mounted) return;
      final nome = b.biometria!.nome;
      final si = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.fingerprint),
          title: Text('Sbloccare anche con $nome?'),
          content: const SizedBox(
            width: 420,
            child: Text(
              'Così non devi scrivere il PIN ogni volta. Il PIN resta per quando l\'impronta '
              'o il volto non funzionano.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Non ora')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sì, attiva')),
          ],
        ),
      );
      if (si == true) await _biometrica(true);
    } else {
      if (!await confermaPin(context, b, 'Togliere il blocco?')) return;
      await b.togli();
    }
  }

  Future<void> _cambia() async {
    final b = widget.blocco;
    final messaggi = ScaffoldMessenger.of(context);
    final pin = await chiediNuovoPin(context, b, conAttuale: true);
    if (pin == null) return;
    await b.impostaPin(pin);
    messaggi.showSnackBar(const SnackBar(content: Text('PIN cambiato.')));
  }

  Future<void> _biometrica(bool on) async {
    final b = widget.blocco;
    final messaggi = ScaffoldMessenger.of(context);
    if (on) {
      final nome = b.biometria!.nome;
      final esito = await b.biometria!.verifica('Conferma per sbloccare l\'app con $nome');
      if (esito != EsitoBiometria.riuscita) {
        if (esito.messaggio(nome) case final m?) messaggi.showSnackBar(SnackBar(content: Text(m)));
        return;
      }
    }
    await b.impostaBiometria(on);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.blocco;
    return ListenableBuilder(
      listenable: b,
      builder: (context, _) {
        final i = b.impostazioni;
        return Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline),
                title: const Text('Chiedi il PIN all\'apertura'),
                subtitle: const Text('Su questo dispositivo, anche quando torni all\'app dopo un po\''),
                value: i.attivo,
                onChanged: _attiva,
              ),
              if (i.attivo) ...[
                FutureBuilder<bool>(
                  future: _biometria,
                  builder: (context, s) => s.data == true
                      ? SwitchListTile(
                          secondary: const Icon(Icons.fingerprint),
                          title: Text('Sblocca con ${b.biometria!.nome}'),
                          value: i.biometria,
                          onChanged: _biometrica,
                        )
                      : const SizedBox.shrink(),
                ),
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Blocca quando esci dall\'app'),
                  trailing: DropdownButton<int>(
                    value: _tempi.containsKey(i.minuti) ? i.minuti : 1,
                    items: [
                      for (final e in _tempi.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => v == null ? null : b.impostaMinuti(v),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.password),
                  title: const Text('Cambia il PIN'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _cambia,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
