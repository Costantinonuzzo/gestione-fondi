import 'package:material_ui/material_ui.dart';

class InArrivo extends StatelessWidget {
  const InArrivo({super.key, required this.titolo, required this.descrizione});
  final String titolo;
  final String descrizione;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(titolo, style: testo.headlineSmall),
            const SizedBox(height: 8),
            Text(descrizione, textAlign: TextAlign.center, style: testo.bodyMedium),
            const SizedBox(height: 8),
            Text('In arrivo nella Fase 1', style: testo.labelMedium),
          ],
        ),
      ),
    );
  }
}
