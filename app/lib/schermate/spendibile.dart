import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/servizi.dart';
import 'piano_risparmio.dart';
import 'previsione.dart';

final _giornoMese = DateFormat('d MMMM', 'it_IT');

Future<void> apriSpendibile(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaSpendibile()));

/// Fino a quando vale lo spendibile, in parole.
String finoA(Spendibile s) => s.alProssimoStipendio
    ? 'fino al ${_giornoMese.format(s.fino)}, prima dello stipendio'
    : 'fino a fine mese';

/// Riquadro del cruscotto: quanto si puo' spendere oggi senza toccare
/// scadenze e piano di risparmio.
class RiquadroSpendibile extends StatefulWidget {
  const RiquadroSpendibile({super.key});

  @override
  State<RiquadroSpendibile> createState() => _RiquadroSpendibileState();
}

class _RiquadroSpendibileState extends State<RiquadroSpendibile> {
  Stream<Spendibile?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.spendibile.osserva();
  }

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    return StreamBuilder<Spendibile?>(
      stream: _dati,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null) return const SizedBox.shrink();
        final String titolo;
        final String sottotitolo;
        if (s.inRosso) {
          titolo = s.soloConIlPiano
              ? 'Spendibile: niente, se metti da parte tutto il piano'
              : 'Spendibile: niente, le scadenze superano il saldo';
          sottotitolo = s.soloConIlPiano
              ? 'Scadenze coperte; al piano mancano ${euro(-s.spendibileCent)} in più del saldo.'
              : 'Mancano ${euro(-s.spendibileCent)} per scadenze e piano ${finoA(s)}.';
        } else {
          titolo = 'Puoi spendere ${euro(s.spendibileCent)} ${finoA(s)}';
          final solito = s.rispettoAlSolito;
          sottotitolo =
              '${euro(s.alGiornoCent)} al giorno per ${s.giorni} ${s.giorni == 1 ? 'giorno' : 'giorni'}'
              '${solito == null
                  ? ''
                  : solito >= 1
                  ? ' · di solito ne spendi ${euro(-s.spesaGiornalieraMediaCent!)}'
                  : ' · di solito ne spendi ${euro(-s.spesaGiornalieraMediaCent!)}: serve stringere'}';
        }
        return RigaModulo(
          icona: Icons.shopping_bag_outlined,
          colore: s.inRosso ? schema.error : colori.positivo,
          titolo: titolo,
          sottotitolo: sottotitolo,
          coloreSottotitolo: s.inRosso ? schema.error : null,
          onTap: () => apriSpendibile(context),
        );
      },
    );
  }
}

/// Il conto dello spendibile riga per riga, con le scadenze contate.
class PaginaSpendibile extends StatefulWidget {
  const PaginaSpendibile({super.key});

  @override
  State<PaginaSpendibile> createState() => _PaginaSpendibileState();
}

class _PaginaSpendibileState extends State<PaginaSpendibile> {
  Stream<Spendibile?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.spendibile.osserva();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final cifre = testo.bodyLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Scaffold(
      appBar: AppBar(title: const Text('Quanto posso spendere')),
      body: StreamBuilder<Spendibile?>(
        stream: _dati,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snap.data;
          if (s == null) return const Center(child: Text('Aggiungi un conto per vedere lo spendibile.'));

          Widget riga(String etichetta, int cent, {String? nota, bool segno = true}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(etichetta, style: testo.bodyLarge),
                      if (nota != null) Text(nota, style: testo.bodySmall),
                    ],
                  ),
                ),
                Text('${segno && cent > 0 ? '+' : ''}${euro(cent)}', style: cifre),
              ],
            ),
          );

          final solito = s.rispettoAlSolito;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                s.inRosso ? 'Spendibile ${finoA(s)}' : 'Puoi spendere ${finoA(s)}',
                style: testo.titleMedium,
              ),
              Text(
                euro(s.spendibileCent < 0 ? 0 : s.spendibileCent),
                style: testo.displaySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: s.inRosso ? schema.error : null,
                ),
              ),
              if (!s.inRosso)
                Text(
                  'Cioè ${euro(s.alGiornoCent)} al giorno per ${s.giorni} ${s.giorni == 1 ? 'giorno' : 'giorni'}'
                  '${s.spesaGiornalieraMediaCent == null ? '.' : ', contro i ${euro(-s.spesaGiornalieraMediaCent!)} al giorno che spendi di solito'
                            '${solito != null && solito < 1 ? ': per restare nel piano serve stringere un po\'.' : '.'}'}',
                  style: testo.bodyMedium,
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: schema.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.soloConIlPiano
                              ? 'Le scadenze sono coperte, ma per mettere da parte tutto quello che chiede il piano '
                                    'mancano ${euro(-s.spendibileCent)}: questo mese il piano può aspettare, oppure sposta '
                                    'dei soldi dai risparmi.'
                              : 'Il saldo non copre le scadenze in arrivo: mancano ${euro(-s.spendibileCent)}. '
                                    'Conviene spostare dei soldi prima che arrivino.',
                          style: testo.bodyMedium?.copyWith(color: schema.error),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      riga(
                        'Saldo disponibile',
                        s.saldoCent,
                        segno: false,
                        nota: 'Conti di tutti i giorni, senza deposito e salvadanai',
                      ),
                      riga(
                        'Scadenze da pagare',
                        s.speseFisseCent,
                        nota: s.voci.where((v) => v.importoCent < 0).isEmpty
                            ? 'Nessuna ${finoA(s)}'
                            : '${s.voci.where((v) => v.importoCent < 0).length} ${finoA(s)}',
                      ),
                      if (s.entrateFisseCent > 0) riga('Entrate fisse attese prima', s.entrateFisseCent),
                      riga(
                        'Da mettere da parte',
                        -s.pianoCent,
                        nota: s.pianoCent == 0
                            ? 'Il piano di risparmio del mese è già fatto, o non c\'è ancora'
                            : 'Quanto manca al piano di risparmio del mese',
                      ),
                      const Divider(),
                      riga('Spendibile', s.spendibileCent, segno: false),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('Scadenze contate', style: testo.titleMedium),
              if (s.voci.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Nessuna scadenza da pagare nel periodo.'),
                ),
              for (final v in s.voci)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(v.importoCent > 0 ? Icons.south_west : Icons.north_east),
                  title: Text(v.nome),
                  subtitle: Text(v.inRitardo ? 'In ritardo: il pagamento non risulta ancora' : data(v.data)),
                  trailing: Text(
                    '${v.importoCent > 0 ? '+' : ''}${euro(v.importoCent)}',
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ),
              const SizedBox(height: 8),
              Card(
                color: schema.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Come si calcola', style: testo.titleSmall),
                      const SizedBox(height: 4),
                      Text(
                        s.alProssimoStipendio
                            ? 'Dal saldo dei conti di tutti i giorni si tolgono le scadenze da pagare prima del '
                                  'prossimo stipendio e quello che il piano di risparmio chiede ancora per il mese. '
                                  'Quello che resta, diviso per i giorni fino allo stipendio, è quanto puoi spendere '
                                  'al giorno senza intaccare nulla.'
                            : 'Dal saldo dei conti di tutti i giorni si tolgono le scadenze da pagare fino a fine mese '
                                  'e quello che il piano di risparmio chiede ancora per il mese. Quello che resta, diviso '
                                  'per i giorni che mancano, è quanto puoi spendere al giorno senza intaccare nulla. '
                                  'Se aggiungi lo stipendio tra le scadenze, il conto si ferma al giorno in cui arriva.',
                        style: testo.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => apriPrevisione(context),
                            icon: const Icon(Icons.event_note_outlined),
                            label: const Text('Previsione di fine mese'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => apriPianoRisparmio(context),
                            icon: const Icon(Icons.savings_outlined),
                            label: const Text('Piano di risparmio'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
