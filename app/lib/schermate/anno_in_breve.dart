import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/anno_in_breve.dart';
import '../dati/servizi.dart';
import 'esporta.dart';
import 'piano_risparmio.dart';

final _formatoMese = DateFormat('MMMM', 'it_IT');
String _mese(DateTime m) => _formatoMese.format(m);
String _maiuscole(String s) =>
    s.split(' ').map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1)).join(' ');
String _percento(double q) => '${(q * 100).round()}%';
String _segno(int cent) => cent >= 0 ? '+${euro(cent)}' : '−${euro(-cent)}';

Future<void> apriIlTuoAnno(BuildContext context, int anno) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PaginaIlTuoAnno(anno: anno)));

/// Riquadro del cruscotto a dicembre e a gennaio: l'anno in breve.
class RiquadroIlTuoAnno extends StatefulWidget {
  const RiquadroIlTuoAnno({super.key});

  @override
  State<RiquadroIlTuoAnno> createState() => _RiquadroIlTuoAnnoState();
}

class _RiquadroIlTuoAnnoState extends State<RiquadroIlTuoAnno> {
  final int? _anno = annoDaRaccontare(DateTime.now());
  Stream<AnnoInBreve>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anno = _anno;
    if (anno != null) _dati ??= ArchivioAnnoInBreve(Servizi.of(context).archivio).osservaInBreve(anno);
  }

  @override
  Widget build(BuildContext context) {
    final anno = _anno;
    if (anno == null) return const SizedBox.shrink();
    return StreamBuilder<AnnoInBreve>(
      stream: _dati,
      builder: (context, s) {
        final a = s.data;
        if (a == null || a.vuoto) return const SizedBox.shrink();
        final rimasti = a.resoconto.risparmio.attualeCent;
        return RigaModulo(
          icona: Icons.celebration_outlined,
          colore: ColoriApp.of(context).viola,
          titolo: 'Il tuo $anno in breve',
          sottotitolo: [
            rimasti >= 0 ? 'Rimasti ${euro(rimasti)}' : 'Spesi ${euro(-rimasti)} più delle entrate',
            if (a.meseMigliore case (final m, _)) 'mese migliore: ${_mese(m)}',
          ].join(' · '),
          onTap: () => apriIlTuoAnno(context, anno),
        );
      },
    );
  }
}

/// L'anno raccontato: numeri principali, momenti, confronto con l'anno prima
/// e cosa succede l'anno dopo allo stesso ritmo.
class PaginaIlTuoAnno extends StatefulWidget {
  const PaginaIlTuoAnno({super.key, required this.anno});
  final int anno;

  @override
  State<PaginaIlTuoAnno> createState() => _PaginaIlTuoAnnoState();
}

class _PaginaIlTuoAnnoState extends State<PaginaIlTuoAnno> {
  Stream<IlTuoAnno>? _dati;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= ArchivioAnnoInBreve(Servizi.of(context).archivio).osserva(widget.anno);
  }

  Future<void> _pdf() async {
    final oggi = DateTime.now();
    final fine = DateTime(widget.anno, 12, 31);
    await esportaResoconto(
      context,
      da: DateTime(widget.anno),
      a: fine.isAfter(oggi) ? oggi : fine,
      pdf: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Il tuo ${widget.anno}'),
        actions: [
          IconButton(
            tooltip: 'Resoconto dell\'anno in PDF',
            onPressed: _pdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: StreamBuilder<IlTuoAnno>(
        stream: _dati,
        builder: (context, s) {
          final t = s.data;
          if (t == null) return const Center(child: CircularProgressIndicator());
          final a = t.dati;
          if (a.vuoto) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Nessun movimento nel ${widget.anno}.', textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              Larghezza(
                massima: 760,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_Copertina(a), _Momenti(a), _Confronto(t), _Categorie(t), _AnnoDopo(t)],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Copertina extends StatelessWidget {
  const _Copertina(this.a);
  final AnnoInBreve a;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final inchiostro = colori.testoSuGradiente;
    final r = a.resoconto;
    final rimasti = r.risparmio.attualeCent;
    final patrimonio = a.variazionePatrimonioCent;
    final inCorso = DateTime.now().year == a.anno;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colori.gradiente,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            inCorso ? 'Il tuo ${a.anno}, fin qui' : 'Il tuo ${a.anno}',
            style: testo.labelLarge?.copyWith(color: inchiostro),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              rimasti >= 0 ? '${euro(rimasti)} rimasti' : '${euro(-rimasti)} in rosso',
              style: testo.displaySmall?.copyWith(color: inchiostro, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sono entrati ${euro(r.entrate.attualeCent)} e ne sono usciti ${euro(r.uscite.attualeCent)}'
            '${(r.tassoRisparmio ?? 0) > 0 ? ': hai tenuto il ${_percento(r.tassoRisparmio!)} delle entrate.' : '.'}',
            style: testo.bodyLarge?.copyWith(color: inchiostro),
          ),
          if (patrimonio != null && patrimonio != 0) ...[
            const SizedBox(height: 6),
            Text(
              patrimonio >= 0
                  ? 'Il patrimonio è cresciuto di ${euro(patrimonio)}.'
                  : 'Il patrimonio è sceso di ${euro(-patrimonio)}.',
              style: testo.bodyMedium?.copyWith(color: inchiostro.withValues(alpha: 0.85)),
            ),
          ],
        ],
      ),
    );
  }
}

/// I momenti dell'anno, uno per riquadro.
class _Momenti extends StatelessWidget {
  const _Momenti(this.a);
  final AnnoInBreve a;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final r = a.resoconto;
    final voci = <(IconData, Color, String, String, String?)>[
      if (a.meseMigliore case (final m, final cent))
        (
          Icons.emoji_events_outlined,
          colori.menta,
          'Mese migliore',
          _maiuscole(_mese(m)),
          'rimasti ${euro(cent)}',
        ),
      if (r.meseCaro case final m? when m != a.meseMigliore?.$1)
        (
          Icons.trending_up,
          colori.rosa,
          'Mese più caro',
          _maiuscole(_mese(m)),
          'usciti ${euro(r.mesi.firstWhere((x) => x.$1 == m).$2.usciteCent)}',
        ),
      if (a.spesaPiuGrande case final s?)
        (
          Icons.shopping_bag_outlined,
          colori.pesca,
          'Spesa più grande',
          euro(s.importoCent),
          '${s.descrizione.trim().isEmpty ? 'Senza descrizione' : s.descrizione.trim()} · ${data(s.data)}',
        ),
      if (a.negozioPreferito case final n?)
        (
          Icons.storefront_outlined,
          colori.blu,
          'Il posto più frequentato',
          _maiuscole(n.nome),
          '${n.volte} volte, ${euro(n.totaleCent)}',
        ),
      if (a.negozioPiuCaro case final n? when n.nome != a.negozioPreferito?.nome)
        (
          Icons.payments_outlined,
          colori.viola,
          'Dove hai speso di più',
          _maiuscole(n.nome),
          euro(n.totaleCent),
        ),
      (
        Icons.self_improvement_outlined,
        colori.menta,
        'Giorni senza spese',
        '${a.giorniSenzaSpese}',
        'su ${a.giorniContati} giorni',
      ),
      if (a.dati.abbonamentiCent > 0)
        (
          Icons.subscriptions_outlined,
          colori.ambra,
          'Abbonamenti',
          euro(a.dati.abbonamentiCent),
          'pagati nell\'anno',
        ),
      if (a.dati.obiettiviRaggiunti.isNotEmpty)
        (
          Icons.flag_outlined,
          colori.viola,
          'Obiettivi raggiunti',
          '${a.dati.obiettiviRaggiunti.length}',
          a.dati.obiettiviRaggiunti.join(', '),
        ),
    ];
    return LayoutBuilder(
      builder: (context, vincoli) {
        final colonne = vincoli.maxWidth >= 600 ? 3 : 2;
        final larghezza = (vincoli.maxWidth - 8 * (colonne - 1)) / colonne;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (icona, colore, titolo, valore, nota) in voci)
              SizedBox(width: larghezza, child: _Momento(icona, colore, titolo, valore, nota)),
          ],
        );
      },
    );
  }
}

class _Momento extends StatelessWidget {
  const _Momento(this.icona, this.colore, this.titolo, this.valore, this.nota);
  final IconData icona;
  final Color colore;
  final String titolo;
  final String valore;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconaModulo(icona, colore: colore, dimensione: 34),
            const SizedBox(height: 10),
            Text(titolo, style: testo.labelMedium),
            const SizedBox(height: 2),
            Text(valore, style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700), maxLines: 2),
            if (nota != null) ...[
              const SizedBox(height: 2),
              Text(nota!, style: testo.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rispetto all'anno prima: totali e categorie che sono cambiate di piu'.
class _Confronto extends StatelessWidget {
  const _Confronto(this.t);
  final IlTuoAnno t;

  @override
  Widget build(BuildContext context) {
    final a = t.dati;
    final r = a.resoconto;
    if (r.uscite.annoScorsoCent == null) return const SizedBox.shrink();
    final testo = Theme.of(context).textTheme;
    Widget riga(String nome, Confronto c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(nome)),
          Text(
            '${euro(c.attualeCent)}  (${_segno(c.attualeCent - c.annoScorsoCent!)})',
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Rispetto al ${a.anno - 1}', style: testo.titleMedium),
            const SizedBox(height: 8),
            riga('Entrate', r.entrate),
            riga('Uscite', r.uscite),
            riga('Rimasti', r.risparmio),
            if (a.categoriaSu case (final id, final cent)) ...[
              const SizedBox(height: 8),
              Text('Cresciuta di più: ${t.nome(id)}, ${_segno(cent)}', style: testo.bodyMedium),
            ],
            if (a.categoriaGiu case (final id, final cent))
              Text('Calata di più: ${t.nome(id)}, ${_segno(cent)}', style: testo.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Le prime categorie dell'anno con la loro parte delle uscite.
class _Categorie extends StatelessWidget {
  const _Categorie(this.t);
  final IlTuoAnno t;

  @override
  Widget build(BuildContext context) {
    final r = t.dati.resoconto;
    if (r.categorie.isEmpty || r.uscite.attualeCent <= 0) return const SizedBox.shrink();
    final testo = Theme.of(context).textTheme;
    final colore = ColoriApp.of(context).blu;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Dove sono andati i soldi', style: testo.titleMedium),
            const SizedBox(height: 8),
            for (final c in r.categorie.take(5)) ...[
              Row(
                children: [
                  Expanded(child: Text(t.nome(c.id))),
                  Text(
                    '${euro(c.valore.attualeCent)} · ${_percento(c.valore.attualeCent / r.uscite.attualeCent)}',
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ExcludeSemantics(
                // la riga sopra dice gia' importo e percento
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (c.valore.attualeCent / r.uscite.attualeCent).clamp(0, 1).toDouble(),
                    minHeight: 6,
                    color: colore,
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// L'anno dopo allo stesso ritmo, e cosa tenere d'occhio.
class _AnnoDopo extends StatelessWidget {
  const _AnnoDopo(this.t);
  final IlTuoAnno t;

  @override
  Widget build(BuildContext context) {
    final a = t.dati;
    final testo = Theme.of(context).textTheme;
    final ritmo = a.risparmioMensileCent;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Il tuo ${a.anno + 1}', style: testo.titleMedium),
            const SizedBox(height: 8),
            Text(
              ritmo > 0
                  ? 'Allo stesso ritmo (${euro(ritmo)} al mese) in 12 mesi ti restano ${euro(a.prossimoAnnoCent)}.'
                  : 'Quest\'anno le uscite hanno superato le entrate: il piano di risparmio '
                        'ti aiuta a invertire la rotta.',
            ),
            if (a.categoriaSu case (final id, final cent)) ...[
              const SizedBox(height: 6),
              Text(
                'Da tenere d\'occhio: ${t.nome(id)}, ${euro(cent)} in più del ${a.anno - 1}.',
                style: testo.bodyMedium,
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => apriPianoRisparmio(context),
                icon: const Icon(Icons.savings_outlined),
                label: const Text('Apri il piano di risparmio'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
