import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show apriConto, formattaImportoSemplice;
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/contanti.dart';
import '../dati/servizi.dart';
import 'amici.dart' show apriAmici;
import 'dettaglio_movimento.dart' show apriMovimento;
import 'nuovo_movimento.dart';

const _cifre = [FontFeature.tabularFigures()];

int? _cent(String testo) {
  try {
    final v = centesimiDaTesto(testo).abs();
    return v == 0 ? null : v;
  } on FormatException {
    return null;
  }
}

DateTime _oggi() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

Future<DateTime?> _scegliData(BuildContext context, DateTime attuale, {String? aiuto}) => showDatePicker(
  context: context,
  initialDate: attuale,
  firstDate: DateTime(2000),
  lastDate: DateTime(_oggi().year + 2, 12, 31),
  helpText: aiuto,
);

/// Apre la pagina dei contanti del conto [contoId] (un conto "contanti").
Future<void> apriContanti(BuildContext context, String contoId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaContanti(contoId: contoId)));

/// Quanto c'e' nel portafoglio, prelievi, entrate e uscite in contanti,
/// prestiti dati o ricevuti a mano con i resi, e gli ultimi movimenti.
class PaginaContanti extends StatefulWidget {
  const PaginaContanti({super.key, required this.contoId});
  final String contoId;

  @override
  State<PaginaContanti> createState() => _PaginaContantiState();
}

class _PaginaContantiState extends State<PaginaContanti> {
  Stream<QuadroContanti?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.contanti.osservaQuadro(widget.contoId);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuadroContanti?>(
    stream: _dati,
    builder: (context, s) {
      final q = s.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(q?.nome ?? 'Contanti'),
          actions: [
            if (q != null)
              IconButton(
                tooltip: 'Ho contato i contanti',
                icon: const Icon(Icons.calculate_outlined),
                onPressed: () => _conteggio(context, q),
              ),
            if (q != null)
              IconButton(
                tooltip: 'Modifica conto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final archivio = Servizi.of(context).archivio;
                  final conto = (await archivio.conti().first).where((c) => c.id == q.contoId).firstOrNull;
                  if (conto != null && context.mounted) await apriConto(context, conto);
                },
              ),
          ],
        ),
        body: switch ((s.connectionState, q)) {
          (_, final q?) => Larghezza(
            massima: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: _contenuto(context, q),
            ),
          ),
          (ConnectionState.waiting, _) => const Center(child: CircularProgressIndicator()),
          _ => const Center(child: Text('Questo conto non c\'è più.')),
        },
      );
    },
  );

  List<Widget> _contenuto(BuildContext context, QuadroContanti q) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final mese = nomeMese(DateTime.now().month).toLowerCase();
    final nessunReso = q.prestiti.isEmpty && q.altriPrestiti.isEmpty;
    return [
      Text('Contanti disponibili', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
      Text(
        euro(q.saldoCent),
        style: testo.displaySmall?.copyWith(
          fontFeatures: _cifre,
          color: q.saldoCent < 0 ? schema.error : null,
        ),
      ),
      if (q.saldoCent < 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Il saldo è sotto zero: manca un prelievo o un\'entrata. Con "Ho contato i contanti" '
            'lo riporti a quello che hai davvero.',
            style: testo.bodySmall,
          ),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.tonalIcon(
            onPressed: q.altriConti.isEmpty ? null : () => _prelievo(context, q),
            icon: const Icon(Icons.local_atm_outlined),
            label: const Text('Prelievo'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => apriNuovoMovimento(context, tipo: TipoInserimento.entrata, contoId: q.contoId),
            icon: const Icon(Icons.add),
            label: const Text('Entrata'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => apriNuovoMovimento(context, tipo: TipoInserimento.spesa, contoId: q.contoId),
            icon: const Icon(Icons.remove),
            label: const Text('Uscita'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => _prestito(context, q),
            icon: const Icon(Icons.handshake_outlined),
            label: const Text('Prestito'),
          ),
          FilledButton.tonalIcon(
            onPressed: nessunReso ? null : () => _reso(context, q),
            icon: const Icon(Icons.replay),
            label: const Text('Reso'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _Dato(
            titolo: 'Entrate di $mese',
            valore: euro(q.entrateMeseCent + q.prelieviMeseCent),
            nota: q.prelieviMeseCent > 0 ? 'di cui prelievi ${euro(q.prelieviMeseCent)}' : null,
          ),
          _Dato(titolo: 'Uscite di $mese', valore: euro(q.usciteMeseCent)),
          if (q.prestatiCent > 0)
            _Dato(
              titolo: 'Prestati in contanti',
              valore: euro(q.prestatiCent),
              nota: 'devono ancora tornare',
            ),
          if (q.ricevutiCent > 0)
            _Dato(titolo: 'Ricevuti in prestito', valore: euro(q.ricevutiCent), nota: 'da restituire'),
        ],
      ),
      const SizedBox(height: 20),
      Text('Prestiti in contanti', style: testo.titleMedium),
      const SizedBox(height: 4),
      if (q.prestiti.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'Nessun prestito in contanti aperto. Con "Prestito" segni i soldi dati (o ricevuti) a mano: '
              'escono dal portafoglio senza contare come spesa e finiscono anche in Amici e rimborsi. '
              'Quando tornano, "Reso" li rimette dentro.',
              style: testo.bodyMedium,
            ),
          ),
        )
      else
        for (final p in q.prestiti) _RigaPrestito(p: p, onTap: () => _azioniPrestito(context, q, p)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => apriAmici(context),
          icon: const Icon(Icons.group_outlined),
          label: const Text('Amici e rimborsi'),
        ),
      ),
      const SizedBox(height: 12),
      Text('Ultimi movimenti in contanti', style: testo.titleMedium),
      const SizedBox(height: 4),
      if (q.movimenti.isEmpty)
        Text('Ancora nessun movimento su questo conto.', style: testo.bodyMedium)
      else
        Card(
          child: Column(
            children: [
              for (final m in q.movimenti) _RigaMovimento(m: m, onTap: () => _apriMovimento(context, m)),
            ],
          ),
        ),
      const SizedBox(height: 12),
      Text(
        'I contanti contano nel saldo disponibile e in "Quanto posso spendere". Un prelievo è un '
        'trasferimento dal conto al portafoglio, non una spesa: la spesa la segni quando li usi.',
        style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
      ),
    ];
  }

  Future<void> _apriMovimento(BuildContext context, MovimentoContanti m) async {
    final archivio = Servizi.of(context).archivio;
    final voce = await archivio.movimento(m.id);
    if (voce == null || !context.mounted) return;
    final albero = await archivio.categorie().first;
    if (!context.mounted) return;
    await apriMovimento(context, voce, albero);
  }

  Future<void> _prelievo(BuildContext context, QuadroContanti q) async {
    final messaggi = ScaffoldMessenger.of(context);
    final archivio = Servizi.of(context).archivio;
    final esito = await showDialog<({String da, int cent, DateTime data})>(
      context: context,
      builder: (_) => _DialogoPrelievo(q: q),
    );
    if (esito == null) return;
    await archivio.contanti.prelievo(
      contoId: q.contoId,
      daContoId: esito.da,
      importoCent: esito.cent,
      data: esito.data,
    );
    messaggi.showSnackBar(SnackBar(content: Text('Prelievo di ${euro(esito.cent)} registrato')));
  }

  Future<void> _prestito(BuildContext context, QuadroContanti q) async {
    final messaggi = ScaffoldMessenger.of(context);
    final archivio = Servizi.of(context).archivio;
    final nomi = await archivio.amici.persone();
    if (!context.mounted) return;
    final esito = await showDialog<_NuovoPrestitoContanti>(
      context: context,
      builder: (_) => _DialogoPrestito(nomi: nomi),
    );
    if (esito == null) return;
    await archivio.contanti.prestito(
      contoId: q.contoId,
      persona: esito.persona,
      importoCent: esito.cent,
      prestato: esito.prestato,
      data: esito.data,
      descrizione: esito.descrizione,
      promemoria: esito.promemoria,
    );
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          esito.prestato
              ? '${euro(esito.cent)} prestati a ${esito.persona}: segnati anche in Amici e rimborsi'
              : '${euro(esito.cent)} ricevuti da ${esito.persona}: segnati anche in Amici e rimborsi',
        ),
      ),
    );
  }

  /// Sceglie il prestito tornato (subito, se e' uno solo) e poi chiede quanto.
  Future<void> _reso(BuildContext context, QuadroContanti q) async {
    final tutti = [...q.prestiti, ...q.altriPrestiti];
    if (tutti.isEmpty) return;
    Prestito? scelto = tutti.length == 1 ? tutti.single : null;
    scelto ??= await showModalBottomSheet<Prestito>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ListTile(title: Text('Quale prestito è tornato?', style: Theme.of(context).textTheme.titleMedium)),
          for (final p in q.prestiti)
            _RigaPrestito(p: p, piatta: true, onTap: () => Navigator.pop(context, p)),
          if (q.altriPrestiti.isNotEmpty) ...[
            ListTile(
              title: Text('Altri prestiti aperti', style: Theme.of(context).textTheme.labelLarge),
              subtitle: const Text(
                'Segnati in Amici e rimborsi, non in contanti: se tornano in contanti li metti qui',
              ),
            ),
            for (final p in q.altriPrestiti)
              _RigaPrestito(p: p, piatta: true, onTap: () => Navigator.pop(context, p)),
          ],
        ],
      ),
    );
    if (scelto == null || !context.mounted) return;
    await _quantoTornato(context, q, scelto);
  }

  Future<void> _quantoTornato(
    BuildContext context,
    QuadroContanti q,
    Prestito p, {
    bool tutto = false,
  }) async {
    final messaggi = ScaffoldMessenger.of(context);
    final archivio = Servizi.of(context).archivio;
    final manca = p.restanteCent.abs();
    final ({int cent, DateTime data})? esito;
    if (tutto) {
      esito = (cent: manca, data: _oggi());
    } else {
      esito = await showDialog<({int cent, DateTime data})>(
        context: context,
        builder: (_) => _DialogoReso(p: p),
      );
    }
    if (esito == null) return;
    await archivio.contanti.reso(contoId: q.contoId, p: p, cent: esito.cent, data: esito.data);
    final chiuso = esito.cent >= manca;
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          p.tiDeve
              ? '${euro(esito.cent)} tornati da ${p.persona.trim()}${chiuso ? ': prestito chiuso' : ''}'
              : '${euro(esito.cent)} restituiti a ${p.persona.trim()}${chiuso ? ': debito chiuso' : ''}',
        ),
      ),
    );
  }

  Future<void> _azioniPrestito(BuildContext context, QuadroContanti q, Prestito p) async {
    final azione = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ListTile(
            title: Text(p.persona.trim(), style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text(
              '${p.tiDeve ? 'Ti deve' : 'Gli devi'} ancora ${euro(p.restanteCent.abs())}'
              '${p.descrizione == null || p.descrizione!.trim().isEmpty ? '' : ' · ${p.descrizione!.trim()}'}',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.done_all),
            title: Text(p.tiDeve ? 'Me li ha resi tutti' : 'Li ho restituiti tutti'),
            onTap: () => Navigator.pop(context, 'tutto'),
          ),
          ListTile(
            leading: const Icon(Icons.replay),
            title: Text(p.tiDeve ? 'Ne è tornata una parte' : 'Ne ho restituita una parte'),
            onTap: () => Navigator.pop(context, 'parte'),
          ),
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: const Text('Apri Amici e rimborsi'),
            onTap: () => Navigator.pop(context, 'amici'),
          ),
        ],
      ),
    );
    if (azione == null || !context.mounted) return;
    switch (azione) {
      case 'tutto':
        await _quantoTornato(context, q, p, tutto: true);
      case 'parte':
        await _quantoTornato(context, q, p);
      case 'amici':
        await apriAmici(context);
    }
  }

  Future<void> _conteggio(BuildContext context, QuadroContanti q) async {
    final messaggi = ScaffoldMessenger.of(context);
    final archivio = Servizi.of(context).archivio;
    final valore = TextEditingController(text: formattaImportoSemplice(q.saldoCent));
    String? errore;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, aggiorna) => AlertDialog(
          title: const Text('Ho contato i contanti'),
          content: SizedBox(
            width: 400,
            child: TextField(
              controller: valore,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Nel portafoglio ci sono (€)',
                helperText:
                    'Nell\'app ora ${euro(q.saldoCent)}. La differenza diventa una correzione, '
                    'non una spesa.',
                helperMaxLines: 3,
                errorText: errore,
              ),
              onSubmitted: (_) => Navigator.pop(context, true),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
            FilledButton(
              onPressed: () {
                try {
                  centesimiDaTesto(valore.text);
                } on FormatException {
                  aggiorna(() => errore = 'Importo non valido');
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final nuovo = centesimiDaTesto(valore.text);
    final id = await archivio.contanti.conteggio(contoId: q.contoId, saldoCent: nuovo);
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          id == null
              ? 'Il saldo era già ${euro(nuovo)}'
              : 'Saldo portato a ${euro(nuovo)} (${nuovo - q.saldoCent > 0 ? '+' : ''}${euro(nuovo - q.saldoCent)})',
        ),
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.titolo, required this.valore, this.nota});
  final String titolo;
  final String valore;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180, maxWidth: 280),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titolo, style: testo.labelMedium?.copyWith(color: schema.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(valore, style: testo.titleMedium?.copyWith(fontFeatures: _cifre)),
              if (nota != null && nota!.isNotEmpty) Text(nota!, style: testo.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _RigaPrestito extends StatelessWidget {
  const _RigaPrestito({required this.p, required this.onTap, this.piatta = false});
  final Prestito p;
  final VoidCallback onTap;

  /// Senza Card (dentro un foglio di scelta).
  final bool piatta;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final descrizione = p.descrizione?.trim() ?? '';
    final riga = ListTile(
      onTap: onTap,
      leading: Icon(p.tiDeve ? Icons.call_made : Icons.call_received),
      title: Text(p.persona.trim()),
      subtitle: Text(
        [
          if (descrizione.isNotEmpty) descrizione,
          data(p.data),
          if (p.restituitoCent > 0) 'tornati ${euro(p.restituitoCent)}',
        ].join(' · '),
      ),
      trailing: Text(
        p.tiDeve ? euro(p.restanteCent) : '− ${euro(-p.restanteCent)}',
        style: testo.titleMedium?.copyWith(fontFeatures: _cifre, color: p.tiDeve ? null : schema.error),
      ),
    );
    return piatta ? riga : Card(child: riga);
  }
}

class _RigaMovimento extends StatelessWidget {
  const _RigaMovimento({required this.m, required this.onTap});
  final MovimentoContanti m;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    return ListTile(
      dense: true,
      onTap: onTap,
      title: Text(m.descrizione.isEmpty ? m.natura : m.descrizione),
      subtitle: Text('${dataBreve(m.data)} · ${m.natura}'),
      trailing: Text(
        '${m.importoCent > 0 ? '+' : ''}${euro(m.importoCent)}',
        style: testo.bodyLarge?.copyWith(
          fontFeatures: _cifre,
          color: m.importoCent > 0 ? colori.positivo : (m.tipo == 'uscita' ? schema.error : null),
        ),
      ),
    );
  }
}

/// Dal conto ai contanti.
class _DialogoPrelievo extends StatefulWidget {
  const _DialogoPrelievo({required this.q});
  final QuadroContanti q;

  @override
  State<_DialogoPrelievo> createState() => _DialogoPrelievoState();
}

class _DialogoPrelievoState extends State<_DialogoPrelievo> {
  final _importo = TextEditingController();
  late String _da = _predefinito();
  DateTime _data = _oggi();
  String? _errore;

  /// Il conto corrente dello stesso spazio, se c'e'; altrimenti il primo.
  String _predefinito() {
    final conti = widget.q.altriConti;
    return (conti.where((c) => c.tipo == 'corrente' && c.spaceId == widget.q.spaceId).firstOrNull ??
            conti.where((c) => c.tipo == 'corrente').firstOrNull ??
            conti.first)
        .id;
  }

  @override
  void dispose() {
    _importo.dispose();
    super.dispose();
  }

  void _salva() {
    final cent = _cent(_importo.text);
    if (cent == null) return setState(() => _errore = 'Importo non valido');
    Navigator.pop(context, (da: _da, cent: cent, data: _data));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Prelievo'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _da,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Dal conto'),
            items: [
              for (final c in widget.q.altriConti)
                DropdownMenuItem(value: c.id, child: Text('${c.nome} · ${euro(c.saldoCent)}')),
            ],
            onChanged: (v) => setState(() => _da = v ?? _da),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _importo,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Importo (€)',
              helperText: 'Nel portafoglio ora ${euro(widget.q.saldoCent)}',
              errorText: _errore,
            ),
            onSubmitted: (_) => _salva(),
          ),
          const SizedBox(height: 8),
          _CampoData(etichetta: 'Quando', valore: _data, onCambia: (d) => setState(() => _data = d)),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      FilledButton(onPressed: _salva, child: const Text('Salva')),
    ],
  );
}

class _NuovoPrestitoContanti {
  const _NuovoPrestitoContanti({
    required this.persona,
    required this.cent,
    required this.prestato,
    required this.data,
    this.descrizione,
    this.promemoria,
  });
  final String persona;
  final int cent;
  final bool prestato;
  final DateTime data;
  final String? descrizione;
  final DateTime? promemoria;
}

/// Contanti dati a qualcuno, o ricevuti in prestito.
class _DialogoPrestito extends StatefulWidget {
  const _DialogoPrestito({required this.nomi});
  final List<String> nomi;

  @override
  State<_DialogoPrestito> createState() => _DialogoPrestitoState();
}

class _DialogoPrestitoState extends State<_DialogoPrestito> {
  final _persona = TextEditingController();
  final _importo = TextEditingController();
  final _descrizione = TextEditingController();
  bool _prestato = true;
  DateTime _data = _oggi();
  DateTime? _promemoria = _oggi().add(const Duration(days: 7));
  String? _errore;

  @override
  void dispose() {
    _persona.dispose();
    _importo.dispose();
    _descrizione.dispose();
    super.dispose();
  }

  void _salva() {
    final cent = _cent(_importo.text);
    if (cent == null) return setState(() => _errore = 'Importo non valido');
    if (_persona.text.trim().isEmpty) return setState(() => _errore = 'Scrivi il nome');
    Navigator.pop(
      context,
      _NuovoPrestitoContanti(
        persona: _persona.text.trim(),
        cent: cent,
        prestato: _prestato,
        data: _data,
        descrizione: _descrizione.text.trim().isEmpty ? null : _descrizione.text.trim(),
        promemoria: _promemoria,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Prestito in contanti'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Ho prestato')),
                ButtonSegment(value: false, label: Text('Ho ricevuto')),
              ],
              selected: {_prestato},
              onSelectionChanged: (v) => setState(() => _prestato = v.first),
            ),
            const SizedBox(height: 12),
            Autocomplete<String>(
              optionsBuilder: (v) {
                final t = v.text.trim().toLowerCase();
                return t.isEmpty ? widget.nomi : widget.nomi.where((n) => n.toLowerCase().contains(t));
              },
              onSelected: (v) => _persona.text = v,
              fieldViewBuilder: (context, controller, focus, onSubmitted) => TextField(
                controller: controller,
                focusNode: focus,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: _prestato ? 'A chi' : 'Da chi'),
                onChanged: (v) => _persona.text = v,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _importo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Importo (€)', errorText: _errore),
              onSubmitted: (_) => _salva(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descrizione,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Per cosa (facoltativo)'),
            ),
            const SizedBox(height: 8),
            _CampoData(etichetta: 'Quando', valore: _data, onCambia: (d) => setState(() => _data = d)),
            const SizedBox(height: 8),
            _CampoData(
              etichetta: 'Ricordamelo il',
              valore: _promemoria,
              vuoto: 'Nessun promemoria',
              onCambia: (d) => setState(() => _promemoria = d),
              onTogli: () => setState(() => _promemoria = null),
            ),
            const SizedBox(height: 8),
            Text(
              _prestato
                  ? 'Escono dal portafoglio senza contare come spesa; la voce compare anche in Amici e rimborsi.'
                  : 'Entrano nel portafoglio senza contare come entrata; il debito compare anche in Amici e rimborsi.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      FilledButton(onPressed: _salva, child: const Text('Salva')),
    ],
  );
}

/// Quanto e' tornato (o quanto hai restituito) in contanti.
class _DialogoReso extends StatefulWidget {
  const _DialogoReso({required this.p});
  final Prestito p;

  @override
  State<_DialogoReso> createState() => _DialogoResoState();
}

class _DialogoResoState extends State<_DialogoReso> {
  late final _importo = TextEditingController(text: formattaImportoSemplice(widget.p.restanteCent.abs()));
  DateTime _data = _oggi();
  String? _errore;

  @override
  void dispose() {
    _importo.dispose();
    super.dispose();
  }

  void _salva() {
    final cent = _cent(_importo.text);
    final manca = widget.p.restanteCent.abs();
    if (cent == null) return setState(() => _errore = 'Importo non valido');
    if (cent > manca) return setState(() => _errore = 'Mancano solo ${euro(manca)}');
    Navigator.pop(context, (cent: cent, data: _data));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return AlertDialog(
      title: Text(p.tiDeve ? 'Quanto è tornato?' : 'Quanto hai restituito?'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${p.persona.trim()}${p.descrizione == null || p.descrizione!.trim().isEmpty ? '' : ' · ${p.descrizione!.trim()}'}',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _importo,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Importo (€)',
                helperText: 'Mancano ${euro(p.restanteCent.abs())}',
                errorText: _errore,
              ),
              onSubmitted: (_) => _salva(),
            ),
            const SizedBox(height: 8),
            _CampoData(etichetta: 'Quando', valore: _data, onCambia: (d) => setState(() => _data = d)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Segna')),
      ],
    );
  }
}

/// Una data da scegliere col calendario, con "Nessuna" se puo' mancare.
class _CampoData extends StatelessWidget {
  const _CampoData({
    required this.etichetta,
    required this.valore,
    required this.onCambia,
    this.vuoto,
    this.onTogli,
  });
  final String etichetta;
  final DateTime? valore;
  final ValueChanged<DateTime> onCambia;
  final String? vuoto;
  final VoidCallback? onTogli;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: InkWell(
          onTap: () async {
            final d = await _scegliData(context, valore ?? _oggi(), aiuto: etichetta);
            if (d != null) onCambia(d);
          },
          borderRadius: BorderRadius.circular(8),
          child: InputDecorator(
            decoration: InputDecoration(labelText: etichetta, suffixIcon: const Icon(Icons.event_outlined)),
            child: Text(valore == null ? (vuoto ?? '') : data(valore!)),
          ),
        ),
      ),
      if (onTogli != null && valore != null)
        IconButton(tooltip: 'Togli', icon: const Icon(Icons.close), onPressed: onTogli),
    ],
  );
}
