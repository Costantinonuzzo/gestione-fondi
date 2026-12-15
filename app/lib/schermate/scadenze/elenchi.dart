// Scadenze: riepilogo, proposte, in arrivo, per settore ed elenco completo.
part of '../scadenze.dart';

class _Riepilogo extends StatelessWidget {
  const _Riepilogo(this.elenco);
  final List<Scadenza> elenco;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final oggi = DateTime.now();
    final tra30 = DateTime(oggi.year, oggi.month, oggi.day + 30);
    final uscite = elenco.where((x) => !x.entrata);
    final fisseMese = uscite.fold<int>(0, (t, x) => t + x.mensileCent);
    final entrateMese = elenco.where((x) => x.entrata).fold<int>(0, (t, x) => t + x.mensileCent);
    final prossime = uscite
        .where((x) => x.stato.prossima != null && !x.stato.prossima!.isAfter(tra30))
        .fold<int>(0, (t, x) => t + x.importoCent);
    final stretto = schermoStretto(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Riquadro(stretto ? 'Fisse al mese' : 'Spese fisse al mese', fisseMese, schema.error)),
        const SizedBox(width: 8),
        Expanded(
          child: Riquadro(
            stretto ? 'Nei prossimi 30 giorni' : 'Da pagare nei prossimi 30 giorni',
            prossime,
            schema.tertiary,
          ),
        ),
        if (entrateMese != 0) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Riquadro(stretto ? 'Entrate fisse' : 'Entrate fisse al mese', entrateMese, schema.primary),
          ),
        ],
      ],
    );
  }
}

class _Proposte extends StatelessWidget {
  const _Proposte(this.proposte, {required this.onAggiungi});
  final List<RicorrenzaProposta> proposte;
  final ValueChanged<RicorrenzaProposta> onAggiungi;

  @override
  Widget build(BuildContext context) {
    // sul telefono l'importo sta nella descrizione, a destra resta solo "Aggiungi"
    final stretto = schermoStretto(context);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: Text('Trovati ${proposte.length} pagamenti ricorrenti nei movimenti'),
              subtitle: const Text(
                'Aggiungili come scadenze per vederli arrivare e tenerli sotto controllo.',
              ),
            ),
            for (final (p, voce) in [
              for (final p in proposte)
                (p, riconosciFornitore('${p.testo} ${p.nome}', importoCent: p.importoCent)?.voce),
            ])
              ListTile(
                dense: true,
                leading: Icon(iconaSettore(voce?.settore ?? (p.entrata ? 'entrate' : 'altro'))),
                title: Text(p.nome),
                subtitle: Text(
                  [
                    if (stretto) euro(p.importoCent),
                    ?voce?.nome,
                    descriviFrequenza(p.frequenza, p.inizio),
                    if (p.prossima != null) 'prossimo ${data(p.prossima!)}',
                    if (p.importoVariabile) 'importo variabile',
                  ].join(' · '),
                ),
                trailing: stretto
                    ? TextButton(onPressed: () => onAggiungi(p), child: const Text('Aggiungi'))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(euro(p.importoCent)),
                          const SizedBox(width: 8),
                          TextButton(onPressed: () => onAggiungi(p), child: const Text('Aggiungi')),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tredicesima e quattordicesima da aggiungere alle entrate previste.
class _ProposteMensilita extends StatelessWidget {
  const _ProposteMensilita(this.proposte, {required this.onAggiungi, required this.onScarta});
  final List<ProposteMensilita> proposte;
  final ValueChanged<RicorrenzaProposta> onAggiungi;
  final ValueChanged<ProposteMensilita> onScarta;

  Widget _bottoni(ProposteMensilita x) => Wrap(
    spacing: 4,
    children: [
      TextButton(onPressed: () => onScarta(x), child: const Text('Non ce l\'ho')),
      TextButton(onPressed: () => onAggiungi(x.proposta), child: const Text('Aggiungi')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final stretto = schermoStretto(context);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ListTile(
              leading: Icon(Icons.card_giftcard_outlined),
              title: Text('Tredicesima e quattordicesima'),
              subtitle: Text(
                'Aggiungile alle entrate previste: la previsione e il calendario del saldo ne terranno conto.',
              ),
            ),
            for (final x in proposte) ...[
              ListTile(
                dense: true,
                leading: const Icon(Icons.payments_outlined),
                title: Text('${x.mensilita.tipo.nome}: circa ${euro(x.mensilita.importoCent)}'),
                subtitle: Text(switch (x.mensilita) {
                  PropostaMensilita(trovata: false) =>
                    'Non trovata nei movimenti: stimata come uno stipendio, a dicembre',
                  PropostaMensilita(insiemeAlloStipendio: true, data: final giorno) =>
                    'Arrivata insieme allo stipendio il ${data(giorno)}',
                  PropostaMensilita(data: final giorno) => 'Arrivata il ${data(giorno)}',
                }),
                // sul telefono i due bottoni vanno sotto, di fianco non ci stanno
                trailing: stretto ? null : _bottoni(x),
              ),
              if (stretto)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Align(alignment: Alignment.centerRight, child: _bottoni(x)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String _quando(DateTime d) {
  final oggi = DateTime.now();
  final giorni = giorniTra(oggi, d);
  return switch (giorni) {
    0 => 'oggi',
    1 => 'domani',
    -1 => 'ieri',
    > 1 => 'tra $giorni giorni',
    _ => '${-giorni} giorni fa',
  };
}

class _InArrivo extends StatelessWidget {
  const _InArrivo(this.elenco, {required this.onTap});
  final List<Scadenza> elenco;
  final ValueChanged<Scadenza> onTap;

  @override
  Widget build(BuildContext context) {
    final oggi = DateTime.now();
    final tra30 = DateTime(oggi.year, oggi.month, oggi.day + 30);
    final vicine = [
      for (final x in elenco)
        if (x.stato.prossima != null && !x.stato.prossima!.isAfter(tra30)) x,
    ];
    if (vicine.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text('Nei prossimi 30 giorni', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final x in vicine) _RigaScadenza(x, onTap: () => onTap(x), mostraQuando: true),
      ],
    );
  }
}

/// Quanto pesa ogni settore sulle spese fisse del mese.
class _PerSettore extends StatelessWidget {
  const _PerSettore(this.elenco);
  final List<Scadenza> elenco;

  @override
  Widget build(BuildContext context) {
    final perSettore = <String, int>{};
    for (final x in elenco.where((x) => !x.entrata && !x.unaTantum)) {
      perSettore.update(
        x.settore.chiave,
        (v) => v + x.mensileCent.abs(),
        ifAbsent: () => x.mensileCent.abs(),
      );
    }
    if (perSettore.length < 2) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Spese fisse al mese per settore', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            BarreOrdinate(
              altre: (n) => 'Altri $n settori',
              voci: [
                for (final e in perSettore.entries)
                  VoceBarra(etichetta: settore(e.key).nome, valoreCent: e.value, icona: iconaSettore(e.key)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tutte extends StatelessWidget {
  const _Tutte(this.elenco, {required this.onTap});
  final List<Scadenza> elenco;
  final ValueChanged<Scadenza> onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final perSettore = <String, List<Scadenza>>{};
    for (final x in elenco) {
      if (!x.unaTantum) (perSettore[x.settore.chiave] ??= []).add(x);
    }
    // quelle una volta sola, finche' non sono passate
    final previste = [
      for (final x in elenco)
        if (x.unaTantum && x.stato.prossima != null) x,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (previste.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Spese previste una volta sola', style: testo.titleMedium),
          const SizedBox(height: 4),
          for (final x in previste) _RigaScadenza(x, onTap: () => onTap(x), mostraQuando: true),
        ],
        const SizedBox(height: 20),
        Text('Tutte le scadenze', style: testo.titleMedium),
        for (final s in settori)
          if (perSettore[s.chiave] case final gruppo?) ...[
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Row(
                children: [
                  Icon(iconaSettore(s.chiave), size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.nome, style: testo.labelLarge)),
                  Text(
                    '${euro(gruppo.fold<int>(0, (t, x) => t + x.mensileCent).abs())} al mese',
                    style: testo.labelLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ),
            for (final x in gruppo) _RigaScadenza(x, onTap: () => onTap(x)),
          ],
      ],
    );
  }
}

class _RigaScadenza extends StatelessWidget {
  const _RigaScadenza(this.x, {required this.onTap, this.mostraQuando = false});
  final Scadenza x;
  final VoidCallback onTap;
  final bool mostraQuando;

  static final _giornoMese = DateFormat('d MMM', 'it_IT');

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final prossima = x.stato.prossima;
    final daVerificare = x.stato.stato == StatoPagamento.daVerificare;
    final dettagli = [
      if (daVerificare)
        'pagamento del ${data(x.stato.scadenzaAperta!)} non ancora tra i movimenti'
      else if (prossima != null && mostraQuando)
        _quando(prossima)
      else
        x.descrizioneFrequenza,
      if (x.conto != null) x.conto!,
      if (x.importoStimato) 'importo stimato',
    ].join(' · ');
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: SizedBox(
          width: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (daVerificare)
                Icon(Icons.warning_amber_rounded, color: schema.error)
              else
                Text(
                  prossima == null ? '—' : _giornoMese.format(prossima),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
            ],
          ),
        ),
        title: Text(x.nome),
        subtitle: Text(dettagli),
        trailing: Text(
          '${x.importoStimato ? '~' : ''}${euro(x.importoCent)}',
          style: TextStyle(
            color: x.entrata ? schema.primary : schema.error,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
