import 'dart:io' show ZLibEncoder;

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/errori.dart';
import '../comune/formati.dart';
import '../comune/sezione.dart';
import '../dati/detraibili.dart';
import '../dati/servizi.dart';
import 'dettaglio_movimento.dart';
import 'esporta.dart';

Future<void> apriDetraibili(BuildContext context, {DateTime? oggi, SalvaFile? salva}) => Navigator.of(context)
    .push(
      MaterialPageRoute<void>(
        builder: (_) => SpeseDetraibili(oggi: oggi ?? DateTime.now(), salva: salva),
      ),
    );

/// Spese detraibili dell'anno, stima della detrazione e file per il CAF.
class SpeseDetraibili extends StatefulWidget {
  const SpeseDetraibili({super.key, required this.oggi, this.salva});
  final DateTime oggi;
  final SalvaFile? salva;

  @override
  State<SpeseDetraibili> createState() => _SpeseDetraibiliState();
}

class _SpeseDetraibiliState extends State<SpeseDetraibili> {
  late int _anno = annoDetraibiliPredefinito(widget.oggi);
  Stream<DatiDetraibili>? _dati;
  bool _lavoro = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.detraibili(_anno);
  }

  void _vai(int delta) => setState(() {
    _anno += delta;
    _dati = Servizi.of(context).archivio.detraibili(_anno);
  });

  Future<void> _esporta(DatiDetraibili dati) async {
    final servizi = Servizi.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    setState(() => _lavoro = true);
    try {
      final f = await servizi.archivio.fileDetraibili(
        dati,
        archivioScontrini: servizi.scontrini,
        comprimi: ZLibEncoder(raw: true).convert,
      );
      final dove = await (widget.salva ?? salvaFileConDialogo)(f.nome, f.byte);
      if (dove == null) return;
      messaggi.showSnackBar(
        SnackBar(
          content: Text(
            [
              'File salvato: $dove',
              if (f.scontrini > 0)
                f.scontrini == 1 ? '1 scontrino incluso' : '${f.scontrini} scontrini inclusi',
              if (f.mancanti > 0) '${f.mancanti} non scaricati: riprova quando sei online',
            ].join(' · '),
          ),
        ),
      );
    } catch (e) {
      messaggi.showSnackBar(
        SnackBar(content: Text('Non sono riuscito a creare il file: ${messaggioErrore(e)}')),
      );
    } finally {
      if (mounted) setState(() => _lavoro = false);
    }
  }

  Future<void> _apri(SpesaDetraibile s) async {
    final archivio = Servizi.of(context).archivio;
    final m = await archivio.movimento(s.id);
    final albero = await archivio.categorie().first;
    if (m == null || !mounted) return;
    await apriMovimento(context, m, albero);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<DatiDetraibili>(
    stream: _dati,
    builder: (context, s) {
      final dati = s.data?.anno == _anno ? s.data : null;
      final pronti = dati != null && dati.spese.isNotEmpty;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Spese detraibili'),
          actions: [
            IconButton(
              tooltip: 'Esporta per il CAF',
              onPressed: pronti && !_lavoro ? () => _esporta(dati) : null,
              icon: const Icon(Icons.file_download_outlined),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SceltaSezione(padding: EdgeInsets.only(bottom: 8)),
            Row(
              children: [
                IconButton(
                  onPressed: () => _vai(-1),
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Anno precedente',
                ),
                Text('Spese del $_anno', style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  onPressed: _anno < widget.oggi.year ? () => _vai(1) : null,
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Anno successivo',
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'per il 730 del ${_anno + 1}',
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (dati == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (dati.spese.isEmpty)
              _Vuoto(anno: _anno)
            else
              ..._contenuto(context, dati),
          ],
        ),
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, DatiDetraibili dati) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final mancanti = dati.senzaScontrino;
    final elenco = [...dati.spese]..sort((a, b) => b.data.compareTo(a.data));
    return [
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
                  _Valore(etichetta: 'Spesa detraibile', valore: euro(dati.totaleCent)),
                  _Valore(etichetta: 'Detrazione stimata', valore: euro(dati.detrazioneCent)),
                ],
              ),
              const SizedBox(height: 12),
              Text(notaGenerale730, style: testo.bodySmall),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _lavoro ? null : () => _esporta(dati),
                icon: _lavoro
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.file_download_outlined),
                label: const Text('Esporta per il CAF'),
              ),
              const SizedBox(height: 4),
              Text(
                'Un file Excel con il riepilogo e l\'elenco delle spese; se hai allegato scontrini, '
                'uno zip con anche le foto.',
                style: testo.bodySmall,
              ),
            ],
          ),
        ),
      ),
      if (mancanti.isNotEmpty)
        Card(
          color: schema.errorContainer,
          child: ListTile(
            leading: Icon(Icons.receipt_long_outlined, color: schema.onErrorContainer),
            title: Text(
              mancanti.length == 1 ? '1 spesa senza scontrino' : '${mancanti.length} spese senza scontrino',
              style: TextStyle(color: schema.onErrorContainer),
            ),
            subtitle: Text(
              'Apri il movimento e aggiungi la foto dello scontrino o della fattura: '
              'serve se il CAF o l\'Agenzia la chiedono.',
              style: TextStyle(color: schema.onErrorContainer),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
        child: Text('Per voce', style: testo.titleSmall),
      ),
      Card(
        child: Column(
          children: [
            for (final v in dati.stime)
              ListTile(
                title: Text(v.voce),
                subtitle: Text(
                  [
                    'Spesa ${euro(v.spesaCent)}'
                        '${v.baseCent != v.spesaCent ? ', conta ${euro(v.baseCent)}' : ''}',
                    ?v.regola?.nota,
                  ].join('\n'),
                ),
                isThreeLine: v.regola?.nota != null,
                trailing: Text(switch (v.detrazioneCent) {
                  final d? => euro(d),
                  null => '—',
                }, style: testo.titleSmall),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
        child: Text('Movimenti', style: testo.titleSmall),
      ),
      Card(
        child: Column(
          children: [
            for (final s in elenco)
              ListTile(
                leading: (dati.scontrini[s.id] ?? const []).isNotEmpty
                    ? Tooltip(
                        message: 'Scontrino allegato',
                        child: Icon(Icons.receipt, color: schema.primary),
                      )
                    : Tooltip(
                        message: 'Senza scontrino',
                        child: Icon(Icons.receipt_outlined, color: schema.onSurfaceVariant),
                      ),
                title: Text(s.descrizione.isEmpty ? s.categoria : s.descrizione),
                subtitle: Text('${data(s.data)} · ${s.voce}${s.conto.isEmpty ? '' : ' · ${s.conto}'}'),
                trailing: Text(euro(s.importoCent)),
                onTap: () => _apri(s),
              ),
          ],
        ),
      ),
    ];
  }
}

class _Valore extends StatelessWidget {
  const _Valore({required this.etichetta, required this.valore});
  final String etichetta;
  final String valore;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etichetta, style: testo.labelMedium),
        Text(valore, style: testo.headlineSmall),
      ],
    );
  }
}

class _Vuoto extends StatelessWidget {
  const _Vuoto({required this.anno});
  final int anno;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 8),
    child: Column(
      children: [
        Icon(Icons.receipt_long_outlined, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(height: 12),
        Text('Nessuna spesa detraibile nel $anno', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Qui finiscono da sole le spese con una categoria detraibile: farmacia, visite ed esami, '
          'veterinario, scuola e università, sport dei ragazzi, asilo nido, abbonamento ai mezzi, '
          'interessi del mutuo, assicurazioni vita e infortuni, donazioni.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}
