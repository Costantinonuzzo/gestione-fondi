import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/sezione.dart';
import '../dati/abbonamenti.dart';
import '../dati/servizi.dart';

Future<void> apriControlloAbbonamenti(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ControlloAbbonamentiPagina()));

/// Riquadro in Scadenze: quanto costano gli abbonamenti e quante cose guardare.
class RiquadroAbbonamenti extends StatefulWidget {
  const RiquadroAbbonamenti({super.key});

  @override
  State<RiquadroAbbonamenti> createState() => _RiquadroAbbonamentiState();
}

class _RiquadroAbbonamentiState extends State<RiquadroAbbonamenti> {
  Stream<ControlloAbbonamenti>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.controlloAbbonamenti();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<ControlloAbbonamenti>(
    stream: _dati,
    builder: (context, s) {
      final c = s.data;
      if (c == null || c.fisse.isEmpty) return const SizedBox.shrink();
      final n = c.segnalazioni;
      return Card(
        child: ListTile(
          leading: Badge(
            isLabelVisible: n > 0,
            label: Text('$n'),
            child: const Icon(Icons.fact_check_outlined),
          ),
          title: const Text('Controllo abbonamenti'),
          subtitle: Text(
            [
              if (c.abbonamenti.isNotEmpty)
                '${c.abbonamenti.length} abbonamenti: ${euro(c.abbonamentiMensiliCent)} al mese, '
                    '${euro(c.abbonamentiAnnualiCent)} all\'anno',
              if (n > 0) n == 1 ? '1 cosa da guardare' : '$n cose da guardare',
            ].join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => apriControlloAbbonamenti(context),
        ),
      );
    },
  );
}

class ControlloAbbonamentiPagina extends StatefulWidget {
  const ControlloAbbonamentiPagina({super.key});

  @override
  State<ControlloAbbonamentiPagina> createState() => _ControlloAbbonamentiPaginaState();
}

class _ControlloAbbonamentiPaginaState extends State<ControlloAbbonamentiPagina> {
  Stream<ControlloAbbonamenti>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.controlloAbbonamenti();
  }

  Future<void> _disattiva(Fermo f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Disattivare ${f.voce.nome}?'),
        content: const Text('Sparisce da scadenze, previsioni e promemoria. I pagamenti già fatti restano.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Disattiva')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await Servizi.of(context).archivio.scadenze.disattiva(f.voce.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${f.voce.nome} disattivato')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    Widget titolo(String t, [String? sotto]) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t, style: testo.titleMedium),
          if (sotto != null) Text(sotto, style: testo.bodySmall),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Controllo abbonamenti')),
      body: StreamBuilder<ControlloAbbonamenti>(
        stream: _dati,
        builder: (context, s) {
          final c = s.data;
          if (c == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SceltaSezione(padding: EdgeInsets.only(bottom: 8)),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _Cifra('Abbonamenti al mese', c.abbonamentiMensiliCent),
                  _Cifra('Abbonamenti all\'anno', c.abbonamentiAnnualiCent),
                  _Cifra('Tutte le spese fisse al mese', c.fisseMensiliCent),
                ],
              ),
              if (c.segnalazioni == 0)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text('Nessun rincaro, doppione o abbonamento fermo: tutto in ordine.'),
                ),
              if (c.rincari.isNotEmpty) ...[
                titolo('Aumentati', 'L\'ultimo pagamento è più alto di quello prima'),
                for (final r in c.rincari)
                  ListTile(
                    leading: Icon(Icons.trending_up, color: schema.error),
                    title: Text(r.voce.nome),
                    subtitle: Text(
                      'Da ${euro(r.primaCent)} a ${euro(r.dopoCent)} (${percentuale(r.percentuale)}) '
                      'il ${dataBreve(r.data)}',
                    ),
                    trailing: Text('+${euro(r.inPiuAllAnnoCent)}\nall\'anno', textAlign: TextAlign.right),
                  ),
              ],
              if (c.doppioni.isNotEmpty) ...[
                titolo('Forse doppi', 'Ti servono davvero tutti?'),
                for (final d in c.doppioni)
                  ListTile(
                    leading: const Icon(Icons.content_copy_outlined),
                    title: Text(
                      d.stessoNome
                          ? '${d.voci.first.nome}: ${d.voci.length} volte'
                          : '${d.voci.length} abbonamenti in ${d.motivo}',
                    ),
                    subtitle: Text(
                      d.voci
                          .map((v) => d.stessoNome ? '${v.spazio ?? v.nome} ${euro(v.mensileCent)}' : v.nome)
                          .join(' · '),
                    ),
                    trailing: Text('${euro(d.mensileCent)}\nal mese', textAlign: TextAlign.right),
                  ),
              ],
              if (c.fermi.isNotEmpty) ...[
                titolo('Non pagati da un po\'', 'Se li hai disdetti, disattivali'),
                for (final f in c.fermi)
                  ListTile(
                    leading: const Icon(Icons.pause_circle_outline),
                    title: Text(f.voce.nome),
                    subtitle: Text('Ultimo pagamento il ${dataBreve(f.ultimo)}, ${f.giorni} giorni fa'),
                    trailing: TextButton(onPressed: () => _disattiva(f), child: const Text('Disattiva')),
                  ),
              ],
              if (c.abbonamenti.isNotEmpty) ...[
                titolo('Tutti gli abbonamenti', 'Dal più caro all\'anno'),
                for (final v in c.abbonamenti)
                  ListTile(
                    dense: true,
                    title: Text(v.nome),
                    subtitle: Text([v.spazio, v.nomeCategoria].whereType<String>().join(' · ')),
                    trailing: Text(
                      '${euro(v.mensileCent)} al mese\n${euro(v.annualeCent)} all\'anno',
                      textAlign: TextAlign.right,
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

class _Cifra extends StatelessWidget {
  const _Cifra(this.etichetta, this.centesimi);
  final String etichetta;
  final int centesimi;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 200,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etichetta, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(euro(centesimi), style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      ),
    ),
  );
}
