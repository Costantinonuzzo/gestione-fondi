import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/categorie.dart';
import '../comune/formati.dart';
import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/archivio.dart';
import '../dati/piani.dart';
import '../dati/servizi.dart';
import 'accantonamenti.dart';
import 'piano_risparmio.dart';
import 'scadenze.dart';
import 'viaggi.dart';
import '../comune/fab.dart';
import '../comune/schede.dart';

part 'piani/budget.dart';
part 'piani/obiettivi.dart';
part 'piani/cruscotto.dart';

final _meseAnno = DateFormat('MMMM yyyy', 'it_IT');
String _maiuscola(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Area "Pianifica": scadenze, piano di risparmio del mese, budget del mese
/// per categoria, obiettivi di risparmio, quanto mettere da parte per le spese
/// annuali e quelle previste, viaggi ed eventi.
class Piani extends StatelessWidget {
  const Piani({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: _Barra(),
        body: TabBarView(
          children: [
            Scadenze(incorporata: true),
            PianoRisparmioVista(),
            _Budget(),
            _Obiettivi(),
            DaMettereDaParte(),
            PaginaViaggi(),
          ],
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget implements PreferredSizeWidget {
  const _Barra();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Pianifica'),
      bottom: const BarraSchede(
        schede: [
          Tab(text: 'Scadenze'),
          Tab(text: 'Piano di risparmio'),
          Tab(text: 'Budget del mese'),
          Tab(text: 'Obiettivi di risparmio'),
          Tab(text: 'Da mettere da parte'),
          Tab(text: 'Viaggi ed eventi'),
        ],
      ),
    );
  }
}

/// Stato del budget mostrato con icona e parola, non solo con il colore.
(IconData, String, Color) _statoBudget(BuildContext context, StatoBudget s) {
  final schema = Theme.of(context).colorScheme;
  return switch (s) {
    StatoBudget.ok => (Icons.check_circle_outline, 'In linea', schema.primary),
    StatoBudget.attenzione => (Icons.warning_amber_rounded, 'Attenzione', schema.tertiary),
    StatoBudget.superato => (Icons.error_outline, 'Superato', schema.error),
  };
}

class _Barretta extends StatelessWidget {
  const _Barretta(this.quota, this.colore);
  final double quota;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: quota.clamp(0, 1).toDouble(),
        minHeight: 8,
        color: colore,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        semanticsLabel: 'Quota usata',
      ),
    );
  }
}

Future<int?> _chiediImporto(
  BuildContext context, {
  required String titolo,
  String? spiegazione,
  int? iniziale,
  String conferma = 'Salva',
  bool eliminabile = false,
  ValueNotifier<bool>? riporto,
}) async {
  final testo = TextEditingController(
    text: iniziale == null ? '' : formattaEuro(iniziale, simbolo: '').trim(),
  );
  String? errore;
  // -1 = elimina
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: Text(titolo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (spiegazione != null)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(spiegazione)),
            TextField(
              controller: testo,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Importo (€)', errorText: errore),
            ),
            if (riporto != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Porta l\'avanzo al mese dopo'),
                subtitle: const Text(
                  'Quello che non spendi si aggiunge al limite del mese dopo; se sfori, il mese dopo hai meno.',
                ),
                value: riporto.value,
                onChanged: (v) => aggiorna(() => riporto.value = v),
              ),
          ],
        ),
        actions: [
          if (eliminabile)
            TextButton(onPressed: () => Navigator.pop(context, -1), child: const Text('Togli')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              try {
                final c = centesimiDaTesto(testo.text).abs();
                if (c == 0) throw const FormatException();
                Navigator.pop(context, c);
              } on FormatException {
                aggiorna(() => errore = 'Importo non valido');
              }
            },
            child: Text(conferma),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Budget
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Obiettivi
// ---------------------------------------------------------------------------

/// Quando si arriva all'obiettivo al ritmo degli ultimi 3 mesi.
(IconData, String, Color?) _previsione(AndamentoObiettivo a, ColorScheme schema) {
  final ritmo = a.ritmoMensileCent!;
  final quando = a.dataPrevista;
  if (ritmo <= 0 || quando == null) {
    return (
      Icons.trending_flat_rounded,
      'Negli ultimi 3 mesi non è cresciuto: a questo ritmo non ci arrivi',
      a.scadenza == null ? null : schema.tertiary,
    );
  }
  final oltre = a.mesiOltreScadenza;
  final mese = '${nomeMese(quando.month).toLowerCase()} ${quando.year}';
  return (
    Icons.insights_rounded,
    'Al ritmo degli ultimi 3 mesi (${euro(ritmo)} al mese) ci arrivi a $mese'
        '${oltre == null || oltre == 0
            ? ''
            : oltre > 0
            ? ', $oltre ${oltre == 1 ? 'mese' : 'mesi'} dopo la data'
            : ', in anticipo'}',
    oltre != null && oltre > 0 ? schema.tertiary : null,
  );
}
