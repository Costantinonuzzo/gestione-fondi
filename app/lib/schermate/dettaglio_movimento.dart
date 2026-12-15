import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/coppia.dart';
import '../dati/servizi.dart';
import 'amici.dart';
import 'dividi_movimento.dart';
import 'etichette.dart';
import 'garanzie.dart';
import 'movimenti.dart' show testoInAttesa;
import 'nuovo_movimento.dart';
import 'rate.dart';
import 'scontrini.dart';
import '../comune/blocchi.dart';

/// Tipo di categoria adatto al movimento: le uscite e i rimborsi sono spese.
String tipoCategoriaPer(VoceMovimento m) =>
    m.tipo == 'entrata' || (m.tipo != 'rimborso' && m.importoCent > 0) ? 'entrata' : 'spesa';

/// Scheda di un movimento con la categoria modificabile.
Future<void> apriMovimento(BuildContext context, VoceMovimento m, AlberoCategorie? albero) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _Dettaglio(m: m, albero: albero),
  );
}

/// Il dettaglio di un movimento nel riquadro a destra dell'elenco (PC largo).
/// Resta aperto: dopo un cambio mostra il movimento aggiornato.
class PannelloMovimento extends StatelessWidget {
  const PannelloMovimento({super.key, required this.m, required this.albero, required this.onChiudi});
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final VoidCallback onChiudi;

  @override
  Widget build(BuildContext context) => _NelPannello(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Dettaglio',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              IconButton(tooltip: 'Chiudi il dettaglio', onPressed: onChiudi, icon: const Icon(Icons.close)),
            ],
          ),
        ),
        Expanded(
          child: _Dettaglio(
            // un altro movimento: da capo. Lo stesso aggiornato: resta (le sezioni
            // sotto seguono il movimento da sole, e un cambio a meta' non si perde)
            key: ValueKey(m.id),
            m: m,
            albero: albero,
            // in fondo, spazio per il bottone Aggiungi che sta sopra il riquadro
            spazioSotto: 96,
          ),
        ),
      ],
    ),
  );
}

/// Segna che il dettaglio sta nel riquadro a destra e non in un foglio da chiudere.
class _NelPannello extends InheritedWidget {
  const _NelPannello({required super.child});

  @override
  bool updateShouldNotify(_NelPannello oldWidget) => false;
}

/// Come chiudere il dettaglio dopo un cambio: il foglio si chiude, il riquadro
/// resta (si aggiorna da solo). Va preso prima delle attese.
VoidCallback _chiusura(BuildContext context) {
  if (context.getInheritedWidgetOfExactType<_NelPannello>() != null) return () {};
  final navigatore = Navigator.of(context);
  return () => navigatore.pop();
}

/// Trasferimenti col conto deposito o col salvadanaio legati a questo conto:
/// un tocco crea l'altra gamba e insegna il testo per i prossimi.
class _ConSottoconto extends StatefulWidget {
  const _ConSottoconto({super.key, required this.m});
  final VoceMovimento m;

  @override
  State<_ConSottoconto> createState() => _ConSottocontoState();
}

class _ConSottocontoState extends State<_ConSottoconto> {
  Future<(List<Sottoconto>, String?)>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sottoconti = Servizi.of(context).archivio.sottoconti;
    _dati ??= () async {
      final elenco = await sottoconti.elenco(contoPadreId: widget.m.accountId);
      return (elenco, await sottoconti.nomeAltraGamba(widget.m));
    }();
  }

  Future<void> _segna(Sottoconto s) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    _chiusura(context)();
    try {
      final altri = await archivio.sottoconti.segnaTrasferimento(widget.m, s);
      messaggi.showSnackBar(
        SnackBar(
          content: Text(
            'Trasferimento con ${s.nome}: aggiornato anche il suo saldo. '
            '${altri == 0 ? 'I prossimi uguali andranno da soli.' : 'Collegati anche altri $altri movimenti uguali.'}',
          ),
        ),
      );
    } on StateError catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _dati,
    builder: (context, s) {
      final (sottoconti, altro) = s.data ?? (const <Sottoconto>[], null);
      if (altro != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('Trasferimento con $altro: il suo saldo si aggiorna da solo.'),
        );
      }
      if (widget.m.girocontoId != null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final x in sottoconti)
            TextButton.icon(
              onPressed: () => _segna(x),
              icon: const Icon(Icons.savings_outlined),
              label: Text(
                widget.m.importoCent < 0 ? 'È un versamento su ${x.nome}' : 'È un prelievo da ${x.nome}',
              ),
            ),
        ],
      );
    },
  );
}

class _Dettaglio extends StatelessWidget {
  const _Dettaglio({super.key, required this.m, required this.albero, this.spazioSotto = 24});
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final double spazioSotto;

  static const _tipi = {
    'uscita': 'Uscita',
    'entrata': 'Entrata',
    'giroconto': 'Trasferimento interno (giroconto)',
    'rimborso': 'Rimborso',
  };

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final categoria = m.categoryId == null || albero == null ? null : albero!.nomeCompleto(m.categoryId!);
    final scontrini = Servizi.of(context).scontrini;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 0, 24, spazioSotto),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione, style: testo.titleLarge),
          const SizedBox(height: 4),
          Text(
            euro(m.importoCent),
            style: testo.headlineSmall?.copyWith(
              color: coloreImporto(context, m.importoCent, neutro: m.giroconto),
            ),
          ),
          if (m.inAttesa) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.hourglass_top, size: 20, color: schema.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(child: Text(testoInAttesa, style: testo.bodyMedium)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          _Voce('Data', data(m.data)),
          _Voce('Conto', m.conto),
          _Voce('Tipo', _tipi[m.tipo] ?? m.tipo),
          if (m.note != null && m.note!.isNotEmpty) _Voce('Descrizione della banca', m.note!),
          const Divider(height: 24),
          if (m.giroconto)
            const Text(
              'I trasferimenti interni spostano denaro tra i vostri conti o in contanti: '
              'non hanno categoria e non contano come spese o entrate.',
            )
          else if (m.numeroSplit > 1)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.call_split),
              title: Text('Diviso su più categorie: ${m.categorie}'),
              trailing: albero == null
                  ? null
                  : FilledButton.tonal(onPressed: () => _dividi(context), child: const Text('Modifica')),
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: albero == null
                  ? const Icon(Icons.label_outline)
                  : Icon(iconaCategoria(albero!, m.categoryId)),
              title: Text(categoria ?? (m.categorie.isEmpty ? 'Da categorizzare' : m.categorie)),
              subtitle: m.daCategorizzare ? const Text('Da rivedere') : null,
              trailing: FilledButton.tonal(onPressed: () => _cambia(context), child: const Text('Cambia')),
            ),
          if (!m.giroconto && m.numeroSplit <= 1 && albero != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _dividi(context),
                icon: const Icon(Icons.call_split),
                label: const Text('Dividi su più categorie'),
              ),
            ),
          if (m.tipo != 'rimborso')
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _trasferimento(context),
                icon: Icon(m.giroconto ? Icons.undo : Icons.swap_horiz),
                label: Text(
                  m.giroconto
                      ? 'Non è un trasferimento: torna ${m.importoCent > 0 ? 'entrata' : 'spesa'}'
                      : 'È un trasferimento interno (tra miei conti o in contanti)',
                ),
              ),
            ),
          if (m.tipo != 'rimborso') _ConSottoconto(key: ValueKey('${m.tipo}|${m.girocontoId}'), m: m),
          if (m.manuale)
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    _chiusura(context)();
                    unawaited(apriModificaMovimento(context, m));
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Modifica importo, data o descrizione'),
                ),
              ],
            ),
          if (!m.giroconto && m.importoCent < 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final messaggi = ScaffoldMessenger.of(context);
                  if (await apriNuovoPrestito(context, movimento: m)) {
                    messaggi.showSnackBar(
                      const SnackBar(content: Text('Segnato in Amici e rimborsi')),
                    );
                  }
                },
                icon: const Icon(Icons.people_alt_outlined),
                label: const Text('Qualcuno ti deve una parte'),
              ),
            ),
          if (!m.giroconto && m.importoCent < 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final messaggi = ScaffoldMessenger.of(context);
                  if (await apriNuovoPrestito(context, movimento: m, rimborso: true)) {
                    messaggi.showSnackBar(
                      const SnackBar(content: Text('Segnato in Amici e rimborsi')),
                    );
                  }
                },
                icon: const Icon(Icons.assignment_return_outlined),
                label: const Text('Aspetto un rimborso (reso, nota spese...)'),
              ),
            ),
          if (!m.giroconto && m.importoCent < 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final messaggi = ScaffoldMessenger.of(context);
                  if (await apriPianoRate(context, movimento: m)) {
                    messaggi.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Salvato tra le scadenze: le rate che restano entrano nella previsione',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.credit_score_outlined),
                label: const Text('È un acquisto a rate (Klarna, Scalapay, PayPal...)'),
              ),
            ),
          if (!m.giroconto && m.importoCent < 0) SezioneGaranzia(m: m),
          _SezioneCoppia(m: m),
          const SizedBox(height: 16),
          SezioneEtichette(m: m),
          if (scontrini != null) ...[
            const SizedBox(height: 16),
            SezioneScontrini(m: m, scontrini: scontrini),
          ],
        ],
      ),
    );
  }

  Future<void> _dividi(BuildContext context) async {
    final messaggi = ScaffoldMessenger.of(context);
    final chiudi = _chiusura(context);
    final fatto = await apriDivisione(context, m, albero!);
    if (fatto != true) return;
    chiudi();
    messaggi.showSnackBar(const SnackBar(content: Text('Movimento diviso su più categorie')));
  }

  Future<void> _trasferimento(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final chiudi = _chiusura(context);
    final diventa = !m.giroconto;
    await archivio.segnaTrasferimento(m, trasferimento: diventa);
    if (!context.mounted) return;
    chiudi();
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          diventa
              ? 'Segnato come trasferimento interno: non conta più come spesa o entrata'
              : 'Non è più un trasferimento: scegli la categoria',
        ),
      ),
    );
  }

  Future<void> _cambia(BuildContext context) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final chiudi = _chiusura(context);
    final scelta = await scegliCategoria(context, tipo: tipoCategoriaPer(m), attuale: m.categoryId);
    if (scelta == null || !context.mounted) return;
    try {
      await archivio.assegnaCategoria(m, scelta.id);
    } on StateError catch (e) {
      messaggi.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!context.mounted) return;
    final testo = await _chiediSimili(context, archivio, scelta);
    chiudi();
    if (testo == null) {
      messaggi.showSnackBar(SnackBar(content: Text('Categoria: ${scelta.nome}')));
      return;
    }
    final esito = await archivio.creaRegolaEApplica(
      spaceId: m.spaceId,
      testo: testo,
      categoryId: scelta.id,
      tipoCategoria: scelta.tipo,
    );
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          esito.aggiornati == 0
              ? 'Regola salvata: i prossimi import useranno "${scelta.nome}" per "$testo".'
              : 'Categoria "${scelta.nome}" assegnata ad altri ${esito.aggiornati} movimenti. '
                    'I prossimi import la useranno da soli.',
        ),
      ),
    );
  }

  /// Chiede se applicare la categoria anche ai movimenti simili.
  /// Restituisce il testo della regola, o null per "solo questo".
  Future<String?> _chiediSimili(BuildContext context, Archivio archivio, Categoria scelta) {
    return showDialog<String>(
      context: context,
      builder: (_) => _DialogoSimili(
        archivio: archivio,
        testoIniziale: m.descrizione,
        categoria: scelta,
        spaceId: m.spaceId,
      ),
    );
  }
}

class _DialogoSimili extends StatefulWidget {
  const _DialogoSimili({
    required this.archivio,
    required this.testoIniziale,
    required this.categoria,
    required this.spaceId,
  });
  final Archivio archivio;
  final String testoIniziale;
  final Categoria categoria;
  final String spaceId;

  @override
  State<_DialogoSimili> createState() => _DialogoSimiliState();
}

class _DialogoSimiliState extends State<_DialogoSimili> {
  late final _testo = TextEditingController(text: widget.testoIniziale);
  int? _quanti;
  Timer? _attesa;

  @override
  void initState() {
    super.initState();
    _conta();
  }

  @override
  void dispose() {
    _attesa?.cancel();
    super.dispose();
  }

  Future<void> _conta() async {
    final regola = Regola(
      id: '',
      spaceId: widget.spaceId,
      nome: '',
      testi: [_testo.text],
      verso: VersoRegola.perTipoCategoria(widget.categoria.tipo),
      categoryId: widget.categoria.id,
    );
    final n = regola.testi.isEmpty ? 0 : (await widget.archivio.simili(regola)).length;
    if (mounted) setState(() => _quanti = n);
  }

  @override
  Widget build(BuildContext context) {
    final valido = normalizzaTesto(_testo.text).length >= 2;
    return AlertDialog(
      title: const Text('Anche per i movimenti simili?'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'I movimenti che contengono questo testo andranno in "${widget.categoria.nome}", '
              'anche quelli dei prossimi import. Puoi accorciarlo (es. solo "google").',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _testo,
              decoration: const InputDecoration(labelText: 'Contiene'),
              onChanged: (_) {
                setState(() {});
                _attesa?.cancel();
                _attesa = Timer(const Duration(milliseconds: 300), _conta);
              },
            ),
            const SizedBox(height: 8),
            Text(
              _quanti == null
                  ? ' '
                  : _quanti == 0
                  ? 'Nessun altro movimento da categorizzare corrisponde ora.'
                  : 'Altri $_quanti movimenti da categorizzare corrispondono.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Solo questo')),
        FilledButton(
          onPressed: valido ? () => Navigator.pop(context, _testo.text.trim()) : null,
          child: const Text('Applica e ricorda'),
        ),
      ],
    );
  }
}

class _Voce extends StatelessWidget {
  const _Voce(this.etichetta, this.valore);
  final String etichetta;
  final String valore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 170, child: Text(etichetta, style: Theme.of(context).textTheme.labelMedium)),
        Expanded(child: Text(valore)),
      ],
    ),
  );
}

/// Divisione di coppia del movimento: spesa di coppia pagata da te, spesa
/// personale col conto comune, o chi ha versato un'entrata del conto comune.
class _SezioneCoppia extends StatefulWidget {
  const _SezioneCoppia({required this.m});
  final VoceMovimento m;

  @override
  State<_SezioneCoppia> createState() => _SezioneCoppiaState();
}

class _SezioneCoppiaState extends State<_SezioneCoppia> {
  Future<({DatiCoppia dati, bool comune})?>? _contesto;
  Stream<VoceDelMovimento?>? _voce;
  Stream<String?>? _versatoDa;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final coppia = Servizi.of(context).archivio.coppia;
    _contesto ??= coppia.contesto(widget.m.spaceId);
    _voce ??= coppia.voceDi(widget.m.id);
    _versatoDa ??= coppia.versatoDa(widget.m.id);
  }

  Future<void> _imposta(DatiCoppia dati, VoceDelMovimento? attuale, String tipo, String? userId) async {
    final coppia = Servizi.of(context).archivio.coppia;
    if (attuale != null) await coppia.eliminaVoce(attuale.id);
    if (userId == null) return;
    await coppia.aggiungiVoce(
      spaceId: dati.spaceId,
      tipo: tipo,
      userId: userId,
      importoCent: widget.m.importoCent.abs(),
      data: widget.m.data,
      descrizione: widget.m.descrizione,
      transactionId: widget.m.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return FutureBuilder<({DatiCoppia dati, bool comune})?>(
      future: _contesto,
      builder: (context, s) {
        final c = s.data;
        if (c == null || m.giroconto && !c.comune) return const SizedBox.shrink();
        final dati = c.dati;
        final altro = dati.altro!;
        final uscita = m.importoCent < 0 && (m.tipo == 'uscita' || m.tipo == 'rimborso');
        final entrata = m.importoCent > 0 && (m.tipo == 'entrata' || m.tipo == 'giroconto');
        if (!uscita && !(c.comune && entrata)) return const SizedBox.shrink();

        final Widget contenuto;
        if (!c.comune) {
          contenuto = StreamBuilder<VoceDelMovimento?>(
            stream: _voce,
            builder: (context, v) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: v.data?.tipo == 'spesa_condivisa',
              title: const Text('Spesa di coppia'),
              subtitle: Text(
                'L\'hai pagata tu anche per ${altro.nome}: nella divisione conta come tuo versamento.',
              ),
              onChanged: (on) => _imposta(dati, v.data, 'spesa_condivisa', on ? dati.io!.userId : null),
            ),
          );
        } else if (uscita) {
          contenuto = StreamBuilder<VoceDelMovimento?>(
            stream: _voce,
            builder: (context, v) {
              final scelto = v.data?.tipo == 'spesa_personale' ? v.data!.userId : '';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Di chi è questa spesa?'),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(value: '', label: Text('Comune')),
                      for (final p in dati.membri)
                        ButtonSegment(value: p.userId, label: Text(p.io ? 'Tua' : p.nome)),
                    ],
                    selected: {scelto},
                    onSelectionChanged: (x) =>
                        _imposta(dati, v.data, 'spesa_personale', x.first.isEmpty ? null : x.first),
                  ),
                ],
              );
            },
          );
        } else {
          contenuto = StreamBuilder<String?>(
            stream: _versatoDa,
            builder: (context, v) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Chi ha versato questi soldi sul conto comune?'),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: '', label: Text('Automatico')),
                    for (final p in dati.membri) ButtonSegment(value: p.userId, label: Text(p.nome)),
                  ],
                  selected: {v.data ?? ''},
                  onSelectionChanged: (x) =>
                      Servizi.of(context).archivio.coppia.attribuisci(m.id, x.first.isEmpty ? null : x.first),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Divisione di coppia', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              contenuto,
            ],
          ),
        );
      },
    );
  }
}
