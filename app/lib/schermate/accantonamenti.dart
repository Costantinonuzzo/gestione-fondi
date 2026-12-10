import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/scadenze.dart';
import '../dati/servizi.dart';
import '../dati/viaggi.dart';
import 'scadenze.dart' show apriEditorScadenza;
import 'viaggi.dart' show apriViaggio;
import '../comune/fab.dart';

/// Quanto mettere da parte ogni mese per le spese che non arrivano ogni mese
/// (bollo, assicurazione, TARI) e per le spese previste una volta sola.
class DaMettereDaParte extends StatefulWidget {
  const DaMettereDaParte({super.key});

  @override
  State<DaMettereDaParte> createState() => _DaMettereDaParteState();
}

class _DaMettereDaParteState extends State<DaMettereDaParte> {
  StreamSubscription<List<Scadenza>>? _ascoltoScadenze;
  StreamSubscription<List<Conto>>? _ascoltoConti;
  StreamSubscription<List<ViaggioPrevisto>>? _ascoltoViaggi;
  List<Scadenza>? _scadenze;
  List<ViaggioPrevisto> _viaggi = const [];
  List<Conto> _conti = const [];
  String? _conto;
  bool _contoLetto = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _ascoltoScadenze ??= archivio.scadenze.scadenze().listen((s) {
      if (mounted) setState(() => _scadenze = s);
    });
    _ascoltoConti ??= archivio.conti().listen((c) {
      if (mounted) setState(() => _conti = c);
    });
    _ascoltoViaggi ??= archivio.db
        .watch('SELECT 1', triggerOnTables: const {'trips', 'transactions', 'transaction_tags', 'tags'})
        .asyncMap((_) => archivio.viaggi.previsti())
        .listen((v) {
          if (mounted) setState(() => _viaggi = v);
        });
    if (!_contoLetto) {
      _contoLetto = true;
      unawaited(
        archivio.accantonamenti.conto().then((c) {
          if (mounted && c != null) setState(() => _conto = c);
        }),
      );
    }
  }

  @override
  void dispose() {
    _ascoltoScadenze?.cancel();
    _ascoltoConti?.cancel();
    _ascoltoViaggi?.cancel();
    super.dispose();
  }

  Future<void> _scegliConto(String? id) async {
    setState(() => _conto = id);
    await Servizi.of(context).archivio.accantonamenti.scegliConto(id);
  }

  Future<void> _apri(Scadenza? s, {bool nuova = false}) async {
    if (s == null && !nuova) return;
    await apriEditorScadenza(context, esistente: s, unaTantum: nuova);
  }

  @override
  Widget build(BuildContext context) {
    final scadenze = _scadenze;
    final archivio = Servizi.of(context).archivio;
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        floatingActionButton: nascosto
            ? null
            : BottoneNuovo(
                heroTag: 'spese_previste',
                onPressed: () => _apri(null, nuova: true),
                testo: 'Spesa prevista',
              ),
        body: scadenze == null
            ? const Center(child: CircularProgressIndicator())
            : _contenuto(archivio, scadenze),
      ),
    );
  }

  Widget _contenuto(Archivio archivio, List<Scadenza> scadenze) {
    final a = archivio.accantonamenti.calcola(scadenze, viaggi: _viaggi);
    final perId = {for (final s in scadenze) s.id: s};
    final viaggi = {for (final v in _viaggi) v.id: v.viaggio.id};
    void apri(VoceAccantonamento v) {
      final viaggio = viaggi[v.spesa.id];
      viaggio != null ? apriViaggio(context, viaggio) : _apri(perId[v.spesa.id]);
    }

    final previste = [
      for (final v in a.voci)
        if (v.spesa.unaTantum) v,
    ];
    final periodiche = [
      for (final v in a.voci)
        if (!v.spesa.unaTantum) v,
    ];
    final conto = _conti.where((c) => c.id == _conto).firstOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        if (!a.vuoto)
          _Totale(a, conti: _conti, conto: conto, onScegliConto: _scegliConto)
        else
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Niente da mettere da parte per ora.\nAggiungi le spese che non arrivano ogni mese '
              '(bollo, assicurazione, TARI) in Scadenze, o una spesa prevista qui sotto: '
              'l\'app ti dice quanto accantonare ogni mese per averle già pronte.',
              textAlign: TextAlign.center,
            ),
          ),
        _Gruppo(
          titolo: 'Spese previste',
          voci: previste,
          vuoto:
              'Vacanza, regali di Natale, tagliando: aggiungile con "Spesa prevista". '
              'Entrano anche nel calendario e nella previsione del saldo. Ci sono anche i viaggi '
              'con un budget, per quello che resta da spendere.',
          onTap: apri,
        ),
        _Gruppo(
          titolo: 'Spese annuali e periodiche',
          voci: periodiche,
          vuoto: 'Nessuna scadenza ogni 3 mesi o più: aggiungi bollo, assicurazione e TARI in Scadenze.',
          onTap: apri,
        ),
      ],
    );
  }
}

class _Totale extends StatelessWidget {
  const _Totale(this.a, {required this.conti, required this.conto, required this.onScegliConto});
  final Accantonamenti a;
  final List<Conto> conti;
  final Conto? conto;
  final ValueChanged<String?> onScegliConto;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final c = conto;
    final mancante = c == null ? 0 : a.mancanteCent(c.saldoCent);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Da mettere da parte ogni mese', style: testo.titleMedium),
            const SizedBox(height: 4),
            Text(euro(a.mensileCent), style: testo.headlineMedium),
            const SizedBox(height: 4),
            Text(
              '${a.voci.length == 1 ? 'Per la spesa' : 'Per le ${a.voci.length} spese'} qui sotto: '
              'mettendo questa cifra ogni mese, quando arrivano i soldi ci sono già.',
              style: testo.bodyMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('Oggi dovresti averne da parte')),
                Text(
                  euro(a.daAvereCent),
                  style: testo.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey(c?.id),
              isExpanded: true,
              initialValue: c?.id,
              decoration: const InputDecoration(labelText: 'Confronta con il conto dei risparmi'),
              items: [
                const DropdownMenuItem<String?>(child: Text('Nessuno')),
                for (final x in conti) DropdownMenuItem<String?>(value: x.id, child: Text(x.nome)),
              ],
              onChanged: onScegliConto,
            ),
            if (c != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    Icon(
                      mancante == 0 ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                      color: mancante == 0 ? schema.primary : schema.tertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        mancante == 0
                            ? 'Su ${c.nome} hai ${euro(c.saldoCent)}: sei coperto'
                            : 'Su ${c.nome} hai ${euro(c.saldoCent)}: mancano ${euro(mancante)}',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Gruppo extends StatelessWidget {
  const _Gruppo({required this.titolo, required this.voci, required this.vuoto, required this.onTap});
  final String titolo;
  final List<VoceAccantonamento> voci;
  final String vuoto;
  final ValueChanged<VoceAccantonamento> onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(titolo, style: testo.titleMedium),
        const SizedBox(height: 4),
        if (voci.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(vuoto, style: testo.bodyMedium),
          ),
        for (final v in voci) _RigaVoce(v, onTap: () => onTap(v)),
      ],
    );
  }
}

class _RigaVoce extends StatelessWidget {
  const _RigaVoce(this.v, {required this.onTap});
  final VoceAccantonamento v;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final quando = v.mesiMancanti <= 1 ? 'entro un mese' : 'tra ${v.mesiMancanti} mesi';
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(v.spesa.nome, style: testo.titleSmall)),
                  Text(
                    euro(v.spesa.importoCent),
                    style: testo.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${data(v.prossima)} · $quando · ${euro(v.quotaMensileCent)} al mese',
                style: testo.bodySmall,
              ),
              const SizedBox(height: 8),
              ExcludeSemantics(
                // la riga sotto dice gia' quanto e' da parte e in percento
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: v.quota.clamp(0, 1).toDouble(),
                    minHeight: 8,
                    color: schema.primary,
                    backgroundColor: schema.surfaceContainerHighest,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Già da parte, se segui il piano: ${euro(v.daAvereCent)} (${(v.quota * 100).round()}%)',
                style: testo.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
