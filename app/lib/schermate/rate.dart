import 'dart:math' as math;

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/rate.dart';
import '../dati/servizi.dart';

/// Riquadro in Scadenze: gli acquisti a rate ancora aperti.
class RiquadroRate extends StatefulWidget {
  const RiquadroRate({super.key});

  @override
  State<RiquadroRate> createState() => _RiquadroRateState();
}

class _RiquadroRateState extends State<RiquadroRate> {
  Stream<RateInCorso>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.rate.osservaInCorso();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<RateInCorso>(
    stream: _dati,
    builder: (context, s) {
      final r = s.data;
      if (r == null || r.piani.isEmpty) return const SizedBox.shrink();
      final n = r.piani.length;
      return Card(
        child: ListTile(
          leading: const Icon(Icons.credit_score_outlined),
          title: const Text('Acquisti a rate in corso'),
          subtitle: Text(
            '${n == 1 ? '1 piano' : '$n piani'} · ${euro(r.residuoCent)} ancora da pagare in '
            '${r.rateRimanenti == 1 ? '1 rata' : '${r.rateRimanenti} rate'}'
            '${r.ultimaRata == null ? '' : ' · ultima il ${dataBreve(r.ultimaRata!)}'}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaRate())),
        ),
      );
    },
  );
}

/// Gli acquisti a rate aperti, con quante rate restano.
class PaginaRate extends StatefulWidget {
  const PaginaRate({super.key});

  @override
  State<PaginaRate> createState() => _PaginaRateState();
}

class _PaginaRateState extends State<PaginaRate> {
  Stream<RateInCorso>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.rate.osservaInCorso();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Acquisti a rate')),
      body: StreamBuilder<RateInCorso>(
        stream: _dati,
        builder: (context, s) {
          final r = s.data;
          if (r == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (r.piani.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Nessun acquisto a rate in corso.\nDal dettaglio di un pagamento puoi segnare "È un acquisto a rate".',
                    textAlign: TextAlign.center,
                  ),
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ancora da pagare', style: testo.labelMedium),
                        Text(euro(r.residuoCent), style: testo.headlineSmall),
                        const SizedBox(height: 4),
                        Text(
                          'In ${r.rateRimanenti == 1 ? 'una rata' : '${r.rateRimanenti} rate'}'
                          '${r.ultimaRata == null ? '' : ', l\'ultima il ${data(r.ultimaRata!)}'}. '
                          'Pesano ${euro(r.alMeseCent)} al mese finché durano.',
                          style: testo.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                for (final p in r.piani)
                  ListTile(
                    leading: const Icon(Icons.credit_score_outlined),
                    title: Text(p.nome),
                    subtitle: Text(
                      '${p.pagate} di ${p.totali} rate da ${euro(p.rataCent)} pagate'
                      '${p.prossima == null ? '' : ' · prossima il ${dataBreve(p.prossima!)}'}'
                      ' · ultima il ${dataBreve(p.fine)}',
                    ),
                    trailing: Text('${euro(p.residuoCent)}\nda pagare', textAlign: TextAlign.right),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Le rate che restano sono già contate nella previsione di fine mese, in "Quanto posso spendere" '
                    'e tra i debiti della Salute. Per correggere un piano aprilo tra le Scadenze.',
                    style: testo.bodySmall,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Card in Scadenze: pagamenti che sembrano le rate di un acquisto.
class ProposteRate extends StatelessWidget {
  const ProposteRate(this.proposte, {super.key, required this.onAggiungi});
  final List<PianoRateProposto> proposte;
  final ValueChanged<PianoRateProposto> onAggiungi;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 16),
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.credit_score_outlined),
            title: Text(
              proposte.length == 1
                  ? 'Un pagamento sembra la rata di un acquisto'
                  : '${proposte.length} pagamenti sembrano rate di acquisti',
            ),
            subtitle: const Text(
              'Pagamenti uguali a distanza regolare con Klarna, Scalapay o simili. '
              'Salvali: le rate che restano entrano nella previsione.',
            ),
          ),
          for (final p in proposte)
            ListTile(
              dense: true,
              title: Text('${p.fornitore.nome} · ${euro(p.rataCent)} a rata'),
              subtitle: Text(
                '${p.pagate} di ${p.totaleRate} rate pagate · '
                '${p.rimanenti == 1 ? 'ne manca una' : 'ne mancano ${p.rimanenti}'}'
                '${p.prossima == null ? '' : ', la prossima il ${dataBreve(p.prossima!)}'}',
              ),
              trailing: TextButton(onPressed: () => onAggiungi(p), child: const Text('Aggiungi')),
            ),
        ],
      ),
    ),
  );
}

/// Chiede quante rate sono in tutto (e, da un movimento, quale rata e' questa)
/// e salva il piano come scadenza. True se salvato.
Future<bool> apriPianoRate(
  BuildContext context, {
  PianoRateProposto? proposta,
  VoceMovimento? movimento,
}) async {
  assert((proposta == null) != (movimento == null));
  final archivio = Servizi.of(context).archivio;
  final esito = await showDialog<bool>(
    context: context,
    builder: (_) => _DialogoRate(proposta: proposta, movimento: movimento, archivio: archivio),
  );
  return esito ?? false;
}

class _DialogoRate extends StatefulWidget {
  const _DialogoRate({required this.proposta, required this.movimento, required this.archivio});
  final PianoRateProposto? proposta;
  final VoceMovimento? movimento;
  final Archivio archivio;

  @override
  State<_DialogoRate> createState() => _DialogoRateState();
}

class _DialogoRateState extends State<_DialogoRate> {
  late int _totale =
      widget.proposta?.totaleRate ?? fornitoreRate(widget.movimento!.descrizione)?.rateAbituali ?? 3;
  int _numero = 1;
  bool _salvo = false;

  int get _rata => widget.proposta?.rataCent ?? -widget.movimento!.importoCent;
  Frequenza get _base =>
      widget.proposta?.fornitore.frequenza ??
      fornitoreRate(widget.movimento!.descrizione)?.frequenza ??
      Frequenza.mensile;
  DateTime get _inizio =>
      widget.proposta?.inizio ?? ArchivioRate.inizioDa(widget.movimento!.data, _base, _numero);
  DateTime get _fine => dataRata(frequenzaRate(_base, _inizio), _inizio, _totale);
  int get _pagate => widget.proposta?.pagate ?? _numero;

  Future<void> _salva() async {
    setState(() => _salvo = true);
    final rate = widget.archivio.rate;
    if (widget.proposta case final p?) {
      await rate.salvaProposta(p.conRate(_totale));
    } else {
      await rate.creaDaMovimento(widget.movimento!, totale: _totale, numero: _numero);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Widget _contatore(String etichetta, int valore, int minimo, int massimo, ValueChanged<int> cambia) {
    final testo = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Text(etichetta)),
        IconButton(
          tooltip: 'Meno',
          onPressed: valore > minimo ? () => cambia(valore - 1) : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Text('$valore', style: testo.titleMedium),
        IconButton(
          tooltip: 'Più',
          onPressed: valore < massimo ? () => cambia(valore + 1) : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final p = widget.proposta, m = widget.movimento;
    final restano = _totale - _pagate;
    return AlertDialog(
      title: const Text('Acquisto a rate'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p != null
                  ? '${p.fornitore.nome}: ${p.pagate} rate da ${euro(p.rataCent)} già pagate, '
                        'la prima il ${data(p.inizio)}.'
                  : '${m!.descrizione}: ${euro(_rata)} il ${data(m.data)}.',
            ),
            const SizedBox(height: 12),
            _contatore(
              'Rate in tutto',
              _totale,
              p != null ? p.pagate + 1 : math.max(2, _numero),
              36,
              (v) => setState(() => _totale = v),
            ),
            if (m != null)
              _contatore('Questa è la rata numero', _numero, 1, _totale, (v) => setState(() => _numero = v)),
            const SizedBox(height: 12),
            Text(
              '$_totale rate da ${euro(_rata)} = ${euro(_rata * _totale)} in tutto. '
              '${restano <= 0 ? 'Tutte pagate.' : '${restano == 1 ? 'Ne resta una' : 'Ne restano $restano'}, l\'ultima il ${data(_fine)}.'}',
              style: testo.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Diventa una scadenza di tipo "rata" con una fine: le rate che restano entrano nella previsione, '
              'in "Quanto posso spendere" e nei debiti della Salute.',
              style: testo.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Annulla')),
        FilledButton(onPressed: _salvo || restano <= 0 ? null : _salva, child: const Text('Salva')),
      ],
    );
  }
}
