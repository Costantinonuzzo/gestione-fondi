import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/blocchi.dart';
import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/moduli.dart';
import '../comune/settori.dart';
import '../comune/tema.dart';
import '../dati/archivio.dart';
import '../dati/scadenze.dart';
import '../dati/servizi.dart';
import 'abbonamenti.dart';
import 'rate.dart';
import 'calendario.dart';
import 'letture.dart';
import '../comune/fab.dart';

part 'scadenze/editor.dart';
part 'scadenze/elenchi.dart';
part 'scadenze/cruscotto.dart';

/// Abbonamenti, bollette, affitto, bollo: cosa sta per arrivare e quanto
/// pesano ogni mese.
class Scadenze extends StatefulWidget {
  const Scadenze({super.key, this.incorporata = false});

  /// Dentro l'area Pianifica: niente barra del titolo, le azioni stanno in
  /// cima all'elenco.
  final bool incorporata;

  @override
  State<Scadenze> createState() => _ScadenzeState();
}

class _ScadenzeState extends State<Scadenze> {
  Stream<List<Scadenza>>? _scadenze;
  Future<List<RicorrenzaProposta>>? _proposte;
  Future<List<ProposteMensilita>>? _mensilita;
  Future<List<PianoRateProposto>>? _rate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _scadenze ??= archivio.scadenze.scadenze();
    _proposte ??= archivio.scadenze.proposte();
    _mensilita ??= archivio.scadenze.proposteMensilita();
    _rate ??= archivio.rate.proposte();
  }

  void _aggiornaProposte() {
    final archivio = Servizi.of(context).archivio;
    final proposte = archivio.scadenze.proposte();
    final mensilita = archivio.scadenze.proposteMensilita();
    final rate = archivio.rate.proposte();
    setState(() {
      _proposte = proposte;
      _mensilita = mensilita;
      _rate = rate;
    });
  }

  /// Interruttore in alto: elenco delle scadenze o calendario col saldo previsto.
  var _calendario = false;

  Future<void> _apri({Scadenza? esistente, RicorrenzaProposta? proposta}) async {
    final salvata = await apriEditorScadenza(context, esistente: esistente, proposta: proposta);
    if (salvata && mounted) _aggiornaProposte();
  }

  @override
  Widget build(BuildContext context) {
    final incorporata = widget.incorporata;
    return NascondiScorrendo(
      builder: (context, nascosto) => Scaffold(
        appBar: incorporata
            ? null
            : AppBar(title: const Text('Scadenze')),
        floatingActionButton: nascosto
            ? null
            : BottoneNuovo(
                heroTag: incorporata ? 'scadenze' : null,
                onPressed: () => _apri(),
                testo: 'Nuova scadenza',
              ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('Elenco'), icon: Icon(Icons.view_list_outlined)),
                      ButtonSegment(
                        value: true,
                        label: Text('Calendario'),
                        icon: Icon(Icons.calendar_month_outlined),
                        tooltip: 'Calendario con il saldo previsto',
                      ),
                    ],
                    selected: {_calendario},
                    onSelectionChanged: (x) => setState(() {
                      _calendario = x.first;
                      // l'elenco torna con un ascolto nuovo: quello di prima si e' chiuso
                      if (!_calendario) _scadenze = Servizi.of(context).archivio.scadenze.scadenze();
                    }),
                  ),
                  const Spacer(),
                  if (!_calendario)
                    IconButton(
                      tooltip: 'Cerca abbonamenti nei movimenti',
                      onPressed: _aggiornaProposte,
                      icon: const Icon(Icons.manage_search),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _calendario
                  ? CalendarioScadenze(oggi: DateTime.now(), incorporato: true)
                  : _elenco(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _elenco() => StreamBuilder<List<Scadenza>>(
      stream: _scadenze,
      builder: (context, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final elenco = s.data!;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            _Riepilogo(elenco),
            const RiquadroAbbonamenti(),
            const RiquadroRate(),
            _PerSettore(elenco),
            FutureBuilder<List<ProposteMensilita>>(
              future: _mensilita,
              builder: (context, p) => p.data == null || p.data!.isEmpty
                  ? const SizedBox.shrink()
                  : _ProposteMensilita(
                      p.data!,
                      onAggiungi: (x) => _apri(proposta: x),
                      onScarta: (x) async {
                        await Servizi.of(context).archivio.scadenze
                            .scartaMensilita(x.stipendioId, x.mensilita.tipo);
                        if (mounted) _aggiornaProposte();
                      },
                    ),
            ),
            FutureBuilder<List<RicorrenzaProposta>>(
              future: _proposte,
              builder: (context, p) => p.data == null || p.data!.isEmpty
                  ? const SizedBox.shrink()
                  : _Proposte(p.data!, onAggiungi: (x) => _apri(proposta: x)),
            ),
            FutureBuilder<List<PianoRateProposto>>(
              future: _rate,
              builder: (context, p) => p.data == null || p.data!.isEmpty
                  ? const SizedBox.shrink()
                  : ProposteRate(
                      p.data!,
                      onAggiungi: (x) async {
                        if (await apriPianoRate(context, proposta: x) && mounted) _aggiornaProposte();
                      },
                    ),
            ),
            if (elenco.isEmpty)
              StatoVuoto(
                icona: Icons.event_outlined,
                testo: 'Nessuna scadenza ancora',
                spiegazione: 'Affitto, bollette, bollo e abbonamenti: l\'app ti mostra quando arrivano '
                    'e quanto pesano ogni mese.',
                azione: 'Aggiungi una scadenza',
                onAzione: () => _apri(),
              )
            else ...[
              _InArrivo(elenco, onTap: (x) => _apri(esistente: x)),
              _Tutte(elenco, onTap: (x) => _apri(esistente: x)),
            ],
          ],
        );
      },
    );
}
