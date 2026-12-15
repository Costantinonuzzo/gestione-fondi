import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/moduli.dart';
import '../dati/cruscotto.dart';
import '../dati/servizi.dart';
import 'amici.dart';
import 'consigli.dart';
import 'coppia.dart';
import 'detraibili.dart';
import 'esporta.dart';
import 'garanzie.dart';
import 'giacenze.dart';
import 'patrimonio.dart';
import 'previsione.dart';
import 'salute.dart';
import 'simulatore.dart';
import 'viaggi.dart';

/// Uno strumento: una pagina che non sta nella barra principale.
class Strumento {
  const Strumento(this.id, this.nome, this.icona, this.spiegazione, this.gruppo, this.apri);

  /// Nome interno, quello che si salva tra i preferiti.
  final String id;
  final String nome;
  final IconData icona;
  final String spiegazione;
  final String gruppo;
  final Future<void> Function(BuildContext context) apri;
}

/// Tutti gli strumenti, nell'ordine dei gruppi. La pagina di coppia c'e'
/// solo se c'e' lo spazio di coppia.
List<Strumento> elencoStrumenti({required bool coppia}) => [
  const Strumento(
    'patrimonio',
    'Patrimonio',
    Icons.trending_up_rounded,
    'Conti, beni, investimenti e prestiti: quanto hai e come cambia',
    _risparmi,
    apriPatrimonio,
  ),
  const Strumento(
    'salute',
    'Salute',
    Icons.monitor_heart_outlined,
    'Salute finanziaria: fondo di emergenza e risparmio',
    _risparmi,
    apriSalute,
  ),
  const Strumento(
    'consigli',
    'Consigli',
    Icons.lightbulb_outline,
    'Cosa si può migliorare, dalle tue spese',
    _risparmi,
    apriConsigli,
  ),
  const Strumento('viaggi', 'Viaggi', Icons.flight_takeoff_rounded, 'Viaggi ed eventi con budget', _risparmi, apriViaggi),
  if (coppia)
    const Strumento(
      'coppia',
      'Coppia',
      Icons.balance_rounded,
      'Spese di coppia: chi ha messo quanto',
      _coppia,
      apriCoppia,
    ),
  const Strumento(
    'amici',
    'Amici',
    Icons.people_alt_outlined,
    'Soldi con gli amici e rimborsi attesi',
    _coppia,
    apriAmici,
  ),
  Strumento(
    'detraibili',
    'Spese 730',
    Icons.receipt_long_outlined,
    'Spese detraibili per il 730',
    _tasse,
    (context) => apriDetraibili(context),
  ),
  const Strumento(
    'giacenze',
    'ISEE e bollo',
    Icons.account_balance_outlined,
    'Giacenza media, saldo al 31/12, imposta di bollo e interessi',
    _tasse,
    apriGiacenze,
  ),
  const Strumento(
    'garanzie',
    'Garanzie',
    Icons.verified_user_outlined,
    'Garanzie dei prodotti comprati',
    _tasse,
    apriGaranzie,
  ),
  Strumento(
    'esporta',
    'Esporta',
    Icons.file_download_outlined,
    'Resoconto in Excel o PDF',
    _tasse,
    (context) => apriEsportazione(context),
  ),
  const Strumento(
    'simulatore',
    'E se…',
    Icons.alt_route_rounded,
    'Simulatore: un aumento, un affitto, una rata o una spesa grande',
    _simulazioni,
    apriSimulatore,
  ),
  const Strumento(
    'previsione',
    'Previsione',
    Icons.query_stats_rounded,
    'Come andrà il saldo nei prossimi mesi',
    _simulazioni,
    apriPrevisione,
  ),
];

const _risparmi = 'Risparmi e patrimonio';
const _coppia = 'Coppia e amici';
const _tasse = 'Tasse e documenti';
const _simulazioni = 'Simulazioni';

/// I preferiti che si vedono davvero: senza lo spazio di coppia, al posto di
/// "Coppia" ci sono i consigli (come prima dei preferiti).
List<Strumento> preferitiVisibili(List<String> preferiti, List<Strumento> tutti) {
  final perId = {for (final s in tutti) s.id: s};
  final scelti = <Strumento>[];
  for (final id in preferiti) {
    final s = perId[id] ?? (id == 'coppia' ? perId['consigli'] : null);
    if (s != null && !scelti.contains(s)) scelti.add(s);
  }
  return scelti.take(massimoPreferiti).toList();
}

/// Nel Cruscotto: i quattro strumenti preferiti e "Tutti gli strumenti", in una riga.
class StrumentiPreferiti extends StatefulWidget {
  const StrumentiPreferiti({super.key, required this.coppia});
  final bool coppia;

  @override
  State<StrumentiPreferiti> createState() => _StrumentiPreferitiState();
}

class _StrumentiPreferitiState extends State<StrumentiPreferiti> with Ascolti {
  List<String> _preferiti = preferitiPredefiniti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('preferiti', Servizi.of(context).archivio.cruscotto.preferiti, (p) => _preferiti = p);
  }

  @override
  Widget build(BuildContext context) {
    final scelti = preferitiVisibili(_preferiti, elencoStrumenti(coppia: widget.coppia));
    return GrigliaScorciatoie(
      unaRiga: true,
      voci: [
        for (final s in scelti) Scorciatoia(s.nome, s.icona, () => s.apri(context), spiegazione: s.spiegazione),
        Scorciatoia(
          'Tutti gli strumenti',
          Icons.apps_rounded,
          () => apriStrumenti(context, coppia: widget.coppia),
          spiegazione: 'Tutti gli strumenti, e la scelta dei preferiti',
        ),
      ],
    );
  }
}

Future<void> apriStrumenti(BuildContext context, {required bool coppia}) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => PaginaStrumenti(coppia: coppia)));

/// Tutti gli strumenti divisi in gruppi; la stella sceglie i preferiti del Cruscotto.
class PaginaStrumenti extends StatefulWidget {
  const PaginaStrumenti({super.key, required this.coppia});
  final bool coppia;

  @override
  State<PaginaStrumenti> createState() => _PaginaStrumentiState();
}

class _PaginaStrumentiState extends State<PaginaStrumenti> with Ascolti {
  List<String>? _preferiti;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('preferiti', Servizi.of(context).archivio.cruscotto.preferiti, (p) => _preferiti = p);
  }

  Future<void> _stella(Strumento s, List<Strumento> scelti) async {
    final messaggi = ScaffoldMessenger.of(context);
    final ids = [for (final x in scelti) x.id];
    if (ids.contains(s.id)) {
      ids.remove(s.id);
    } else if (ids.length >= massimoPreferiti) {
      messaggi
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Nel Cruscotto ci stanno 4 preferiti: togline prima uno con la sua stella')),
        );
      return;
    } else {
      ids.add(s.id);
    }
    await Servizi.of(context).archivio.cruscotto.salvaPreferiti(ids);
  }

  @override
  Widget build(BuildContext context) {
    final tutti = elencoStrumenti(coppia: widget.coppia);
    final preferiti = _preferiti;
    final scelti = preferiti == null ? const <Strumento>[] : preferitiVisibili(preferiti, tutti);
    final gruppi = <String, List<Strumento>>{};
    for (final s in tutti) {
      (gruppi[s.gruppo] ??= []).add(s);
    }
    final schema = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Tutti gli strumenti')),
      body: preferiti == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Larghezza(
                  massima: 720,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                        child: Text(
                          'Con la stella scegli i $massimoPreferiti strumenti da tenere nel Cruscotto '
                          '(ora ${scelti.length} di $massimoPreferiti).',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: schema.onSurfaceVariant),
                        ),
                      ),
                      for (final e in gruppi.entries) ...[
                        TitoloGruppo(e.key),
                        ElencoRaggruppato(
                          children: [
                            for (final s in e.value)
                              Card(
                                child: ListTile(
                                  leading: IconaModulo(s.icona),
                                  title: Text(s.nome),
                                  subtitle: Text(s.spiegazione),
                                  onTap: () => s.apri(context),
                                  trailing: scelti.contains(s)
                                      ? IconButton(
                                          tooltip: 'Togli ${s.nome} dai preferiti',
                                          isSelected: true,
                                          icon: Icon(Icons.star_rounded, color: schema.primary),
                                          onPressed: () => _stella(s, scelti),
                                        )
                                      : IconButton(
                                          tooltip: 'Metti ${s.nome} tra i preferiti',
                                          isSelected: false,
                                          icon: const Icon(Icons.star_outline_rounded),
                                          onPressed: () => _stella(s, scelti),
                                        ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
