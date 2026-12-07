import 'package:material_ui/material_ui.dart';

import 'schermate/importa_revolut.dart';
import 'schermate/in_arrivo.dart';

/// Struttura principale: barra laterale su PC e tablet, barra in basso su telefono.
class Guscio extends StatefulWidget {
  const Guscio({super.key});

  @override
  State<Guscio> createState() => _GuscioState();
}

class _Sezione {
  const _Sezione(this.titolo, this.icona, this.iconaSelezionata, this.pagina);
  final String titolo;
  final IconData icona;
  final IconData iconaSelezionata;
  final Widget pagina;
}

const _sezioni = <_Sezione>[
  _Sezione('Cruscotto', Icons.dashboard_outlined, Icons.dashboard,
      InArrivo(titolo: 'Cruscotto', descrizione: 'Saldi, patrimonio, entrate e uscite del mese e grafici per categoria.')),
  _Sezione('Movimenti', Icons.receipt_long_outlined, Icons.receipt_long,
      InArrivo(titolo: 'Movimenti', descrizione: 'Elenco, ricerca e inserimento rapido dei movimenti con categorie e split.')),
  _Sezione('Scadenze', Icons.event_outlined, Icons.event,
      InArrivo(titolo: 'Scadenze', descrizione: 'Abbonamenti, bollette, affitto, bollo e canoni con promemoria.')),
  _Sezione('Obiettivi', Icons.savings_outlined, Icons.savings,
      InArrivo(titolo: 'Obiettivi', descrizione: 'Obiettivi di risparmio della coppia con le quote di ciascuno.')),
  _Sezione('Importa', Icons.upload_file_outlined, Icons.upload_file, ImportaRevolut()),
];

class _GuscioState extends State<Guscio> {
  int _indice = 0;

  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width >= 840;
    final pagina = _sezioni[_indice].pagina;

    if (largo) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: MediaQuery.sizeOf(context).width >= 1200,
              selectedIndex: _indice,
              onDestinationSelected: (i) => setState(() => _indice = i),
              labelType: MediaQuery.sizeOf(context).width >= 1200
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: [
                for (final s in _sezioni)
                  NavigationRailDestination(
                    icon: Icon(s.icona),
                    selectedIcon: Icon(s.iconaSelezionata),
                    label: Text(s.titolo),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: pagina),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(child: pagina),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: (i) => setState(() => _indice = i),
        destinations: [
          for (final s in _sezioni)
            NavigationDestination(
              icon: Icon(s.icona),
              selectedIcon: Icon(s.iconaSelezionata),
              label: s.titolo,
            ),
        ],
      ),
    );
  }
}
