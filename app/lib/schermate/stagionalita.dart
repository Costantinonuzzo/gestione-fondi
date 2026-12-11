import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/servizi.dart';

/// Com'e' fatto l'anno: uscite medie per mese dell'anno, mesi cari e leggeri
/// con le categorie che li spiegano. Segue la sezione scelta.
class CardStagionalita extends StatefulWidget {
  const CardStagionalita({super.key, required this.anno});

  /// Anno su cui disegnare i dodici mesi (solo per le etichette).
  final int anno;

  @override
  State<CardStagionalita> createState() => _CardStagionalitaState();
}

class _CardStagionalitaState extends State<CardStagionalita> {
  Stream<Stagionalita?>? _dati;
  Future<Map<String, String>>? _nomi;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _dati ??= archivio.stagionalita.osserva();
    _nomi ??= archivio.stagionalita.nomiCategorie();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return StreamBuilder<Stagionalita?>(
      stream: _dati,
      builder: (context, s) {
        if (s.connectionState == ConnectionState.waiting && !s.hasData) return const SizedBox.shrink();
        final st = s.data;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text('Com\'è fatto il tuo anno', style: testo.titleMedium)),
                const SizedBox(height: 4),
                if (st == null)
                  Text(
                    'Servono almeno 12 mesi interi di movimenti per vedere in quali mesi dell\'anno spendi di più.',
                    style: testo.bodyMedium,
                  )
                else ...[
                  Text(
                    'Uscite medie per mese dell\'anno, su ${st.mesiOsservati} mesi: un mese normale costa '
                    '${euro(st.mediaMensileCent)}.',
                    style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  ColonneMensili(
                    altezza: 180,
                    serieUnica: 'Uscite medie',
                    punti: [
                      for (var m = 1; m <= 12; m++)
                        PuntoMese(DateTime(widget.anno, m), 0, st.perMese(m).mediaCent),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FutureBuilder<Map<String, String>>(
                    future: _nomi,
                    builder: (context, n) => _Mesi(st, nomi: n.data ?? const {}),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Mesi extends StatelessWidget {
  const _Mesi(this.st, {required this.nomi});
  final Stagionalita st;
  final Map<String, String> nomi;

  /// ", soprattutto Casa, Regali" con i nomi di categoria che si conoscono; niente se nessuno
  /// (prima che i nomi arrivino, o se le categorie sono state cancellate).
  String _soprattutto(MeseTipo m) {
    final n = [for (final c in m.categorie) ?nomi[c.id]];
    return n.isEmpty ? '' : ', soprattutto ${n.join(', ')}';
  }

  String _maiuscola(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final cari = st.cari;
    final leggeri = st.leggeri;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cari.isEmpty && leggeri.isEmpty)
          Text('Le tue spese sono abbastanza uguali tutto l\'anno.', style: testo.bodyMedium),
        for (final m in cari)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.trending_up, size: 20, color: schema.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${_maiuscola(m.nome)}: +${euro(m.extraCent)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text:
                              ' rispetto a un mese normale'
                              '${_soprattutto(m)}',
                        ),
                      ],
                    ),
                    style: testo.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        if (leggeri.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.trending_down, size: 20, color: schema.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mesi più leggeri: ${[for (final m in leggeri) '${m.nome} (${euro(m.extraCent)})'].join(', ')}. '
                    'Il momento buono per mettere da parte di più.',
                    style: testo.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        if (!st.affidabile)
          Text(
            'Ogni mese è stato visto una volta sola: la foto si farà più precisa col secondo anno.',
            style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
          ),
      ],
    );
  }
}
