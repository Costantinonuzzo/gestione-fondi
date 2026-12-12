import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show tipiConto;
import '../comune/errori.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';
import 'banca.dart' show apriBanca;
import 'come_iniziare.dart';
import 'importa_estratto.dart';
import 'nuovo_movimento.dart';

/// Apre la guida al primo avvio. Quando si chiude (anche saltandola) non si
/// ripropone piu' da sola su questo dispositivo.
Future<void> apriBenvenuto(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const PaginaBenvenuto()));

enum _Modo { solo, coppiaCreo, coppiaCodice }

/// Tipi di conto proposti al primo avvio (i contanti hanno la loro casella).
const _tipiPrimoConto = [
  'corrente',
  'carta_prepagata',
  'wallet',
  'risparmio',
  'salvadanaio',
  'carta_credito',
];

/// Quattro passi: come userai l'app, il primo conto, come arrivano i
/// movimenti, dove trovi le cose.
class PaginaBenvenuto extends StatefulWidget {
  const PaginaBenvenuto({super.key});

  @override
  State<PaginaBenvenuto> createState() => _PaginaBenvenutoState();
}

class _PaginaBenvenutoState extends State<PaginaBenvenuto> {
  static const _passi = 4;
  var _passo = 0;
  var _modo = _Modo.solo;
  final _nomeSpazio = TextEditingController(text: 'Coppia');
  final _codice = TextEditingController();
  final _nomeConto = TextEditingController(text: 'Conto corrente');
  final _banca = TextEditingController();
  var _tipo = 'corrente';
  final _saldo = TextEditingController(text: '0,00');
  var _anchContanti = true;
  final _nomeCointestato = TextEditingController(text: 'Conto cointestato');
  final _saldoCointestato = TextEditingController(text: '0,00');
  var _occupato = false;
  var _contiCreati = false;
  var _invitoAccettato = false;
  String? _errore;
  List<Spazio> _spazi = const [];
  StreamSubscription<List<Spazio>>? _ascolto;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ascolto ??= Servizi.of(context).archivio.spazi().listen((s) {
      if (mounted) setState(() => _spazi = s);
    });
  }

  @override
  void dispose() {
    _ascolto?.cancel();
    for (final c in [_nomeSpazio, _codice, _nomeConto, _banca, _saldo, _nomeCointestato, _saldoCointestato]) {
      c.dispose();
    }
    super.dispose();
  }

  Spazio? get _personale => _spazi.where((s) => !s.condiviso).firstOrNull;
  Spazio? get _condiviso => _spazi.where((s) => s.condiviso).firstOrNull;

  Future<void> _chiudi() async {
    await Servizi.of(context).archivio.segnaGuidaVista();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _avanti() async {
    setState(() => _errore = null);
    switch (_passo) {
      case 0:
        if (_modo == _Modo.coppiaCodice && !_invitoAccettato) {
          if (_codice.text.trim().isEmpty) return setState(() => _errore = 'Scrivi il codice di invito');
          setState(() => _occupato = true);
          try {
            await Servizi.of(context).sinc.accettaInvito(_codice.text.trim());
            _invitoAccettato = true;
          } catch (e) {
            if (mounted) setState(() => _errore = messaggioErrore(e));
            return;
          } finally {
            if (mounted) setState(() => _occupato = false);
          }
        }
      case 1:
        if (!_contiCreati && !await _creaConti()) return;
    }
    if (mounted) setState(() => _passo = (_passo + 1).clamp(0, _passi - 1));
  }

  void _indietro() => setState(() {
    _errore = null;
    _passo = (_passo - 1).clamp(0, _passi - 1);
  });

  /// Crea i conti del passo 2 (e lo spazio di coppia, se lo crea chi usa l'app).
  Future<bool> _creaConti() async {
    final archivio = Servizi.of(context).archivio;
    // appena dopo la registrazione lo spazio personale puo' non essere ancora arrivato
    final personale = _personale ?? (await archivio.spazi().first).where((s) => !s.condiviso).firstOrNull;
    if (personale == null) {
      setState(() => _errore = 'Il tuo spazio personale non è ancora arrivato: aspetta un attimo e riprova.');
      return false;
    }
    final int saldo;
    final int saldoCointestato;
    try {
      saldo = centesimiDaTesto(_saldo.text.trim().isEmpty ? '0' : _saldo.text);
      saldoCointestato = centesimiDaTesto(
        _saldoCointestato.text.trim().isEmpty ? '0' : _saldoCointestato.text,
      );
    } on FormatException {
      setState(() => _errore = 'Saldo non valido: scrivi un numero, es. 1.250,50');
      return false;
    }
    setState(() => _occupato = true);
    try {
      final banca = _banca.text.trim();
      await archivio.creaConto(
        spaceId: personale.id,
        nome: _nomeConto.text.trim().isEmpty ? (tipiConto[_tipo] ?? 'Conto') : _nomeConto.text.trim(),
        tipo: _tipo,
        istituto: banca.isEmpty ? null : banca,
        saldoInizialeCent: saldo,
      );
      if (_anchContanti) {
        await archivio.creaConto(spaceId: personale.id, nome: 'Contanti', tipo: 'contanti');
      }
      if (_modo == _Modo.coppiaCreo) {
        final spazio =
            _condiviso?.id ??
            await archivio.creaSpazioCondiviso(
              _nomeSpazio.text.trim().isEmpty ? 'Coppia' : _nomeSpazio.text.trim(),
            );
        await archivio.creaConto(
          spaceId: spazio,
          nome: _nomeCointestato.text.trim().isEmpty ? 'Conto cointestato' : _nomeCointestato.text.trim(),
          tipo: 'corrente',
          istituto: banca.isEmpty ? null : banca,
          saldoInizialeCent: saldoCointestato,
        );
      }
      _contiCreati = true;
      return true;
    } catch (e) {
      if (mounted) setState(() => _errore = messaggioErrore(e));
      return false;
    } finally {
      if (mounted) setState(() => _occupato = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final ultimo = _passo == _passi - 1;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(Servizi.of(context).archivio.segnaGuidaVista());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Benvenuto'),
          automaticallyImplyLeading: false,
          actions: [
            if (!ultimo) TextButton(onPressed: _occupato ? null : _chiudi, child: const Text('Salta')),
            const SizedBox(width: 8),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: LinearProgressIndicator(value: (_passo + 1) / _passi, minHeight: 4),
          ),
        ),
        body: Larghezza(
          massima: 760,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Text('Passo ${_passo + 1} di $_passi', style: testo.labelLarge),
              const SizedBox(height: 4),
              ...switch (_passo) {
                0 => _passoModo(context),
                1 => _passoConti(context),
                2 => _passoMovimenti(context),
                _ => _passoDove(context),
              },
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 24),
              Row(
                children: [
                  if (_passo > 0)
                    TextButton(onPressed: _occupato ? null : _indietro, child: const Text('Indietro')),
                  const Spacer(),
                  if (ultimo)
                    FilledButton.icon(
                      onPressed: _occupato ? null : _chiudi,
                      icon: const Icon(Icons.check),
                      label: const Text('Inizia'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _occupato ? null : _avanti,
                      icon: _occupato
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.arrow_forward),
                      label: Text(_passo == 2 ? 'Avanti' : 'Avanti'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _passoModo(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return [
      Text('Come userai l\'app?', style: testo.headlineSmall),
      const SizedBox(height: 8),
      Text(
        'Puoi cambiare idea in qualsiasi momento: lo spazio di coppia si crea anche dopo, dal Cruscotto.',
        style: testo.bodyMedium,
      ),
      const SizedBox(height: 12),
      _Scelta(
        titolo: 'Da solo',
        testo: 'I miei conti e le mie spese.',
        icona: Icons.person_outline,
        scelta: _modo == _Modo.solo,
        onTap: () => setState(() => _modo = _Modo.solo),
      ),
      _Scelta(
        titolo: 'In coppia: creo io lo spazio',
        testo: 'Un conto in comune e le spese divise. Poi invito l\'altra persona dal Profilo.',
        icona: Icons.group_add_outlined,
        scelta: _modo == _Modo.coppiaCreo,
        onTap: () => setState(() => _modo = _Modo.coppiaCreo),
        figlio: TextField(
          controller: _nomeSpazio,
          decoration: const InputDecoration(labelText: 'Nome dello spazio di coppia'),
        ),
      ),
      _Scelta(
        titolo: 'In coppia: ho un codice di invito',
        testo: 'L\'altra persona ha già creato lo spazio e mi ha mandato il codice.',
        icona: Icons.vpn_key_outlined,
        scelta: _modo == _Modo.coppiaCodice,
        onTap: () => setState(() => _modo = _Modo.coppiaCodice),
        figlio: TextField(
          controller: _codice,
          enabled: !_invitoAccettato,
          decoration: InputDecoration(
            labelText: 'Codice di invito',
            helperText: _invitoAccettato
                ? 'Invito accettato: lo spazio arriva con la sincronizzazione.'
                : null,
          ),
        ),
      ),
    ];
  }

  List<Widget> _passoConti(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    if (_contiCreati) {
      return [
        Text('Il primo conto', style: testo.headlineSmall),
        const SizedBox(height: 8),
        const Text(
          'Fatto: i conti sono creati. Li puoi cambiare o aggiungerne altri dal Cruscotto, in "Conti".',
        ),
      ];
    }
    return [
      Text('Il primo conto', style: testo.headlineSmall),
      const SizedBox(height: 8),
      Text(
        'Il conto che usi tutti i giorni. Il saldo di oggi è il punto di partenza: da qui in avanti '
        'l\'app lo aggiorna con i movimenti.',
        style: testo.bodyMedium,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _nomeConto,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Nome del conto'),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _banca,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Banca (facoltativa)',
          hintText: 'es. Revolut, Intesa, Poste',
        ),
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: _tipo,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Tipo'),
        items: [for (final t in _tipiPrimoConto) DropdownMenuItem(value: t, child: Text(tipiConto[t] ?? t))],
        onChanged: (v) => setState(() => _tipo = v ?? _tipo),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _saldo,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: const InputDecoration(labelText: 'Saldo di oggi (€)'),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _anchContanti,
        onChanged: (v) => setState(() => _anchContanti = v ?? true),
        title: const Text('Aggiungi anche un conto Contanti'),
        subtitle: const Text('Per i soldi nel portafoglio: prelievi, spese e prestiti a mano.'),
      ),
      if (_modo == _Modo.coppiaCreo) ...[
        const Divider(height: 24),
        Text('Il conto in comune', style: testo.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _nomeCointestato,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nome del conto cointestato'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _saldoCointestato,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: const InputDecoration(labelText: 'Saldo di oggi (€)'),
        ),
      ],
    ];
  }

  List<Widget> _passoMovimenti(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    return [
      Text('Come arrivano i movimenti?', style: testo.headlineSmall),
      const SizedBox(height: 8),
      Text(
        'Puoi farlo ora o dopo, dai Movimenti. I tre modi si possono anche mescolare.',
        style: testo.bodyMedium,
      ),
      const SizedBox(height: 12),
      RigaModulo(
        icona: Icons.upload_file_outlined,
        colore: colori.blu,
        titolo: 'Importa l\'estratto conto',
        sottotitolo:
            'Il modo più veloce per partire con lo storico. Revolut: conto > Estratto conto > Excel o CSV. '
            'Vanno bene anche i file di altre banche.',
        onTap: () =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportaEstratto())),
      ),
      RigaModulo(
        icona: Icons.edit_outlined,
        colore: colori.viola,
        titolo: 'Inseriscili a mano',
        sottotitolo:
            'Spese, entrate e trasferimenti con il bottone "Nuovo", anche dalla foto dello scontrino.',
        onTap: () => apriNuovoMovimento(context),
      ),
      RigaModulo(
        icona: Icons.account_balance_outlined,
        colore: colori.menta,
        titolo: 'Collega la banca',
        sottotitolo:
            'Movimenti automatici in sola lettura. Se per il tuo conto non è ancora abilitato, la pagina '
            'Banca ti guida a usare la tua applicazione Enable Banking (gratuita) o a chiederlo.',
        onTap: () => apriBanca(context),
      ),
      const SizedBox(height: 8),
      Text(
        'Le categorie si assegnano da sole; quelle "da smistare" le confermi tu una volta e l\'app impara.',
        style: testo.bodySmall,
      ),
    ];
  }

  List<Widget> _passoDove(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    return [
      Text('Dove trovi le cose', style: testo.headlineSmall),
      const SizedBox(height: 8),
      Text('Cinque aree, in basso sul telefono e a sinistra sul PC.', style: testo.bodyMedium),
      const SizedBox(height: 12),
      RigaModulo(
        icona: Icons.dashboard_outlined,
        colore: colori.blu,
        titolo: 'Cruscotto',
        sottotitolo: 'Saldo disponibile, quanto puoi spendere oggi, conti, cose da guardare.',
      ),
      RigaModulo(
        icona: Icons.receipt_long_outlined,
        colore: colori.viola,
        titolo: 'Movimenti',
        sottotitolo: 'Tutte le spese e le entrate, l\'import dell\'estratto, la banca, la ricerca.',
      ),
      RigaModulo(
        icona: Icons.event_note_outlined,
        colore: colori.menta,
        titolo: 'Pianifica',
        sottotitolo: 'Scadenze e abbonamenti, budget, obiettivi, soldi da mettere da parte, viaggi.',
      ),
      RigaModulo(
        icona: Icons.insights_outlined,
        colore: colori.accenti[3],
        titolo: 'Analisi',
        sottotitolo: 'Il mese e l\'anno, previsione, salute finanziaria, patrimonio.',
      ),
      RigaModulo(
        icona: Icons.person_outline,
        colore: colori.accenti[4],
        titolo: 'Profilo',
        sottotitolo: 'Inviti per la coppia, avvisi, blocco con PIN, backup, aspetto e accessibilità.',
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => apriComeIniziare(context),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('Leggi la guida completa "Come iniziare"'),
        ),
      ),
      Text('La ritrovi quando vuoi in Profilo > App.', style: testo.bodySmall),
    ];
  }
}

/// Una scelta esclusiva, come un pulsante radio ma con spazio per spiegare.
class _Scelta extends StatelessWidget {
  const _Scelta({
    required this.titolo,
    required this.testo,
    required this.icona,
    required this.scelta,
    required this.onTap,
    this.figlio,
  });
  final String titolo;
  final String testo;
  final IconData icona;
  final bool scelta;
  final VoidCallback onTap;

  /// Campo mostrato sotto quando la scelta e' attiva.
  final Widget? figlio;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scelta ? schema.primary : schema.outlineVariant, width: scelta ? 2 : 1),
      ),
      child: Column(
        children: [
          ListTile(
            selected: scelta,
            onTap: onTap,
            leading: Icon(icona),
            title: Text(titolo),
            subtitle: Text(testo),
            trailing: Icon(scelta ? Icons.radio_button_checked : Icons.radio_button_off),
          ),
          if (scelta && figlio != null)
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: figlio),
        ],
      ),
    );
  }
}
