import 'package:material_ui/material_ui.dart';

/// Lo stato vuoto unico dell'app: un'icona, una frase e, se serve, un bottone
/// per cominciare. Uguale negli elenchi vuoti, nelle pagine senza dati e nei
/// grafici senza niente da mostrare ([compatto]).
class StatoVuoto extends StatelessWidget {
  const StatoVuoto({
    super.key,
    required this.icona,
    required this.testo,
    this.spiegazione,
    this.azione,
    this.onAzione,
    this.compatto = false,
  });
  final IconData icona;

  /// La frase: cosa manca, in poche parole.
  final String testo;

  /// Una riga piu' piccola sotto, se serve dire da dove si comincia.
  final String? spiegazione;

  /// Il bottone per cominciare (solo se c'e' anche [onAzione]).
  final String? azione;
  final VoidCallback? onAzione;

  /// Dentro un riquadro o al posto di un grafico: piu' piccolo e senza margini grandi.
  final bool compatto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final schema = tema.colorScheme;
    final scuro = tema.brightness == Brightness.dark;
    final lato = compatto ? 40.0 : 56.0;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: compatto ? 16 : 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: lato,
                  height: lato,
                  decoration: BoxDecoration(
                    color: schema.primary.withValues(alpha: scuro ? 0.18 : 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icona, color: schema.primary, size: lato * 0.5),
                ),
              ),
              SizedBox(height: compatto ? 8 : 12),
              Text(
                testo,
                textAlign: TextAlign.center,
                style: compatto ? tema.textTheme.bodyLarge : tema.textTheme.titleMedium,
              ),
              if (spiegazione != null) ...[
                const SizedBox(height: 6),
                Text(
                  spiegazione!,
                  textAlign: TextAlign.center,
                  style: tema.textTheme.bodyMedium?.copyWith(color: schema.onSurfaceVariant),
                ),
              ],
              if (azione != null && onAzione != null) ...[
                SizedBox(height: compatto ? 12 : 16),
                FilledButton.tonal(onPressed: onAzione, child: Text(azione!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
