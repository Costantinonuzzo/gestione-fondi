import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart';
import '../comune/errori.dart';
import '../comune/formati.dart';
import '../configurazione.dart';
import '../dati/archivio.dart';
import '../dati/servizi.dart';

/// Saldi dei conti e totali del mese. Al primo avvio guida la creazione
/// dello spazio di coppia e dei conti.
class Cruscotto extends StatefulWidget {
  const Cruscotto({super.key});

  @override
  State<Cruscotto> createState() => _CruscottoState();
}

class _CruscottoState extends State<Cruscotto> {
  Stream<List<Spazio>>? _spazi;
  Stream<List<Conto>>? _conti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _spazi ??= archivio.spazi();
    _conti ??= archivio.conti();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cruscotto')),
      body: StreamBuilder<List<Spazio>>(
        stream: _spazi,
        builder: (context, s) => StreamBuilder<List<Conto>>(
          stream: _conti,
          builder: (context, c) {
            if (!s.hasData || !c.hasData) return const Center(child: CircularProgressIndicator());
            return _Contenuto(spazi: s.data!, conti: c.data!);
          },
        ),
      ),
    );
  }
}

class _Contenuto extends StatelessWidget {
  const _Contenuto({required this.spazi, required this.conti});
  final List<Spazio> spazi;
  final List<Conto> conti;

  @override
  Widget build(BuildContext context) {
    final condiviso = spazi.where((s) => s.condiviso).firstOrNull;
    final personale = spazi.where((s) => !s.condiviso).firstOrNull;
    final contiPersonali = conti.where((c) => !c.spazioCondiviso).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!Configurazione.sincronizzazioneConfigurata) const _AvvisoSincronizzazione(),
        if (condiviso == null)
          const _PrimoAvvio()
        else if (personale != null && contiPersonali.isEmpty)
          _ContiPersonali(personale: personale),
        const _RiepilogoMese(),
        const SizedBox(height: 16),
        _ElencoConti(spazi: spazi, conti: conti),
      ],
    );
  }
}

class _AvvisoSincronizzazione extends StatelessWidget {
  const _AvvisoSincronizzazione();

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.tertiaryContainer,
    child: const ListTile(
      leading: Icon(Icons.sync_problem),
      title: Text('Sincronizzazione tra dispositivi non ancora attiva'),
      subtitle: Text(
        'I dati vengono salvati sul server, ma non arrivano ancora '
        'sugli altri dispositivi. Si attiva quando PowerSync è configurato.',
      ),
    ),
  );
}

/// Primo avvio: crea lo spazio di coppia con il conto cointestato,
/// oppure entra in quello creato dall'altra persona con un codice di invito.
class _PrimoAvvio extends StatefulWidget {
  const _PrimoAvvio();

  @override
  State<_PrimoAvvio> createState() => _PrimoAvvioState();
}

class _PrimoAvvioState extends State<_PrimoAvvio> {
  final _spazio = TextEditingController(text: 'Coppia');
  final _conto = TextEditingController(text: 'Revolut cointestato');
  final _codice = TextEditingController();
  bool _occupato = false;
  String? _errore;

  Future<void> _crea() async {
    final archivio = Servizi.of(context).archivio;
    setState(() => _occupato = true);
    final id = await archivio.creaSpazioCondiviso(
      _spazio.text.trim().isEmpty ? 'Coppia' : _spazio.text.trim(),
    );
    await archivio.creaConto(
      spaceId: id,
      nome: _conto.text.trim().isEmpty ? 'Revolut cointestato' : _conto.text.trim(),
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    if (mounted) setState(() => _occupato = false);
  }

  Future<void> _entra() async {
    final sinc = Servizi.of(context).sinc;
    setState(() {
      _occupato = true;
      _errore = null;
    });
    try {
      await sinc.accettaInvito(_codice.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invito accettato: lo spazio di coppia arriva con la sincronizzazione.'),
        ),
      );
    } catch (e) {
      _errore = messaggioErrore(e);
    }
    if (mounted) setState(() => _occupato = false);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Benvenuto! Configuriamo il conto cointestato', style: testo.titleMedium),
            const SizedBox(height: 8),
            const Text('Una sola persona crea lo spazio di coppia e poi invita l\'altra dal Profilo.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _spazio,
                    decoration: const InputDecoration(labelText: 'Nome dello spazio'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _conto,
                    decoration: const InputDecoration(labelText: 'Nome del conto cointestato'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _occupato ? null : _crea,
              icon: const Icon(Icons.group_add_outlined),
              label: const Text('Crea spazio di coppia'),
            ),
            const Divider(height: 32),
            Text('Hai ricevuto un codice di invito?', style: testo.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codice,
                    decoration: InputDecoration(labelText: 'Codice di invito', errorText: _errore),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(onPressed: _occupato ? null : _entra, child: const Text('Entra')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ContiPersonali extends StatelessWidget {
  const _ContiPersonali({required this.personale});
  final Spazio personale;

  Future<void> _crea(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    await archivio.creaConto(
      spaceId: personale.id,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    await archivio.creaConto(
      spaceId: personale.id,
      nome: 'Salvadanaio Revolut',
      tipo: 'salvadanaio',
      istituto: 'Revolut',
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.person_outline),
      title: const Text('Aggiungi il tuo conto personale'),
      subtitle: const Text(
        'Lo stipendio entra sul personale e da lì passa al cointestato: '
        'importando entrambi i trasferimenti diventano giroconti e non contano come spese. '
        'I conti personali li vedi solo tu.',
      ),
      trailing: FilledButton.tonal(onPressed: () => _crea(context), child: const Text('Crea')),
    ),
  );
}

class _RiepilogoMese extends StatefulWidget {
  const _RiepilogoMese();

  @override
  State<_RiepilogoMese> createState() => _RiepilogoMeseState();
}

class _RiepilogoMeseState extends State<_RiepilogoMese> {
  static final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
  DateTime _mese = DateTime(DateTime.now().year, DateTime.now().month);
  Stream<TotaliMese>? _totali;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _totali ??= Servizi.of(context).archivio.totaliMese(_mese);
  }

  void _sposta(int mesi) => setState(() {
    _mese = DateTime(_mese.year, _mese.month + mesi);
    _totali = Servizi.of(context).archivio.totaliMese(_mese);
  });

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final titolo = _formatoMese.format(_mese);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => _sposta(-1),
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Mese precedente',
            ),
            Text(
              '${titolo[0].toUpperCase()}${titolo.substring(1)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            IconButton(
              onPressed: () => _sposta(1),
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Mese successivo',
            ),
          ],
        ),
        StreamBuilder<TotaliMese>(
          stream: _totali,
          builder: (context, s) {
            final t = s.data ?? TotaliMese(0, 0);
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                Riquadro('Entrate', t.entrateCent, schema.primary),
                Riquadro('Uscite', t.usciteCent, schema.error),
                Riquadro('Risparmio', t.risparmioCent, t.risparmioCent >= 0 ? schema.primary : schema.error),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Riquadro con un'etichetta e un importo.
class Riquadro extends StatelessWidget {
  const Riquadro(this.etichetta, this.centesimi, this.colore, {super.key});
  final String etichetta;
  final int centesimi;
  final Color colore;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 180,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etichetta, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(euro(centesimi), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: colore)),
          ],
        ),
      ),
    ),
  );
}

class _ElencoConti extends StatelessWidget {
  const _ElencoConti({required this.spazi, required this.conti});
  final List<Spazio> spazi;
  final List<Conto> conti;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final totale = conti.fold<int>(0, (t, c) => t + c.saldoCent);
    final gruppi = [
      ('Conti condivisi', conti.where((c) => c.spazioCondiviso).toList()),
      ('Conti personali', conti.where((c) => !c.spazioCondiviso).toList()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Conti', style: testo.titleMedium)),
            Text('Totale ${euro(totale)}', style: testo.titleSmall),
          ],
        ),
        for (final (titolo, elenco) in gruppi)
          if (elenco.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(titolo, style: testo.labelLarge),
            ),
            for (final c in elenco)
              Card(
                child: ListTile(
                  leading: Icon(iconaConto(c.tipo)),
                  title: Text(c.nome),
                  subtitle: Text(
                    [tipiConto[c.tipo] ?? c.tipo, if (c.istituto != null) c.istituto!].join(' · '),
                  ),
                  trailing: Text(
                    euro(c.saldoCent),
                    style: testo.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ),
          ],
        const SizedBox(height: 8),
        if (spazi.isNotEmpty)
          TextButton.icon(
            onPressed: () => unawaited(aggiungiConto(context, spazi)),
            icon: const Icon(Icons.add),
            label: const Text('Aggiungi conto'),
          ),
      ],
    );
  }
}
