import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

const _icone = <String, IconData>{
  'casa': Icons.home_outlined,
  'utenze': Icons.bolt_outlined,
  'telefonia': Icons.wifi,
  'servizi_casa': Icons.cleaning_services_outlined,
  'veicoli': Icons.directions_car_outlined,
  'trasporti': Icons.directions_bus_outlined,
  'assicurazioni': Icons.shield_outlined,
  'streaming': Icons.live_tv_outlined,
  'digitale': Icons.cloud_outlined,
  'altri_abbonamenti': Icons.card_membership_outlined,
  'salute': Icons.medical_services_outlined,
  'sport': Icons.fitness_center,
  'figli': Icons.child_care_outlined,
  'famiglia': Icons.family_restroom,
  'animali': Icons.pets,
  'istruzione': Icons.school_outlined,
  'tempo_libero': Icons.theater_comedy_outlined,
  'tasse': Icons.account_balance_outlined,
  'banca': Icons.credit_card,
  'prestiti': Icons.request_quote_outlined,
  'risparmio': Icons.savings_outlined,
  'lavoro': Icons.work_outline,
  'donazioni': Icons.volunteer_activism_outlined,
  'entrate': Icons.payments_outlined,
  'altro': Icons.more_horiz,
};

IconData iconaSettore(String chiave) => _icone[chiave] ?? Icons.label_outline;

/// Apre il catalogo dei pagamenti abituali, diviso per settore e con ricerca.
Future<VoceSettore?> scegliVoceSettore(BuildContext context, {VoceSettore? attuale}) {
  final stretto = MediaQuery.sizeOf(context).width < 600;
  final contenuto = _SceltaVoce(attuale: attuale);
  return showDialog<VoceSettore>(
    context: context,
    builder: (context) => stretto
        ? Dialog.fullscreen(child: contenuto)
        : Dialog(child: SizedBox(width: 560, height: 720, child: contenuto)),
  );
}

class _SceltaVoce extends StatefulWidget {
  const _SceltaVoce({this.attuale});
  final VoceSettore? attuale;

  @override
  State<_SceltaVoce> createState() => _SceltaVoceState();
}

class _SceltaVoceState extends State<_SceltaVoce> {
  String _cerca = '';

  Widget _voce(VoceSettore v, {bool conSettore = false}) {
    final selezionata = v.chiave == widget.attuale?.chiave;
    final dettagli = [if (conSettore) settore(v.settore).nome, ?v.esempi].join(' · ');
    return ListTile(
      dense: true,
      selected: selezionata,
      contentPadding: EdgeInsets.only(left: conSettore ? 16 : 56, right: 16),
      leading: conSettore ? Icon(iconaSettore(v.settore)) : null,
      title: Text(v.nome),
      subtitle: dettagli.isEmpty ? null : Text(dettagli),
      trailing: selezionata ? const Icon(Icons.check) : null,
      onTap: () => Navigator.pop(context, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Che pagamento è?'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Chiudi',
          onPressed: () => Navigator.pop(context),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              autoFocus: MediaQuery.sizeOf(context).width >= 600,
              hintText: 'Cerca (es. luce, bollo, Netflix, palestra)',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _cerca = v),
            ),
          ),
        ),
      ),
      body: _cerca.trim().isEmpty ? _perSettore() : _risultati(),
    );
  }

  Widget _perSettore() {
    return ListView(
      children: [
        for (final s in settori)
          ExpansionTile(
            leading: Icon(iconaSettore(s.chiave)),
            title: Text(s.nome),
            subtitle: Text('${vociDelSettore(s.chiave).length} voci'),
            initiallyExpanded: widget.attuale?.settore == s.chiave,
            children: [for (final v in vociDelSettore(s.chiave)) _voce(v)],
          ),
      ],
    );
  }

  Widget _risultati() {
    final trovate = cercaVoci(_cerca);
    if (trovate.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nessuna voce trovata.\nScegli "Altra spesa fissa" in "Altre scadenze" e dagli il nome che vuoi.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(children: [for (final v in trovate) _voce(v, conSettore: true)]);
  }
}
