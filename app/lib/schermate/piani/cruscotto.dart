// Pianifica: i moduli "Budget del mese" e "Obiettivi di risparmio" del Cruscotto.
part of '../piani.dart';

Future<void> _apriBudget(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(appBar: AppBar(title: const Text('Budget del mese')), body: const _Budget()),
  ),
);

Future<void> _apriObiettivi(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(appBar: AppBar(title: const Text('Obiettivi di risparmio')), body: const _Obiettivi()),
  ),
);

/// Il budget del mese nel Cruscotto: per ogni spazio con dei limiti il totale
/// e le tre categorie piu' vicine al loro limite.
class RiquadroBudget extends StatefulWidget {
  const RiquadroBudget({super.key});

  @override
  State<RiquadroBudget> createState() => _RiquadroBudgetState();
}

class _RiquadroBudgetState extends State<RiquadroBudget> with Ascolti {
  List<Spazio>? _spazi;
  final _budget = <String, BudgetMese>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    ascolta('spazi', archivio.spazi, (s) {
      _spazi = s;
      for (final x in s) {
        ascolta('budget-${x.id}', () => archivio.piani.budget(x.id), (b) => _budget[x.id] = b);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final spazi = _spazi;
    if (spazi == null) return const SizedBox.shrink();
    final conLimiti = [
      for (final s in spazi)
        if (_budget[s.id] case final b? when b.righe.isNotEmpty) (s, b),
    ];
    final titolo = TitoloGruppo(
      'Budget del mese',
      azione: conLimiti.isEmpty ? null : 'Apri',
      onAzione: () => _apriBudget(context),
    );
    if (conLimiti.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titolo,
          RigaModulo(
            icona: Icons.speed_rounded,
            titolo: 'Nessun limite di spesa',
            sottotitolo: 'Scegli quanto spendere al massimo ogni mese in una categoria',
            onTap: () => _apriBudget(context),
          ),
        ],
      );
    }
    final oggi = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        titolo,
        for (final (s, b) in conLimiti)
          ElencoRaggruppato(
            titolo: conLimiti.length > 1 ? (s.condiviso ? s.nome : 'Personale') : null,
            margine: const EdgeInsets.only(bottom: 8),
            children: [
              _RigaBudgetBreve(
                'Tutti i limiti',
                AndamentoBudget(limiteCent: b.limiteCent, spesoCent: b.spesoCent, mese: b.mese, oggi: oggi),
                totale: true,
                onTap: () => _apriBudget(context),
              ),
              for (final r in ([...b.righe]..sort((x, y) => y.andamento.quota.compareTo(x.andamento.quota))).take(3))
                _RigaBudgetBreve(r.nome, r.andamento, onTap: () => _apriBudget(context)),
            ],
          ),
      ],
    );
  }
}

class _RigaBudgetBreve extends StatelessWidget {
  const _RigaBudgetBreve(this.nome, this.a, {required this.onTap, this.totale = false});
  final String nome;
  final AndamentoBudget a;
  final VoidCallback onTap;
  final bool totale;

  @override
  Widget build(BuildContext context) {
    final (icona, etichetta, colore) = _statoBudget(context, a.stato);
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      nome,
                      style: totale ? testo.titleSmall?.copyWith(fontWeight: FontWeight.w700) : testo.titleSmall,
                    ),
                  ),
                  Icon(icona, size: 16, color: colore),
                  const SizedBox(width: 4),
                  Text(etichetta, style: testo.labelMedium?.copyWith(color: colore)),
                ],
              ),
              const SizedBox(height: 6),
              _Barretta(a.quota, a.stato == StatoBudget.superato ? colore : schema.primary),
              const SizedBox(height: 4),
              Text(
                [
                  'Speso ${euro(a.spesoCent)} di ${euro(a.limiteCent)}',
                  if (a.restanteCent >= 0) 'restano ${euro(a.restanteCent)}' else 'oltre di ${euro(-a.restanteCent)}',
                ].join(' · '),
                style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gli obiettivi di risparmio nel Cruscotto: prima quelli ancora da
/// raggiungere, dal piu' vicino alla scadenza; al massimo quattro.
class RiquadroObiettivi extends StatefulWidget {
  const RiquadroObiettivi({super.key});

  @override
  State<RiquadroObiettivi> createState() => _RiquadroObiettiviState();
}

class _RiquadroObiettiviState extends State<RiquadroObiettivi> with Ascolti {
  List<Obiettivo>? _elenco;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('obiettivi', Servizi.of(context).archivio.piani.obiettivi, (o) => _elenco = o);
  }

  @override
  Widget build(BuildContext context) {
    final elenco = _elenco;
    if (elenco == null) return const SizedBox.shrink();
    final titolo = TitoloGruppo(
      'Obiettivi di risparmio',
      azione: elenco.isEmpty ? null : (elenco.length > 4 ? 'Tutti (${elenco.length})' : 'Apri'),
      onAzione: () => _apriObiettivi(context),
    );
    if (elenco.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titolo,
          RigaModulo(
            icona: Icons.flag_outlined,
            titolo: 'Nessun obiettivo ancora',
            sottotitolo: 'Un viaggio, il fondo emergenze, una macchina nuova',
            onTap: () => _apriObiettivi(context),
          ),
        ],
      );
    }
    final lontano = DateTime(9999);
    final ordinati = [...elenco]
      ..sort((a, b) {
        final raggiunti = (a.andamento.raggiunto ? 1 : 0) - (b.andamento.raggiunto ? 1 : 0);
        if (raggiunti != 0) return raggiunti;
        return (a.scadenza ?? lontano).compareTo(b.scadenza ?? lontano);
      });
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final positivo = ColoriApp.of(context).positivo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        titolo,
        ElencoRaggruppato(
          children: [
            for (final o in ordinati.take(4))
              Card(
                child: InkWell(
                  onTap: () => _apriObiettivi(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(o.nome, style: testo.titleSmall)),
                            if (o.andamento.raggiunto) ...[
                              Icon(Icons.check_circle_outline, size: 16, color: positivo),
                              const SizedBox(width: 4),
                              Text('Raggiunto', style: testo.labelMedium?.copyWith(color: positivo)),
                            ] else if (o.andamento.scaduto) ...[
                              Icon(Icons.error_outline, size: 16, color: schema.error),
                              const SizedBox(width: 4),
                              Text('Scaduto', style: testo.labelMedium?.copyWith(color: schema.error)),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        _Barretta(o.andamento.quota, o.andamento.raggiunto ? positivo : schema.primary),
                        const SizedBox(height: 4),
                        Text(
                          [
                            '${euro(o.andamento.versatoCent)} di ${euro(o.andamento.obiettivoCent)}',
                            if (!o.andamento.raggiunto && o.andamento.alMeseCent != null)
                              '${euro(o.andamento.alMeseCent!)} al mese',
                            if (!o.andamento.raggiunto && o.scadenza != null) 'entro ${_meseAnno.format(o.scadenza!)}',
                          ].join(' · '),
                          style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
