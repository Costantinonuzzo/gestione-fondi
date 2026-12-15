// Cruscotto: primo avvio, guida di benvenuto e primo conto.
part of '../cruscotto.dart';

/// Conto cointestato, facoltativo: crea lo spazio di coppia, oppure entra in
/// quello creato dall'altra persona con un codice di invito.
class _PrimoAvvio extends StatefulWidget {
  const _PrimoAvvio({required this.dopoIlPersonale});

  /// Il conto personale c'e' gia' (o non serve chiederlo): titolo da passo successivo.
  final bool dopoIlPersonale;

  @override
  State<_PrimoAvvio> createState() => _PrimoAvvioState();
}

class _PrimoAvvioState extends State<_PrimoAvvio> {
  final _spazio = TextEditingController(text: 'Coppia');
  final _conto = TextEditingController(text: 'Conto cointestato');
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
      nome: _conto.text.trim().isEmpty ? 'Conto cointestato' : _conto.text.trim(),
      tipo: 'corrente',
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
            Text(
              widget.dopoIlPersonale
                  ? 'Hai anche un conto cointestato?'
                  : 'Poi, se c\'è, il conto cointestato',
              style: testo.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Facoltativo. Una sola persona crea lo spazio di coppia con il conto cointestato '
              'e poi invita l\'altra dal Profilo. I conti personali restano visibili solo a chi li possiede.',
            ),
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

/// App vuota: la guida in quattro passi, o il conto da solo.
class _Benvenuto extends StatelessWidget {
  const _Benvenuto({required this.personale});
  final Spazio personale;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Benvenuto!', style: testo.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'In quattro passi: come userai l\'app (da solo o in coppia), il primo conto, come arrivano '
              'i movimenti e dove trovi le cose. Ci vogliono due minuti.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => apriBenvenuto(context),
                  icon: const Icon(Icons.play_arrow_outlined),
                  label: const Text('Inizia la guida'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(aggiungiConto(context, [personale])),
                  icon: const Icon(Icons.add),
                  label: const Text('Aggiungi un conto e basta'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ci sono gia' conti (di coppia) ma nessuno personale.
class _ContiPersonali extends StatelessWidget {
  const _ContiPersonali({required this.personale});
  final Spazio personale;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.person_outline),
      title: const Text('Aggiungi il tuo conto personale'),
      subtitle: const Text('Lo vedi solo tu. Poi porti dentro i movimenti dall\'estratto conto o a mano.'),
      trailing: FilledButton(
        onPressed: () => unawaited(aggiungiConto(context, [personale])),
        child: const Text('Aggiungi'),
      ),
    ),
  );
}
