import 'package:flutter/services.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show tipiConto;
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../dati/giacenze.dart';
import '../dati/servizi.dart';

Future<void> apriGiacenze(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaGiacenze()));

String _percento(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')}%';

/// Giacenza media e saldo al 31 dicembre per l'ISEE, imposta di bollo e
/// interessi dei conti deposito.
class PaginaGiacenze extends StatefulWidget {
  const PaginaGiacenze({super.key, this.anno});

  /// Anno mostrato all'apertura (di solito l'anno scorso, l'ultimo completo).
  final int? anno;

  @override
  State<PaginaGiacenze> createState() => _PaginaGiacenzeState();
}

class _PaginaGiacenzeState extends State<PaginaGiacenze> {
  late int _anno = widget.anno ?? DateTime.now().year - 1;
  Stream<GiacenzeAnno>? _dati;

  /// Anno scelto dall'app, non dalla persona: se non ha conti (app usata solo
  /// da quest'anno) si passa all'ultimo anno che ne ha.
  late bool _automatico = widget.anno == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.giacenze.osserva(_anno);
  }

  void _scegli(int anno) => setState(() {
    _automatico = false;
    _anno = anno;
    _dati = Servizi.of(context).archivio.giacenze.osserva(anno);
  });

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('ISEE, bollo e interessi')),
      body: StreamBuilder<GiacenzeAnno>(
        stream: _dati,
        builder: (context, s) {
          final d = s.data;
          if (d == null) return const Center(child: CircularProgressIndicator());
          if (_automatico && d.anni.isNotEmpty && !d.anni.contains(_anno)) {
            final ultimo = d.anni.reduce((a, b) => a > b ? a : b);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _automatico) _scegli(ultimo);
            });
          }
          final anni = {...d.anni, _anno}.toList()..sort((a, b) => b.compareTo(a));
          final inCorso = _anno == DateTime.now().year;
          return Larghezza(
            massima: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(
                  children: [
                    Text('Anno', style: testo.titleMedium),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                      value: _anno,
                      items: [for (final a in anni) DropdownMenuItem(value: a, child: Text('$a'))],
                      onChanged: (a) => a == null ? null : _scegli(a),
                    ),
                  ],
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text('Per l\'ISEE ${_anno + 2}'),
                    subtitle: Text(
                      'Nella DSU servono, per ogni conto, il saldo al 31 dicembre $_anno e la giacenza media '
                              'del $_anno. ${inCorso ? 'L\'anno non è finito: i valori sono quelli fino a oggi.' : ''}'
                          .trim(),
                    ),
                  ),
                ),
                if (d.conti.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Nessun conto con movimenti in questo anno.', textAlign: TextAlign.center),
                  )
                else ...[
                  TitoloGruppo('Conti'),
                  for (final c in d.conti) _Conto(c, inCorso: inCorso),
                  _Totali(d, inCorso: inCorso),
                  if (d.bolli.isNotEmpty) ...[
                    TitoloGruppo(inCorso ? 'Imposta di bollo (stima dell\'anno)' : 'Imposta di bollo'),
                    _Bolli(d),
                  ],
                  if (d.conti.any((c) => c.deposito)) ...[
                    TitoloGruppo('Interessi dei conti deposito'),
                    for (final c in d.conti.where((c) => c.deposito)) _Interessi(c),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

Widget _riga(BuildContext context, String etichetta, String valore, {bool forte = false}) {
  final testo = Theme.of(context).textTheme;
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(child: Text(etichetta, style: testo.bodyMedium)),
        Text(valore, style: forte ? testo.titleSmall : testo.bodyMedium),
      ],
    ),
  );
}

class _Conto extends StatelessWidget {
  const _Conto(this.c, {required this.inCorso});
  final GiacenzaConto c;
  final bool inCorso;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final g = c.giacenza;
    final fine = g.fino;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(c.nome, style: testo.titleMedium)),
                IconButton(
                  tooltip: 'Copia saldo e giacenza',
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(
                        text:
                            '${c.nome}: saldo ${euro(g.saldoFineCent ?? 0)}, '
                            'giacenza media ${euro(g.giacenzaMediaCent)}',
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiato')));
                  },
                ),
              ],
            ),
            Text(
              [
                tipiConto[c.tipo] ?? c.tipo,
                ?c.istituto,
                if (c.condiviso) 'cointestato',
                if (c.archiviato) 'chiuso',
              ].join(' · '),
              style: testo.bodySmall,
            ),
            const SizedBox(height: 6),
            _riga(
              context,
              fine == null ? 'Saldo al 31 dicembre' : 'Saldo al ${data(fine)}',
              euro(g.saldoFineCent ?? 0),
              forte: true,
            ),
            _riga(
              context,
              inCorso ? 'Giacenza media fino a oggi' : 'Giacenza media annua',
              euro(g.giacenzaMediaCent),
              forte: true,
            ),
            if (g.datiDal case final dal?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Stima: l\'app conosce il saldo solo dal ${data(dal)}. Per la DSU usa il valore '
                  'dell\'estratto conto o della comunicazione della banca.',
                  style: testo.bodySmall,
                ),
              ),
            if (c.condiviso)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Conto cointestato: nella DSU si indicano i valori interi con la quota di possesso '
                  '(di solito il 50%).',
                  style: testo.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Totali extends StatelessWidget {
  const _Totali(this.d, {required this.inCorso});
  final GiacenzeAnno d;
  final bool inCorso;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        children: [
          _riga(
            context,
            inCorso ? 'Totale dei saldi di oggi' : 'Totale dei saldi al 31 dicembre',
            euro(d.saldoFineCent),
          ),
          _riga(context, 'Totale delle giacenze medie', euro(d.giacenzaMediaCent)),
        ],
      ),
    ),
  );
}

class _Bolli extends StatelessWidget {
  const _Bolli(this.d);
  final GiacenzeAnno d;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final b in d.bolli) ...[
              _riga(
                context,
                '${b.banca}${b.condiviso ? ' (cointestato)' : ''}',
                b.bolloCent == 0 ? 'nessuno' : euro(b.bolloCent),
                forte: true,
              ),
              Text(
                b.proporzionale
                    ? '0,20% della giacenza media di ${euro(b.giacenzaMediaCent)}'
                    : 'Giacenza media ${euro(b.giacenzaMediaCent)} '
                          '${b.bolloCent == 0 ? 'sotto' : 'sopra'} i 5.000 €: '
                          '${b.bolloCent == 0 ? 'il bollo non si paga' : '34,20 € l\'anno'}',
                style: testo.bodySmall,
              ),
              const SizedBox(height: 6),
            ],
            const Divider(),
            _riga(context, 'Totale bollo', euro(d.bolloCent), forte: true),
            const SizedBox(height: 6),
            Text(
              'Stima con le regole per le persone fisiche: 34,20 € l\'anno sui conti correnti se la giacenza '
              'media dei conti nella stessa banca supera 5.000 €; 0,20% l\'anno sui conti deposito. Alcune banche '
              'lo calcolano ogni trimestre o lo pagano per te.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Interessi extends StatelessWidget {
  const _Interessi(this.c);
  final GiacenzaConto c;

  Future<void> _chiediTasso(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final campo = TextEditingController(text: c.tassoLordo?.toString().replaceAll('.', ',') ?? '');
    final tasso = await showDialog<double?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Tasso di ${c.nome}'),
        content: TextField(
          controller: campo,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Tasso lordo annuo (%)',
            helperText: 'Quello indicato dalla banca, prima delle tasse (es. 2,5)',
          ),
        ),
        actions: [
          if (c.tassoLordo != null)
            TextButton(onPressed: () => Navigator.pop(context, -1.0), child: const Text('Togli')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(
            onPressed: () => Navigator.pop(context, double.tryParse(campo.text.trim().replaceAll(',', '.'))),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    if (tasso == null) return;
    await archivio.giacenze.impostaTasso(c.id, tasso < 0 ? null : tasso);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final tasso = c.tassoLordo;
    final ricevuto = c.tassoRicevuto;
    final i = tasso == null
        ? null
        : InteressiAnno(saldoCent: c.saldoOggiCent, tassoLordo: tasso, conBollo: c.bolloProporzionale);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(c.nome, style: testo.titleMedium)),
                TextButton.icon(
                  onPressed: () => _chiediTasso(context),
                  icon: const Icon(Icons.percent_rounded, size: 18),
                  label: Text(tasso == null ? 'Inserisci il tasso' : 'Tasso ${_percento(tasso)}'),
                ),
              ],
            ),
            if (c.interessiCent > 0)
              _riga(
                context,
                'Interessi ricevuti nell\'anno',
                '${euro(c.interessiCent)}${ricevuto == null ? '' : ' (${_percento(ricevuto)} l\'anno)'}',
              ),
            if (i == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Inserisci il tasso lordo per vedere quanto rendono davvero questi soldi in un anno, '
                  'tolte la ritenuta del 26% e l\'imposta di bollo.',
                  style: testo.bodySmall,
                ),
              )
            else ...[
              Text(
                'Nei prossimi 12 mesi, con il saldo di oggi (${euro(i.saldoCent)}):',
                style: testo.bodySmall,
              ),
              _riga(context, 'Interessi lordi', euro(i.lordiCent)),
              _riga(context, 'Ritenuta del 26%', euro(-i.ritenutaCent)),
              if (i.bolloCent > 0) _riga(context, 'Imposta di bollo 0,20%', euro(-i.bolloCent)),
              const Divider(),
              _riga(context, 'Guadagno netto', euro(i.guadagnoCent), forte: true),
              _riga(context, 'Al mese', euro(i.alMeseCent)),
              _riga(context, 'Rendimento netto', _percento(i.rendimentoNetto)),
            ],
          ],
        ),
      ),
    );
  }
}
