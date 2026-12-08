import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/sezione.dart';
import '../dati/archivio.dart';
import '../dati/ricerca.dart';
import '../dati/servizi.dart';
import 'banca.dart';
import 'dettaglio_movimento.dart';
import 'filtri_movimenti.dart';
import 'importa_revolut.dart';

/// Elenco dei movimenti della sezione scelta (tutti, personali o di coppia),
/// raggruppati per giorno, con ricerca e filtri (periodo, importo, tipo, conto,
/// categoria, etichetta, scontrino).
class Movimenti extends StatefulWidget {
  const Movimenti({super.key});

  @override
  State<Movimenti> createState() => _MovimentiState();
}

class _MovimentiState extends State<Movimenti> {
  static final _giorno = DateFormat('EEEE d MMMM yyyy', 'it_IT');
  Stream<List<VoceMovimento>>? _movimenti;
  Stream<AlberoCategorie>? _categorie;
  var _filtro = const FiltroMovimenti();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _movimenti ??= archivio.movimenti(limite: 5000);
    _categorie ??= archivio.categorie();
  }

  Future<void> _apriFiltri(List<VoceMovimento> movimenti, AlberoCategorie? albero) async {
    final f = await apriFiltri(context, filtro: _filtro, movimenti: movimenti, albero: albero);
    if (f != null && mounted) setState(() => _filtro = f);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Movimenti'),
        actions: [
          if (Servizi.of(context).banca != null)
            TextButton.icon(
              onPressed: () => apriBanca(context),
              icon: const Icon(Icons.account_balance_outlined),
              label: const Text('Banca'),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportaRevolut())),
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Importa estratto conto'),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              hintText: 'Cerca per descrizione, categoria, conto, etichetta o importo',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _filtro = _filtro.copia(testo: v.trim())),
            ),
          ),
        ),
      ),
      body: StreamBuilder<AlberoCategorie>(
        stream: _categorie,
        builder: (context, cat) => StreamBuilder<List<VoceMovimento>>(
          stream: _movimenti,
          builder: (context, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final albero = cat.data;
            final tutti = s.data!;
            final daFare = tutti.where((m) => m.daCategorizzare).length;
            final conti = <String, String>{for (final m in tutti) m.accountId: m.conto};
            final elenco = tutti.where((m) => _filtro.corrisponde(m, albero: albero)).toList();
            final filtri = Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    avatar: const Icon(Icons.tune, size: 18),
                    label: Text(_filtro.avanzati == 0 ? 'Filtri' : 'Filtri (${_filtro.avanzati})'),
                    selected: _filtro.avanzati > 0,
                    showCheckmark: false,
                    onSelected: (_) => _apriFiltri(tutti, albero),
                  ),
                  FilterChip(
                    label: Text('Da categorizzare ($daFare)'),
                    selected: _filtro.soloDaCategorizzare,
                    onSelected: (v) => setState(() => _filtro = _filtro.copia(soloDaCategorizzare: v)),
                  ),
                  for (final (nome, senza) in filtriAttivi(_filtro, conti: conti, albero: albero))
                    InputChip(
                      label: Text(nome),
                      onPressed: () => _apriFiltri(tutti, albero),
                      onDeleted: () => setState(() => _filtro = senza),
                    ),
                ],
              ),
            );
            const sezione = SceltaSezione(padding: EdgeInsets.fromLTRB(16, 8, 16, 0));
            if (elenco.isEmpty) {
              return ListView(
                children: [
                  sezione,
                  if (tutti.isNotEmpty) filtri,
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tutti.isEmpty
                          ? 'Ancora nessun movimento.\nImporta un estratto conto Revolut con il pulsante in alto.'
                          : _filtro.soloDaCategorizzare && _filtro.testo.isEmpty && _filtro.avanzati == 0
                          ? 'Tutti i movimenti hanno una categoria.'
                          : 'Nessun movimento trovato.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              );
            }
            final righe = <Widget>[sezione, filtri];
            if (!_filtro.vuoto) {
              final totali = TotaliRicerca(elenco);
              righe.add(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    [
                      totali.numero == 1 ? '1 movimento' : '${totali.numero} movimenti',
                      if (totali.usciteCent != 0) 'uscite ${euro(totali.usciteCent)}',
                      if (totali.entrateCent != 0) 'entrate ${euro(totali.entrateCent)}',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              );
            }
            DateTime? giorno;
            for (final m in elenco) {
              if (giorno == null || !DateUtils.isSameDay(giorno, m.data)) {
                giorno = m.data;
                final t = _giorno.format(m.data);
                righe.add(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      '${t[0].toUpperCase()}${t.substring(1)}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                );
              }
              righe.add(RigaVoce(m, albero: albero, onTap: () => apriMovimento(context, m, albero)));
            }
            return ListView(padding: const EdgeInsets.only(bottom: 24), children: righe);
          },
        ),
      ),
    );
  }
}

class RigaVoce extends StatelessWidget {
  const RigaVoce(this.m, {super.key, this.albero, this.onTap});
  final VoceMovimento m;
  final AlberoCategorie? albero;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final giroconto = m.tipo == 'giroconto';
    final colore = giroconto ? schema.onSurfaceVariant : (m.importoCent < 0 ? schema.error : schema.primary);
    final dettagli = [
      if (giroconto) 'Giroconto' else if (m.categorie.isNotEmpty) m.categorie,
      m.conto,
      if (m.etichette.isNotEmpty) m.etichette.map((e) => '#$e').join(' '),
    ].join(' · ');
    final conCategoria = !giroconto && albero != null && m.categoryId != null && !m.daCategorizzare;
    return ListTile(
      dense: true,
      onTap: onTap,
      leading: conCategoria
          ? Icon(iconaCategoria(albero!, m.categoryId), color: coloreCategoria(albero!, m.categoryId))
          : Icon(
              giroconto
                  ? Icons.swap_horiz
                  : m.daCategorizzare
                  ? Icons.help_outline
                  : m.importoCent < 0
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
              color: m.daCategorizzare && !giroconto ? schema.tertiary : colore,
            ),
      title: Text(
        m.descrizione.isEmpty ? '(senza descrizione)' : m.descrizione,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(dettagli, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.numeroScontrini > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: 'Con scontrino',
                child: Icon(Icons.receipt_outlined, size: 16, color: schema.onSurfaceVariant),
              ),
            ),
          Text(
            euro(m.importoCent),
            style: TextStyle(color: colore, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}
