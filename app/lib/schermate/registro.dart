import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/aggiornamenti.dart' show versioneApp;
import '../dati/registro.dart';

Future<void> apriRegistro(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaRegistro()));

String _ora(DateTime d) {
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)} ${due(d.hour)}:${due(d.minute)}';
}

/// Riga del Profilo: apre il registro e dice se ci sono errori recenti.
class RigaRegistro extends StatelessWidget {
  const RigaRegistro({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: Registro.cambiamenti,
    builder: (context, _, _) {
      final recenti = Registro.erroriRecenti();
      return Card(
        child: ListTile(
          leading: Icon(
            recenti > 0 ? Icons.report_outlined : Icons.fact_check_outlined,
            color: recenti > 0 ? Theme.of(context).colorScheme.error : null,
          ),
          title: const Text('Registro degli errori'),
          subtitle: Text(
            recenti == 0
                ? 'Nessun errore negli ultimi 7 giorni'
                : (recenti == 1 ? '1 errore negli ultimi 7 giorni' : '$recenti errori negli ultimi 7 giorni'),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => apriRegistro(context),
        ),
      );
    },
  );
}

/// Elenco degli errori e degli avvisi di questo dispositivo, da copiare e mandare.
class PaginaRegistro extends StatelessWidget {
  const PaginaRegistro({super.key, this.versione = versioneApp});
  final int versione;

  Future<void> _copia(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: Registro.rapporto(versione: versione)));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Registro copiato: incollalo nel messaggio a chi ti aiuta')));
  }

  Future<void> _svuota(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Svuotare il registro?'),
        content: const Text('Le righe di questo dispositivo vengono cancellate. I tuoi dati non cambiano.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Svuota')),
        ],
      ),
    );
    if (ok == true) await Registro.svuota();
  }

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: Registro.cambiamenti,
      builder: (context, _, _) {
        final voci = Registro.voci;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Registro degli errori'),
            actions: [
              if (voci.isNotEmpty)
                IconButton(
                  tooltip: 'Svuota',
                  onPressed: () => _svuota(context),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.icon(
                  onPressed: () => _copia(context),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copia'),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Qui l\'app annota cosa non è andato a buon fine su questo dispositivo. Se qualcosa non '
                'funziona, premi "Copia" e incolla il testo nel messaggio a chi ti aiuta. Prima di mandarlo '
                'puoi rileggerlo: contiene solo messaggi tecnici, non i tuoi movimenti.',
              ),
              const SizedBox(height: 16),
              if (voci.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.check_circle_outline),
                    title: Text('Nessun errore registrato'),
                  ),
                ),
              for (final v in voci)
                Card(
                  child: ExpansionTile(
                    shape: const Border(),
                    leading: Icon(
                      v.grave ? Icons.error_outline : Icons.info_outline,
                      color: v.grave ? schema.error : schema.onSurfaceVariant,
                    ),
                    title: Text(v.messaggio),
                    subtitle: Text('${_ora(v.quando)} · ${v.grave ? 'errore' : 'avviso'}'),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [
                      SelectableText(
                        v.dettagli ?? 'Nessun dettaglio',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
