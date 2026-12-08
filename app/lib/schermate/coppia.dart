import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show formattaImportoSemplice;
import '../comune/formati.dart';
import '../dati/coppia.dart';
import '../dati/servizi.dart';
import 'regole_coppia.dart';
import 'resoconto_coppia.dart';

Future<void> apriCoppia(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConteggioCoppia()));

DateTime _oggi() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Frase principale: chi deve quanto a chi.
({String titolo, String? dettaglio}) fraseCoppia(DatiCoppia dati) {
  final p = dati.bilancio.pareggio;
  if (p == null) return (titolo: 'Siete in pari', dettaglio: null);
  final ioDevo = p.da.id == dati.io?.userId;
  return (
    titolo: ioDevo
        ? 'Devi ${euro(p.importoCent)} a ${p.a.nome}'
        : '${p.da.nome} ti deve ${euro(p.importoCent)}',
    dettaglio: ioDevo
        ? 'oppure versa ${euro(p.versamentoComuneCent)} sul conto comune'
        : 'oppure ${p.da.nome} versa ${euro(p.versamentoComuneCent)} sul conto comune',
  );
}

/// Riquadro del cruscotto con il conto di coppia da sempre.
class RiquadroCoppia extends StatefulWidget {
  const RiquadroCoppia({super.key});

  @override
  State<RiquadroCoppia> createState() => _RiquadroCoppiaState();
}

class _RiquadroCoppiaState extends State<RiquadroCoppia> {
  Stream<DatiCoppia?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.coppia.osserva();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DatiCoppia?>(
      stream: _dati,
      builder: (context, s) {
        final dati = s.data;
        if (dati == null || !dati.completa) return const SizedBox.shrink();
        final frase = fraseCoppia(dati);
        final daAttribuire = dati.bilancio.daAttribuire.length;
        return Card(
          child: ListTile(
            leading: const Icon(Icons.balance),
            title: Text('Spese di coppia · ${frase.titolo}'),
            subtitle: Text(
              [
                ?frase.dettaglio,
                if (daAttribuire > 0)
                  '$daAttribuire ${daAttribuire == 1 ? 'entrata' : 'entrate'} da attribuire',
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => apriCoppia(context),
          ),
        );
      },
    );
  }
}

/// Chi ha messo quanto nei soldi comuni e chi deve quanto all'altro.
class ConteggioCoppia extends StatefulWidget {
  const ConteggioCoppia({super.key});

  @override
  State<ConteggioCoppia> createState() => _ConteggioCoppiaState();
}

enum _Periodo { tutto, questoMese, meseScorso, treMesi }

class _ConteggioCoppiaState extends State<ConteggioCoppia> {
  _Periodo _periodo = _Periodo.tutto;
  Stream<DatiCoppia?>? _dati;

  static const _nomiPeriodo = {
    _Periodo.tutto: 'Da sempre',
    _Periodo.questoMese: 'Questo mese',
    _Periodo.meseScorso: 'Mese scorso',
    _Periodo.treMesi: '3 mesi',
  };

  void _carica() {
    final o = _oggi();
    final (DateTime? dal, DateTime? al) = switch (_periodo) {
      _Periodo.tutto => (null, null),
      _Periodo.questoMese => (DateTime(o.year, o.month), null),
      _Periodo.meseScorso => (DateTime(o.year, o.month - 1), DateTime(o.year, o.month, 0)),
      _Periodo.treMesi => (DateTime(o.year, o.month - 2), null),
    };
    _dati = Servizi.of(context).archivio.coppia.osserva(dal: dal, al: al);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dati == null) _carica();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spese di coppia'),
        actions: [
          IconButton(
            tooltip: 'Resoconto del mese',
            onPressed: () => apriResocontoCoppia(context),
            icon: const Icon(Icons.summarize_outlined),
          ),
        ],
      ),
      body: StreamBuilder<DatiCoppia?>(
        stream: _dati,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting && !s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final dati = s.data;
          if (dati == null) {
            return const _Messaggio('Crea lo spazio di coppia dal Cruscotto per dividere le spese.');
          }
          if (!dati.completa) {
            return const _Messaggio(
              'Invita l\'altra persona dal Profilo: la divisione delle spese serve quando siete in due.',
            );
          }
          return _contenuto(context, dati);
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final dati = await Servizi.of(context).archivio.coppia.calcola();
          if (dati != null && dati.completa && context.mounted) await _nuovaVoce(context, dati);
        },
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi'),
      ),
    );
  }

  Widget _contenuto(BuildContext context, DatiCoppia dati) {
    final testo = Theme.of(context).textTheme;
    final b = dati.bilancio;
    final frase = fraseCoppia(dati);
    final p = b.pareggio;
    final senzaNome = dati.membri.any((m) => m.nomeBanca == null || m.nomeBanca!.trim().isEmpty);
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        SegmentedButton<_Periodo>(
          segments: [for (final e in _nomiPeriodo.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {_periodo},
          onSelectionChanged: (v) => setState(() {
            _periodo = v.first;
            _carica();
          }),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(frase.titolo, style: testo.headlineSmall),
                if (frase.dettaglio != null) Text(frase.dettaglio!, style: testo.bodyMedium),
                const SizedBox(height: 12),
                for (final persona in b.persone)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${persona.nome}: ${persona.nome == 'Tu' ? 'hai' : 'ha'} messo ${euro(b.messoDa(persona.id))}, '
                      'quota ${(persona.quota * 100).round()}% = ${euro(b.quotaDi(persona.id))}',
                      style: cifre,
                    ),
                  ),
                if (p != null) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _segnaPareggio(context, dati, p),
                    icon: const Icon(Icons.handshake_outlined),
                    label: Text(
                      '${p.da.nome == 'Tu' ? 'Ho pagato' : '${p.da.nome} ha pagato'} ${euro(p.importoCent)}',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (senzaNome) _Nomi(dati: dati),
        if (b.daAttribuire.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Entrate del conto comune da attribuire', style: testo.titleMedium),
          Text('Chi le ha versate? Quelle non attribuite non contano.', style: testo.bodySmall),
          for (final m in b.daAttribuire.take(20))
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.descrizione.isEmpty ? 'Entrata' : m.descrizione,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text('${dataBreve(m.data)} · ${euro(m.importoCent)}', style: testo.bodySmall),
                        ],
                      ),
                    ),
                    for (final membro in dati.membri)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: OutlinedButton(
                          onPressed: () =>
                              Servizi.of(context).archivio.coppia.attribuisci(m.id, membro.userId),
                          child: Text(membro.nome),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 8),
        Text('Cosa conta', style: testo.titleMedium),
        if (b.contributi.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Ancora niente: i versamenti sul conto comune si riconoscono dal nome nei bonifici. '
              'Le spese di coppia pagate con un conto personale si segnano dalla scheda del movimento '
              'o da sole, con le regole qui sotto.',
            ),
          ),
        for (final c in b.contributi.take(60)) _RigaContributo(contributo: c, dati: dati),
        const SizedBox(height: 16),
        RegoleCoppia(spaceId: dati.spaceId),
        _Impostazioni(dati: dati),
      ],
    );
  }

  Future<void> _segnaPareggio(BuildContext context, DatiCoppia dati, Pareggio p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Segnare il pareggio?'),
        content: Text(
          '${p.da.nome == 'Tu' ? 'Hai dato' : '${p.da.nome} ha dato'} ${euro(p.importoCent)} '
          '${p.a.nome == 'Tu' ? 'a te' : 'a ${p.a.nome}'} direttamente (non sul conto comune). '
          'Se invece versate sul conto comune, il versamento conta da solo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Segna')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await Servizi.of(context).archivio.coppia.aggiungiVoce(
      spaceId: dati.spaceId,
      tipo: 'pareggio',
      userId: p.da.id,
      versoUserId: p.a.id,
      importoCent: p.importoCent,
      data: _oggi(),
      descrizione: 'Pareggio',
    );
  }
}

class _Messaggio extends StatelessWidget {
  const _Messaggio(this.testo);
  final String testo;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(testo, textAlign: TextAlign.center),
    ),
  );
}

const _etichetteContributo = {
  TipoContributo.versamento: 'Versamento sul conto comune',
  TipoContributo.prelievo: 'Prelievo dal conto comune',
  TipoContributo.spesaCondivisa: 'Spesa di coppia pagata col proprio conto',
  TipoContributo.spesaPersonale: 'Spesa personale col conto comune',
  TipoContributo.pareggioDato: 'Pareggio dato',
  TipoContributo.pareggioRicevuto: 'Pareggio ricevuto',
};

class _RigaContributo extends StatelessWidget {
  const _RigaContributo({required this.contributo, required this.dati});
  final Contributo contributo;
  final DatiCoppia dati;

  bool get _voce => const {
    TipoContributo.spesaCondivisa,
    TipoContributo.spesaPersonale,
    TipoContributo.pareggioDato,
    TipoContributo.pareggioRicevuto,
  }.contains(contributo.tipo);

  @override
  Widget build(BuildContext context) {
    final c = contributo;
    final segno = c.importoCent > 0 ? '+' : '';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text('${dati.nomeDi(c.personaId)} · ${_etichetteContributo[c.tipo]}'),
      subtitle: Text(
        [dataBreve(c.data), if (c.descrizione.isNotEmpty) c.descrizione].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$segno${euro(c.importoCent)}',
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (_voce && c.tipo != TipoContributo.pareggioRicevuto)
            IconButton(
              tooltip: 'Elimina',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => Servizi.of(context).archivio.coppia.eliminaVoce(c.origineId),
            ),
        ],
      ),
    );
  }
}

/// Come compare ciascuno nei bonifici: serve a riconoscere versamenti e prelievi.
class _Nomi extends StatelessWidget {
  const _Nomi({required this.dati});
  final DatiCoppia dati;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: ListTile(
      leading: const Icon(Icons.badge_outlined),
      title: const Text('Come vi chiamate nei bonifici?'),
      subtitle: const Text(
        'Indica il nome con cui ciascuno compare nei trasferimenti sul conto comune: '
        'così i versamenti si riconoscono da soli.',
      ),
      trailing: TextButton(onPressed: () => modificaNomi(context, dati), child: const Text('Indica')),
    ),
  );
}

Future<void> modificaNomi(BuildContext context, DatiCoppia dati) async {
  final controlli = {for (final m in dati.membri) m.id: TextEditingController(text: m.nomeBanca ?? '')};
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: const Text('Nomi nei bonifici'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in dati.membri) ...[
                  TextField(
                    key: ValueKey('nome-${m.userId}'),
                    controller: controlli[m.id],
                    decoration: InputDecoration(
                      labelText: m.io ? 'Il tuo nome nei bonifici' : 'Nome dell\'altra persona',
                    ),
                    textCapitalization: TextCapitalization.characters,
                  ),
                  const SizedBox(height: 8),
                ],
                if (dati.nomiBonifici.isNotEmpty) ...[
                  Text('Compaiono sul conto comune:', style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final n in dati.nomiBonifici)
                        ActionChip(
                          label: Text(n),
                          onPressed: () => aggiorna(() {
                            // riempie il primo campo vuoto
                            final vuoto = controlli.values.where((c) => c.text.trim().isEmpty).firstOrNull;
                            (vuoto ?? controlli.values.last).text = n;
                          }),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salva')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final coppia = Servizi.of(context).archivio.coppia;
  for (final m in dati.membri) {
    final nuovo = controlli[m.id]!.text.trim();
    if (nuovo != (m.nomeBanca ?? '')) await coppia.impostaMembro(dati, m, nomeBanca: nuovo);
  }
}

class _Impostazioni extends StatefulWidget {
  const _Impostazioni({required this.dati});
  final DatiCoppia dati;

  @override
  State<_Impostazioni> createState() => _ImpostazioniState();
}

class _ImpostazioniState extends State<_Impostazioni> {
  double? _quota;

  @override
  Widget build(BuildContext context) {
    final dati = widget.dati;
    final io = dati.io!;
    final altro = dati.altro!;
    final attuale = dati.bilancio.persone.firstWhere((p) => p.id == io.userId).quota * 100;
    final quota = _quota ?? attuale;
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.tune),
        title: const Text('Quote e nomi'),
        subtitle: Text('Tu ${quota.round()}% · ${altro.nome} ${(100 - quota).round()}%'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Slider(
            value: quota.clamp(0, 100),
            max: 100,
            divisions: 20,
            label: '${quota.round()}%',
            onChanged: (v) => setState(() => _quota = v),
            onChangeEnd: (v) => Servizi.of(context).archivio.coppia.impostaMembro(dati, io, quota: v),
          ),
          const Text(
            'La quota è la parte delle spese comuni che spetta a ciascuno: 50% a testa, '
            'oppure in proporzione agli stipendi.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => quoteDaStipendi(context, dati),
              icon: const Icon(Icons.balance_outlined),
              label: const Text('Calcola in base agli stipendi'),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Nomi nei bonifici'),
            subtitle: Text(
              dati.membri.map((m) => '${m.io ? 'Tu' : 'Altra persona'}: ${m.nomeBanca ?? '—'}').join(' · '),
            ),
            trailing: TextButton(onPressed: () => modificaNomi(context, dati), child: const Text('Modifica')),
          ),
        ],
      ),
    );
  }
}

/// Voce aggiunta a mano: spesa di coppia, spesa personale o pareggio.
Future<void> _nuovaVoce(BuildContext context, DatiCoppia dati) async {
  var tipo = 'spesa_condivisa';
  var chi = dati.io!.userId;
  final importo = TextEditingController();
  final descrizione = TextEditingController();
  var giorno = _oggi();
  String? errore;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: const Text('Nuova voce di coppia'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: tipo,
                decoration: const InputDecoration(labelText: 'Cosa'),
                items: const [
                  DropdownMenuItem(
                    value: 'spesa_condivisa',
                    child: Text('Spesa di coppia pagata da una persona'),
                  ),
                  DropdownMenuItem(
                    value: 'spesa_personale',
                    child: Text('Spesa personale pagata col conto comune'),
                  ),
                  DropdownMenuItem(value: 'pareggio', child: Text('Soldi dati all\'altra persona')),
                ],
                onChanged: (v) => aggiorna(() => tipo = v ?? tipo),
              ),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: chi,
                decoration: InputDecoration(
                  labelText: tipo == 'spesa_personale' ? 'Di chi' : 'Chi ha pagato',
                ),
                items: [for (final m in dati.membri) DropdownMenuItem(value: m.userId, child: Text(m.nome))],
                onChanged: (v) => aggiorna(() => chi = v ?? chi),
              ),
              TextField(
                controller: importo,
                decoration: InputDecoration(labelText: 'Importo (€)', errorText: errore),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
              TextField(
                controller: descrizione,
                decoration: const InputDecoration(labelText: 'Descrizione'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('Data: ${data(giorno)}')),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: giorno,
                        firstDate: DateTime(2020),
                        lastDate: _oggi(),
                      );
                      if (d != null) aggiorna(() => giorno = d);
                    },
                    child: const Text('Cambia'),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              try {
                if (centesimiDaTesto(importo.text).abs() == 0) throw const FormatException('zero');
                Navigator.pop(context, true);
              } on FormatException {
                aggiorna(() => errore = 'Scrivi un importo, es. 25,50');
              }
            },
            child: const Text('Salva'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final altro = dati.membri.firstWhere((m) => m.userId != chi);
  await Servizi.of(context).archivio.coppia.aggiungiVoce(
    spaceId: dati.spaceId,
    tipo: tipo,
    userId: chi,
    versoUserId: tipo == 'pareggio' ? altro.userId : null,
    importoCent: centesimiDaTesto(importo.text).abs(),
    data: giorno,
    descrizione: descrizione.text.trim().isEmpty ? null : descrizione.text.trim(),
  );
}

/// Quote in proporzione ai redditi netti: il proprio e' proposto dalle entrate
/// degli ultimi mesi, quello dell'altra persona lo si scrive. I redditi non
/// vengono salvati: resta solo la percentuale.
Future<void> quoteDaStipendi(BuildContext context, DatiCoppia dati, {DateTime? oggi}) async {
  final archivio = Servizi.of(context).archivio;
  final proposto = await archivio.coppia.redditoMedioMensile(oggi: oggi);
  if (!context.mounted) return;
  final mio = TextEditingController(text: proposto == null ? '' : formattaImportoSemplice(proposto));
  final suo = TextEditingController();
  final altro = dati.altro!;
  int? leggi(TextEditingController c) {
    try {
      return c.text.trim().isEmpty ? null : centesimiDaTesto(c.text);
    } on FormatException {
      return null;
    }
  }

  final quota = await showDialog<double>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) {
        final a = leggi(mio), b = leggi(suo);
        final q = a == null || b == null ? null : quotaDaRedditi(a, b);
        return AlertDialog(
          title: const Text('Quote in base agli stipendi'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: mio,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => aggiorna(() {}),
                  decoration: InputDecoration(
                    labelText: 'Il tuo reddito netto al mese (€)',
                    helperText: proposto == null
                        ? null
                        : 'Proposto dalle tue entrate degli ultimi 3 mesi: correggilo se serve.',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: suo,
                  autofocus: proposto != null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => aggiorna(() {}),
                  decoration: InputDecoration(labelText: 'Reddito netto al mese di ${altro.nome} (€)'),
                ),
                const SizedBox(height: 16),
                Text(
                  q == null
                      ? 'Scrivi i due redditi per vedere le quote.'
                      : 'Tu ${percentualeQuota(q)} · ${altro.nome} ${percentualeQuota(100 - q)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'I redditi non vengono salvati né mandati all\'altra persona: resta solo la percentuale.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
            FilledButton(
              onPressed: q == null ? null : () => Navigator.pop(context, q),
              child: const Text('Usa queste quote'),
            ),
          ],
        );
      },
    ),
  );
  if (quota == null || dati.io == null) return;
  await archivio.coppia.impostaMembro(dati, dati.io!, quota: quota);
}

/// "58%" o "58,3%".
String percentualeQuota(double q) =>
    '${q == q.roundToDouble() ? q.round() : q.toStringAsFixed(1).replaceAll('.', ',')}%';
