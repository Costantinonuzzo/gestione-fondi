// Profilo: avvisi e promemoria su questo dispositivo.
part of '../profilo.dart';

Future<void> apriAvvisi(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Avvisi')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: const [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
            child: Text(
              'Valgono su questo dispositivo. Le notifiche arrivano quando succede qualcosa '
              'che merita attenzione, senza ripetersi.',
            ),
          ),
          SezioneAvvisi(),
        ],
      ),
    ),
  ),
);

/// Avvisi su movimenti e budget, su questo dispositivo.
class SezioneAvvisi extends StatefulWidget {
  const SezioneAvvisi({super.key});

  @override
  State<SezioneAvvisi> createState() => _SezioneAvvisiState();
}

class _SezioneAvvisiState extends State<SezioneAvvisi> {
  SoglieAvvisi? _soglie;
  bool _sfondo = true;
  Future<void> _salvataggio = Future.value();

  static const _grandi = [0, 5000, 10000, 15000, 20000, 30000, 50000];
  static const _cointestato = [0, 2000, 5000, 10000, 20000];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_soglie == null) unawaited(_carica());
  }

  Future<void> _carica() async {
    final a = Servizi.of(context).archivio.avvisi;
    final soglie = await a.soglie();
    final sfondo = await a.inSfondo();
    if (mounted) {
      setState(() {
        _soglie = soglie;
        _sfondo = sfondo;
      });
    }
  }

  Future<void> _cambia({
    bool? nuovi,
    int? grande,
    int? cointestato,
    bool? doppi,
    bool? budget,
    bool? coppia,
    bool? settimana,
    bool? amici,
    bool? garanzie,
    bool? risparmi,
    bool? meseFinito,
  }) async {
    final servizi = Servizi.of(context);
    final s = _soglie!;
    final nuove = SoglieAvvisi(
      nuoviMovimenti: nuovi ?? s.nuoviMovimenti,
      spesaGrandeCent: grande ?? s.spesaGrandeCent,
      cointestatoCent: cointestato ?? s.cointestatoCent,
      addebitiDoppi: doppi ?? s.addebitiDoppi,
      budget: budget ?? s.budget,
      resocontoCoppia: coppia ?? s.resocontoCoppia,
      riepilogoSettimana: settimana ?? s.riepilogoSettimana,
      amici: amici ?? s.amici,
      garanzie: garanzie ?? s.garanzie,
      risparmi: risparmi ?? s.risparmi,
      riepilogoMese: meseFinito ?? s.riepilogoMese,
    );
    // subito sullo schermo; i salvataggi vanno in fila, cosi' due tocchi
    // ravvicinati non si sovrascrivono a vicenda
    setState(() => _soglie = nuove);
    final salvataggio = _salvataggio.then((_) => servizi.archivio.avvisi.impostaSoglie(nuove));
    _salvataggio = salvataggio.catchError((Object _) {});
    await salvataggio;
    await servizi.avvisi?.canale.chiediPermesso();
  }

  Future<void> _cambiaSfondo(bool attivo) async {
    final servizi = Servizi.of(context);
    await servizi.archivio.avvisi.impostaInSfondo(attivo);
    await LavoroInSfondo.imposta(attivo: attivo);
    await _carica();
  }

  String _soglia(int cent) => cent == 0 ? 'Mai' : 'Da ${euro(cent).replaceFirst(',00', '')}';

  Widget _scelta(int valore, List<int> scelte, ValueChanged<int> cambia) => DropdownButton<int>(
    value: scelte.contains(valore) ? valore : null,
    hint: Text(_soglia(valore)),
    onChanged: (v) {
      if (v != null) cambia(v);
    },
    items: [for (final v in scelte) DropdownMenuItem(value: v, child: Text(_soglia(v)))],
  );

  @override
  Widget build(BuildContext context) {
    final s = _soglie;
    if (s == null) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.fiber_new_outlined),
            title: const Text('Movimenti nuovi'),
            subtitle: const Text('Un riepilogo quando arrivano movimenti dalla banca e l\'app non è aperta'),
            value: s.nuoviMovimenti,
            onChanged: (v) => _cambia(nuovi: v),
          ),
          ListTile(
            leading: const Icon(Icons.priority_high),
            title: const Text('Spese grandi'),
            subtitle: const Text('Su qualsiasi conto, tranne bollette e abbonamenti già noti'),
            trailing: _scelta(s.spesaGrandeCent, _grandi, (v) => _cambia(grande: v)),
          ),
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: const Text('Spese sul conto cointestato'),
            subtitle: const Text('Quelle che non hai inserito tu, così sai cosa esce dal conto comune'),
            trailing: _scelta(s.cointestatoCent, _cointestato, (v) => _cambia(cointestato: v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.content_copy_outlined),
            title: const Text('Possibili addebiti doppi'),
            subtitle: const Text('Stesso importo e stessa descrizione sullo stesso conto entro 2 giorni'),
            value: s.addebitiDoppi,
            onChanged: (v) => _cambia(doppi: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.pie_chart_outline),
            title: const Text('Budget'),
            subtitle: const Text(
              'Quando una categoria arriva all\'80% del limite del mese e quando lo supera',
            ),
            value: s.budget,
            onChanged: (v) => _cambia(budget: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.favorite_outline),
            title: const Text('Resoconto di coppia'),
            subtitle: const Text('A inizio mese: quanto avete speso insieme il mese prima e chi deve a chi'),
            value: s.resocontoCoppia,
            onChanged: (v) => _cambia(coppia: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.date_range_outlined),
            title: const Text('Riepilogo della settimana'),
            subtitle: const Text(
              'La domenica sera: quanto hai speso, le categorie più pesanti e cosa arriva la settimana dopo',
            ),
            value: s.riepilogoSettimana,
            onChanged: (v) => _cambia(settimana: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.calendar_month_outlined),
            title: const Text('Riepilogo del mese'),
            subtitle: const Text(
              'Il primo del mese: entrate, spese, soldi messi da parte e interessi del mese finito',
            ),
            value: s.riepilogoMese,
            onChanged: (v) => _cambia(meseFinito: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.people_alt_outlined),
            title: const Text('Amici e rimborsi'),
            subtitle: const Text(
              'Il giorno del promemoria chi ti deve ancora qualcosa, i rimborsi in ritardo '
              'e i soldi che sembrano tornati',
            ),
            value: s.amici,
            onChanged: (v) => _cambia(amici: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.verified_user_outlined),
            title: const Text('Garanzie in scadenza'),
            subtitle: const Text('Un mese prima che scada la garanzia di un prodotto comprato'),
            value: s.garanzie,
            onChanged: (v) => _cambia(garanzie: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.savings_outlined),
            title: const Text('Prima i risparmi'),
            subtitle: const Text(
              'Quando arriva lo stipendio: quanto spostare sui risparmi secondo il piano del mese',
            ),
            value: s.risparmi,
            onChanged: (v) => _cambia(risparmi: v),
          ),
          if (LavoroInSfondo.supportato)
            SwitchListTile(
              secondary: const Icon(Icons.sync),
              title: const Text('Controlla anche ad app chiusa'),
              subtitle: const Text(
                'Circa ogni 6 ore il telefono legge i movimenti dalla banca e manda gli avvisi, '
                'anche senza aprire l\'app',
              ),
              value: _sfondo,
              onChanged: _cambiaSfondo,
            ),
        ],
      ),
    );
  }
}

/// Promemoria delle scadenze su questo dispositivo.
class _Promemoria extends StatefulWidget {
  const _Promemoria();

  @override
  State<_Promemoria> createState() => _PromemoriaState();
}

class _PromemoriaState extends State<_Promemoria> {
  bool? _attivi;
  int _ora = 9;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_attivi == null) unawaited(_carica());
  }

  Future<void> _carica() async {
    final p = Servizi.of(context).archivio.promemoria;
    final attivi = await p.attivi();
    final ora = await p.ora();
    if (mounted) {
      setState(() {
        _attivi = attivi;
        _ora = ora;
      });
    }
  }

  Future<void> _cambia({bool? attivi, int? ora}) async {
    final servizi = Servizi.of(context);
    final p = servizi.archivio.promemoria;
    if (attivi != null) {
      await p.impostaAttivi(attivi);
      if (attivi) await servizi.promemoria?.canale.chiediPermesso();
    }
    if (ora != null) await p.impostaOra(ora);
    await _carica();
    await servizi.promemoria?.aggiorna();
  }

  Future<void> _prova() async {
    final gestore = Servizi.of(context).promemoria;
    final messaggi = ScaffoldMessenger.of(context);
    final permesso = await gestore?.prova() ?? false;
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          permesso
              ? 'Notifica di prova inviata.'
              : 'Le notifiche sono bloccate: abilitale nelle impostazioni del telefono per questa app.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final attivi = _attivi;
    if (attivi == null) return const SizedBox.shrink();
    final programmabile = Servizi.of(context).promemoria?.canale.programmabile ?? false;
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Promemoria delle scadenze'),
            subtitle: Text(
              'Ti avvisa prima di bollette, abbonamenti, affitto e le altre scadenze, nei giorni scelti '
              'in ciascuna (di solito 7 giorni e 1 giorno prima).'
              '${programmabile ? '' : ' Su questo computer gli avvisi arrivano quando l\'app è aperta.'}',
            ),
            value: attivi,
            onChanged: (v) => _cambia(attivi: v),
          ),
          ListTile(
            enabled: attivi,
            leading: const Icon(Icons.schedule),
            title: const Text('Ora degli avvisi'),
            trailing: DropdownButton<int>(
              value: _ora,
              onChanged: attivi ? (v) => _cambia(ora: v) : null,
              items: [
                for (final o in const [7, 8, 9, 10, 12, 14, 18, 20, 21])
                  DropdownMenuItem(value: o, child: Text('${o.toString().padLeft(2, '0')}:00')),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextButton.icon(
                onPressed: attivi ? _prova : null,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Prova una notifica'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
