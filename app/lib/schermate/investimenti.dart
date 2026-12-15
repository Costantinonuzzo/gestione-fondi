import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/conti.dart' show aggiornaValoreConto, apriConto, formattaImportoSemplice;
import '../comune/blocchi.dart';
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/investimenti.dart';
import '../dati/servizi.dart';

part 'investimenti/elementi.dart';
part 'investimenti/dialoghi.dart';

String _percento(double v, {int decimali = 1, bool segno = false}) =>
    '${segno && v > 0 ? '+' : ''}${v.toStringAsFixed(decimali).replaceAll('.', ',')}%';

String _conSegno(int cent) => '${cent > 0 ? '+' : ''}${euro(cent)}';

/// Quantita' senza zeri inutili: 50, 12,5, 0,02.
String _testoQuantita(double q) {
  var s = q.toStringAsFixed(6);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  return s.replaceAll('.', ',');
}

int? _cent(String testo) {
  try {
    return centesimiDaTesto(testo);
  } on FormatException {
    return null;
  }
}

/// Un numero scritto all'italiana (12,5) o con il punto (0.02).
double? _numero(String testo) {
  var s = testo.trim().replaceAll(' ', '');
  if (s.contains(',')) s = s.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(s);
}

/// Apre la pagina degli investimenti del conto [contoId] (un conto "investimenti").
Future<void> apriInvestimenti(BuildContext context, String contoId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaInvestimenti(contoId: contoId)));

/// Il valore di oggi, quanto si e' investito e guadagnato, le imposte se si
/// vendesse, le posizioni una per una e com'e' composto il portafoglio.
class PaginaInvestimenti extends StatefulWidget {
  const PaginaInvestimenti({super.key, required this.contoId});
  final String contoId;

  @override
  State<PaginaInvestimenti> createState() => _PaginaInvestimentiState();
}

class _PaginaInvestimentiState extends State<PaginaInvestimenti> {
  Stream<QuadroInvestimenti?>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= Servizi.of(context).archivio.investimenti.osservaQuadro(widget.contoId);
  }

  ArchivioInvestimenti get _archivio => Servizi.of(context).archivio.investimenti;

  Future<void> _aggiungi(QuadroInvestimenti q) async {
    final archivio = _archivio;
    final p = await apriPosizione(context, oggi: q.oggi);
    if (p != null) await archivio.salvaPosizione(q.contoId, p);
  }

  Future<void> _aggiornaPrezzi(QuadroInvestimenti q, [List<Posizione>? quali]) async {
    final archivio = _archivio;
    final prezzi = await showDialog<Map<String, int>>(
      context: context,
      builder: (_) => _DialogoPrezzi(posizioni: quali ?? q.portafoglio.posizioni),
    );
    if (prezzi != null && prezzi.isNotEmpty) await archivio.aggiornaPrezzi(q.contoId, prezzi);
  }

  Future<void> _azioni(QuadroInvestimenti q, Posizione p) async {
    final scelta = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(p.nome, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text('${_testoQuantita(p.quantita)} × ${euro(p.prezzoCent)} = ${euro(p.valoreCent)}'),
            ),
            ListTile(
              leading: const Icon(Icons.price_change_outlined),
              title: const Text('Aggiorna il prezzo'),
              onTap: () => Navigator.pop(context, 'prezzo'),
            ),
            ListTile(
              leading: const Icon(Icons.add_shopping_cart_outlined),
              title: const Text('Ho comprato altre unità'),
              onTap: () => Navigator.pop(context, 'acquisto'),
            ),
            ListTile(
              leading: const Icon(Icons.sell_outlined),
              title: const Text('Ho venduto'),
              onTap: () => Navigator.pop(context, 'vendita'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Modifica'),
              onTap: () => Navigator.pop(context, 'modifica'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Elimina'),
              onTap: () => Navigator.pop(context, 'elimina'),
            ),
          ],
        ),
      ),
    );
    if (scelta == null || !mounted) return;
    final archivio = _archivio;
    switch (scelta) {
      case 'prezzo':
        await _aggiornaPrezzi(q, [p]);
      case 'acquisto':
        final esito = await showDialog<(double, int)>(
          context: context,
          builder: (_) => _DialogoAcquisto(posizione: p),
        );
        if (esito != null) {
          await archivio.salvaPosizione(
            q.contoId,
            p.dopoAcquisto(esito.$1, esito.$2, giorno: _giorno(q.oggi)),
          );
        }
      case 'vendita':
        final esito = await showDialog<(double, int)>(
          context: context,
          builder: (_) => _DialogoVendita(posizione: p),
        );
        if (esito != null) {
          final v = p.vendita(esito.$1, esito.$2, giorno: _giorno(q.oggi));
          if (v.residua == null) {
            await archivio.eliminaPosizione(q.contoId, p.id);
          } else {
            await archivio.salvaPosizione(q.contoId, v.residua!);
          }
        }
      case 'modifica':
        final nuova = await apriPosizione(context, attuale: p, oggi: q.oggi);
        if (nuova != null) await archivio.salvaPosizione(q.contoId, nuova);
      case 'elimina':
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Eliminare ${p.nome}?'),
            content: const Text(
              'La posizione sparisce dal portafoglio e il valore del conto viene ricalcolato.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
            ],
          ),
        );
        if (ok == true) await archivio.eliminaPosizione(q.contoId, p.id);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuadroInvestimenti?>(
    stream: _dati,
    builder: (context, s) {
      final q = s.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(q?.nome ?? 'Investimenti'),
          actions: [
            if (q != null)
              IconButton(
                tooltip: 'Aggiungi posizione',
                icon: const Icon(Icons.add),
                onPressed: () => _aggiungi(q),
              ),
            if (q != null && !q.portafoglio.vuoto)
              IconButton(
                tooltip: 'Aggiorna i prezzi',
                icon: const Icon(Icons.price_change_outlined),
                onPressed: () => _aggiornaPrezzi(q),
              ),
            if (q != null && q.portafoglio.vuoto)
              IconButton(
                tooltip: 'Aggiorna valore',
                icon: const Icon(Icons.edit_note),
                onPressed: () =>
                    aggiornaValoreConto(context, accountId: q.contoId, nome: q.nome, saldoCent: q.saldoCent),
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

  List<Widget> _contenuto(BuildContext context, QuadroInvestimenti q) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final p = q.portafoglio;
    final vecchi = p.prezziVecchi;
    return [
      Text('Quanto vale oggi', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
      Text(euro(q.valoreCent), style: testo.displaySmall?.copyWith(fontFeatures: cifreTabellari)),
      if (p.vuoto) ...[
        Text('Valore scritto a mano sul conto. Lo aggiorni quando cambia.', style: testo.bodySmall),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.show_chart),
            title: const Text('Nessuna posizione'),
            subtitle: const Text(
              'Se questo è un conto titoli, aggiungi ETF, azioni, fondi, obbligazioni o cripto: l\'app '
              'calcola valore, guadagno, imposte se vendessi e com\'è composto il portafoglio, e tiene '
              'il conto allineato. Per casa, auto e altri beni basta "Aggiorna valore".',
            ),
            trailing: FilledButton(onPressed: () => _aggiungi(q), child: const Text('Aggiungi')),
          ),
        ),
      ] else ...[
        Text(
          p.prezziAggiornatiAl == null
              ? 'Prezzi scritti a mano.'
              : 'Prezzi scritti a mano, il meno recente del ${data(p.prezziAggiornatiAl!)}.',
          style: testo.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            RiquadroDato(titolo: 'Investito', valore: euro(p.investitoCent), nota: 'al prezzo medio di carico'),
            RiquadroDato(
              titolo: p.guadagnoTotaleCent < 0 ? 'Perdita' : 'Guadagno',
              valore: _conSegno(p.guadagnoTotaleCent),
              colore: p.guadagnoTotaleCent < 0
                  ? schema.error
                  : (p.guadagnoTotaleCent > 0 ? colori.positivo : null),
              nota: [
                if (p.rendimento case final r?) '${_percento(r, segno: true)} sull\'investito',
                if (p.cedoleCent != 0) 'con ${euro(p.cedoleCent)} di cedole e dividendi',
              ].join(', '),
            ),
            RiquadroDato(
              titolo: 'Se vendessi oggi',
              valore: euro(p.nettoCent),
              nota: p.impostaStimataCent == 0
                  ? 'nessuna imposta: non ci sono plusvalenze'
                  : 'tolte ${euro(p.impostaStimataCent)} di imposte stimate',
            ),
            RiquadroDato(
              titolo: 'Rendimento annuo',
              valore: p.rendimentoAnnuo == null ? '—' : _percento(p.rendimentoAnnuo!, segno: true),
              nota: p.rendimentoAnnuo == null
                  ? 'serve la data del primo acquisto'
                  : 'composto, dal primo acquisto (approssimato)',
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (q.scostamentoCent case final scarto? when scarto.abs() >= 100)
          Card(
            child: ListTile(
              leading: Icon(Icons.info_outline, color: schema.tertiary),
              title: Text('Il conto segna ${euro(q.saldoCent)}, le posizioni valgono ${euro(p.valoreCent)}'),
              subtitle: const Text(
                'Di solito l\'app allinea il conto da sola quando cambi una posizione. Puoi farlo ora.',
              ),
              trailing: TextButton(
                onPressed: () => _archivio.allineaConto(q.contoId, p.posizioni),
                child: const Text('Allinea'),
              ),
            ),
          ),
        if (vecchi.isNotEmpty)
          Card(
            child: ListTile(
              leading: Icon(Icons.schedule, color: colori.ambra),
              title: Text(
                vecchi.length == 1
                    ? 'Il prezzo di ${vecchi.single.nome} ha più di $giorniPrezzoVecchio giorni'
                    : '${vecchi.length} prezzi hanno più di $giorniPrezzoVecchio giorni',
              ),
              subtitle: const Text('Il valore e il guadagno sono fermi a quel giorno.'),
              trailing: TextButton(
                onPressed: () => _aggiornaPrezzi(q, vecchi),
                child: const Text('Aggiorna'),
              ),
            ),
          ),
        SchedaSezione(
          titolo: 'Le posizioni',
          nota: 'Tocca una posizione per aggiornare il prezzo, registrare un acquisto o una vendita.',
          child: Column(
            children: [
              for (final (i, pos) in p.posizioni.indexed)
                _RigaPosizione(posizione: pos, peso: p.pesi[i], onTap: () => _azioni(q, pos)),
            ],
          ),
        ),
        _Composizione(quadro: q),
        const SizedBox(height: 12),
        Text(
          'Prezzi scritti a mano: l\'app non è collegata ai mercati. Imposte stimate con le aliquote del 2026 '
          '(26%; 12,5% sui titoli di Stato; 33% sulle cripto), posizione per posizione e senza compensare le '
          'minusvalenze. Sono conti, non consigli di investimento.',
          style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
        ),
      ],
    ];
  }
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);
