import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/errori.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../dati/letture.dart';
import '../dati/scadenze.dart';
import '../dati/servizi.dart';

final _numero = NumberFormat('#,##0.###', 'it_IT');
final _decimale = NumberFormat('#,##0.0', 'it_IT');
final _intero = NumberFormat('#,##0', 'it_IT');

/// "0,287 €" da 287 millesimi.
String prezzoUnitario(int millesimi, String unita) =>
    '${NumberFormat('#,##0.000', 'it_IT').format(millesimi / 1000)} €/${nomeUnita(unita)}';

/// Legge un numero scritto all'italiana ("12.345,6") o con il punto ("12345.6").
double? leggiNumero(String testo) {
  var t = testo.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(t);
}

/// Unita' del contatore proposta per la scadenza.
String unitaPerScadenza(Scadenza s) => unitaPerVoce(voceDaCategoria(s.chiaveCategoria)?.chiave);

Future<void> apriLetture(BuildContext context, Scadenza scadenza) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LettureContatore(scadenza: scadenza)));

/// Letture del contatore di una bolletta: consumi, prezzo per unita', confronto.
class LettureContatore extends StatefulWidget {
  const LettureContatore({super.key, required this.scadenza, this.oggi});
  final Scadenza scadenza;
  final DateTime Function()? oggi;

  @override
  State<LettureContatore> createState() => _LettureContatoreState();
}

class _LettureContatoreState extends State<LettureContatore> {
  Stream<AnalisiConsumi>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio
        .consumi(widget.scadenza.id, unita: unitaPerScadenza(widget.scadenza), oggi: widget.oggi);
  }

  Future<void> _nuova(AnalisiConsumi? a) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final esito = await showDialog<_NuovaLettura>(
      context: context,
      builder: (_) => _DialogoLettura(
        unita: a?.unita ?? unitaPerScadenza(widget.scadenza),
        ultima: a?.letture.firstOrNull,
        oggi: (widget.oggi ?? DateTime.now)(),
      ),
    );
    if (esito == null) return;
    try {
      await archivio.aggiungiLettura(
        spaceId: widget.scadenza.spaceId,
        recurrenceId: widget.scadenza.id,
        data: esito.data,
        lettura: esito.lettura,
        unita: esito.unita,
        costoUnitarioMillesimi: esito.prezzoMillesimi,
      );
    } catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text('Lettura non salvata: ${messaggioErrore(e)}')));
    }
  }

  Future<void> _elimina(LetturaContatore l) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    await archivio.eliminaLettura(l.id);
    messaggi.showSnackBar(SnackBar(content: Text('Lettura del ${data(l.data)} eliminata')));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AnalisiConsumi>(
    stream: _dati,
    builder: (context, s) {
      final a = s.data;
      return Scaffold(
        appBar: AppBar(title: Text('Consumi: ${widget.scadenza.nome}')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _nuova(a),
          icon: const Icon(Icons.add),
          label: const Text('Nuova lettura'),
        ),
        body: a == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: _contenuto(context, a)),
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, AnalisiConsumi a) {
    final testo = Theme.of(context).textTheme;
    final u = nomeUnita(a.unita);
    if (a.letture.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 8),
          child: Column(
            children: [
              Icon(Icons.speed_outlined, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text('Nessuna lettura', style: testo.titleMedium),
              const SizedBox(height: 8),
              Text(
                'Scrivi il numero del contatore quando arriva la bolletta, o una volta al mese. '
                'Con due letture vedi quanto consumi; col tempo anche il prezzo per $u '
                'e il confronto con l\'anno scorso.',
                textAlign: TextAlign.center,
                style: testo.bodySmall,
              ),
            ],
          ),
        ),
      ];
    }
    final mesi = a.perMese();
    final ultimiMesi = (mesi.keys.toList()..sort()).reversed.take(12).toList().reversed;
    return [
      if (a.periodi.isEmpty)
        const Card(
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Serve un\'altra lettura'),
            subtitle: Text('I consumi si calcolano dalla differenza tra due letture del contatore.'),
          ),
        )
      else
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 32,
                  runSpacing: 12,
                  children: [
                    if (a.alGiorno case final g?)
                      _Valore('Consumo medio', '${_decimale.format(g)} $u al giorno'),
                    if (a.stimaAnnua case final s?) _Valore('In un anno', 'circa ${_intero.format(s)} $u'),
                    if (a.costoUnitarioMillesimi case final c?)
                      _Valore(
                        a.costoDaBollette ? 'Costo medio (dalle bollette)' : 'Prezzo in bolletta',
                        prezzoUnitario(c, a.unita),
                      ),
                    if (a.costoAnnuoCent case final c?) _Valore('Spesa annua stimata', euro(c)),
                  ],
                ),
                if (a.variazione case final v?) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Ultimo periodo: ${percentuale(v)} '
                    '${a.variazioneSuAnnoPrima ? 'rispetto allo stesso periodo dell\'anno scorso' : 'al giorno rispetto ai periodi precedenti'}.',
                    style: testo.bodyMedium?.copyWith(
                      color: (v * 100).round() > 0
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
                if (a.cambiContatore > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Una lettura è più bassa della precedente (contatore sostituito?): '
                    'quel tratto non è contato.',
                    style: testo.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      if (mesi.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text('Consumo al mese ($u)', style: testo.titleSmall),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
            child: ColonneMensili(
              punti: [for (final m in ultimiMesi) PuntoMese(m, 0, (mesi[m]! * 100).round())],
              serieUnica: 'Consumo',
              formatoAsse: (v) => _intero.format(v / 100),
              formatoValore: (v) => '${_intero.format(v / 100)} $u',
            ),
          ),
        ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text('Letture', style: testo.titleSmall),
      ),
      Card(
        child: Column(
          children: [
            for (final l in a.letture)
              ListTile(
                title: Text('${_numero.format(l.lettura)} ${nomeUnita(l.unita)}'),
                subtitle: Text(
                  [
                    data(l.data),
                    if (a.periodi.where((p) => p.a == l.data).firstOrNull case final p?)
                      '+${_numero.format(p.consumo)} in ${p.giorni} giorni',
                    if (l.costoUnitarioMillesimi case final c?) prezzoUnitario(c, l.unita),
                  ].join(' · '),
                ),
                trailing: IconButton(
                  tooltip: 'Elimina lettura',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _elimina(l),
                ),
              ),
          ],
        ),
      ),
    ];
  }
}

class _Valore extends StatelessWidget {
  const _Valore(this.etichetta, this.valore);
  final String etichetta;
  final String valore;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etichetta, style: testo.labelMedium),
        Text(valore, style: testo.titleMedium),
      ],
    );
  }
}

class _NuovaLettura {
  const _NuovaLettura(this.data, this.lettura, this.unita, this.prezzoMillesimi);
  final DateTime data;
  final double lettura;
  final String unita;
  final int? prezzoMillesimi;
}

class _DialogoLettura extends StatefulWidget {
  const _DialogoLettura({required this.unita, required this.ultima, required this.oggi});
  final String unita;
  final LetturaContatore? ultima;
  final DateTime oggi;

  @override
  State<_DialogoLettura> createState() => _DialogoLetturaState();
}

class _DialogoLetturaState extends State<_DialogoLettura> {
  late DateTime _data = DateTime(widget.oggi.year, widget.oggi.month, widget.oggi.day);
  late String _unita = widget.unita;
  final _lettura = TextEditingController();
  final _prezzo = TextEditingController();
  String? _errore;

  @override
  void dispose() {
    _lettura.dispose();
    _prezzo.dispose();
    super.dispose();
  }

  void _conferma() {
    final lettura = leggiNumero(_lettura.text);
    if (lettura == null || lettura < 0) {
      setState(() => _errore = 'Scrivi il numero del contatore.');
      return;
    }
    int? prezzo;
    if (_prezzo.text.trim().isNotEmpty) {
      final p = leggiNumero(_prezzo.text);
      if (p == null || p < 0) {
        setState(() => _errore = 'Il prezzo non è un numero valido.');
        return;
      }
      prezzo = (p * 1000).round();
    }
    Navigator.pop(context, _NuovaLettura(_data, lettura, _unita, prezzo));
  }

  @override
  Widget build(BuildContext context) {
    final ultima = widget.ultima;
    return AlertDialog(
      title: const Text('Nuova lettura'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(data(_data)),
              subtitle: const Text('Data della lettura'),
              onTap: () async {
                final scelta = await showDatePicker(
                  context: context,
                  initialDate: _data,
                  firstDate: DateTime(2000),
                  lastDate: widget.oggi,
                );
                if (scelta != null) setState(() => _data = scelta);
              },
            ),
            TextField(
              controller: _lettura,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Numero sul contatore',
                suffixText: nomeUnita(_unita),
                helperText: ultima == null
                    ? null
                    : 'Ultima: ${_numero.format(ultima.lettura)} il ${data(ultima.data)}',
              ),
              onSubmitted: (_) => _conferma(),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [for (final u in unitaContatore) ButtonSegment(value: u, label: Text(nomeUnita(u)))],
              selected: {_unita},
              onSelectionChanged: (s) => setState(() => _unita = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _prezzo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Prezzo per ${nomeUnita(_unita)} (facoltativo)',
                hintText: 'es. 0,287',
                suffixText: '€',
                helperText: 'Dalla bolletta: se lo lasci vuoto lo stimo dai pagamenti.',
              ),
            ),
            if (_errore != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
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
