import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/moduli.dart';
import '../dati/cruscotto.dart';
import '../dati/servizi.dart';

Future<void> apriPersonalizzaCruscotto(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const PersonalizzaCruscotto()));

/// Quali moduli vedere nel Cruscotto e in che ordine. La scelta resta su
/// questo dispositivo: sul telefono e sul PC il Cruscotto puo' essere diverso.
class PersonalizzaCruscotto extends StatefulWidget {
  const PersonalizzaCruscotto({super.key});

  @override
  State<PersonalizzaCruscotto> createState() => _PersonalizzaCruscottoState();
}

class _PersonalizzaCruscottoState extends State<PersonalizzaCruscotto> with Ascolti {
  DisposizioneCruscotto? _d;

  ArchivioCruscotto get _archivio => Servizi.of(context).archivio.cruscotto;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('disposizione', _archivio.disposizione, (d) => _d = d);
  }

  /// Si vede subito; il salvataggio arriva un attimo dopo.
  Future<void> _salva(DisposizioneCruscotto d) async {
    setState(() => _d = d);
    await _archivio.salvaDisposizione(d);
  }

  Future<void> _ripristina() async {
    final messaggi = ScaffoldMessenger.of(context);
    setState(() => _d = DisposizioneCruscotto.predefinita);
    await _archivio.ripristina();
    messaggi
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Cruscotto e strumenti preferiti come all\'inizio')));
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        // a sinistra e corto: al centro, accanto a "Ripristina", veniva tagliato
        centerTitle: false,
        title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Personalizza')),
        actions: [
          TextButton(onPressed: d == null ? null : _ripristina, child: const Text('Ripristina')),
          const SizedBox(width: 8),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Larghezza(
              massima: 720,
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                buildDefaultDragHandles: false,
                header: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                  child: Text(
                    'Accendi i moduli che vuoi vedere e spostali trascinando la maniglia a sinistra. '
                    'La scelta vale solo su questo dispositivo.',
                    style: testo.bodyMedium?.copyWith(color: schema.onSurfaceVariant),
                  ),
                ),
                itemCount: d.ordine.length,
                onReorderItem: (da, a) => _salva(d.sposta(da, a)),
                itemBuilder: (context, i) {
                  final m = d.ordine[i];
                  final acceso = !d.nascosti.contains(m);
                  return Card(
                    key: ValueKey(m),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: SwitchListTile(
                      contentPadding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                      secondary: ReorderableDragStartListener(
                        index: i,
                        child: Tooltip(
                          message: 'Trascina per spostare ${m.nome}',
                          child: const SizedBox(
                            width: 48,
                            height: 48,
                            child: Icon(Icons.drag_indicator_rounded),
                          ),
                        ),
                      ),
                      title: Text(m.nome),
                      subtitle: Text(m.spiegazione),
                      value: acceso,
                      onChanged: (v) => _salva(d.mostra(m, v)),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
