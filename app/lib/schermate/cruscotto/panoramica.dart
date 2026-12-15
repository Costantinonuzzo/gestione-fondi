// Cruscotto: panoramica in alto (saldo, cifre nascondibili) e scorciatoie.
part of '../cruscotto.dart';

/// Riquadro principale: saldo disponibile della sezione e mese in corso,
/// su un fondo che va dal blu pastello al viola.
class _Panoramica extends StatefulWidget {
  const _Panoramica();

  @override
  State<_Panoramica> createState() => _PanoramicaState();
}

class _PanoramicaState extends State<_Panoramica> {
  static final _formatoMese = DateFormat('MMMM', 'it_IT');
  final _ascolti = <StreamSubscription<Object?>>[];
  List<Conto>? _conti;
  TotaliMese _totali = TotaliMese(0, 0);
  final _mese = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolti.isNotEmpty) return;
    final archivio = Servizi.of(context).archivio;
    _ascolti
      ..add(archivio.contiDellaSezione().listen((c) => setState(() => _conti = c)))
      ..add(archivio.totaliMese(_mese).listen((t) => setState(() => _totali = t)));
  }

  @override
  void dispose() {
    for (final a in _ascolti) {
      unawaited(a.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conti = _conti;
    if (conti == null) return const SizedBox(height: 180);
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final inchiostro = colori.testoSuGradiente;
    // disponibile = conti di tutti i giorni; deposito e salvadanai a parte
    final liquidi = conti.where((c) => contoSpendibile(c.tipo)).toList();
    final saldo = liquidi.fold<int>(0, (t, c) => t + c.saldoCent);
    final daParte = conti
        .where((c) => tipiRisparmio.contains(c.tipo))
        .fold<int>(0, (t, c) => t + c.saldoCent);
    final mese = _formatoMese.format(_mese);
    final t = _totali;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 12),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
          Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, size: 18, color: inchiostro),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Saldo disponibile', style: testo.labelLarge?.copyWith(color: inchiostro)),
              ),
              Text(
                '${liquidi.length} ${liquidi.length == 1 ? 'conto' : 'conti'}',
                style: testo.labelMedium?.copyWith(color: inchiostro.withValues(alpha: 0.75)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(saldo),
              style: testo.displaySmall?.copyWith(
                color: saldo < 0 ? schema.error : inchiostro,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (daParte != 0)
            Row(
              children: [
                Icon(Icons.savings_outlined, size: 16, color: inchiostro.withValues(alpha: 0.85)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Messi da parte ${euro(daParte)} (deposito e salvadanai)',
                    style: testo.bodyMedium?.copyWith(color: inchiostro.withValues(alpha: 0.85)),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 14),
          Text(
            '${mese[0].toUpperCase()}${mese.substring(1)} fin qui',
            style: testo.labelMedium?.copyWith(color: inchiostro.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _CifraVelo('Entrate', t.entrateCent, Icons.south_west_rounded, colori.positivo),
              ),
              const SizedBox(width: 8),
              Expanded(child: _CifraVelo('Uscite', t.usciteCent, Icons.north_east_rounded, schema.error)),
              const SizedBox(width: 8),
              Expanded(child: _CifraVelo('Risparmio', t.risparmioCent, Icons.savings_outlined, colori.viola)),
            ],
          ),
          if (t.accantonatoCent > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Di cui ${euro(t.accantonatoCent)} messi da parte (risparmi e investimenti): '
              'non contano come uscite.',
              style: testo.bodySmall?.copyWith(color: inchiostro.withValues(alpha: 0.8)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una cifra del mese su un riquadrino chiaro sopra il gradiente.
class _CifraVelo extends StatelessWidget {
  const _CifraVelo(this.etichetta, this.centesimi, this.icona, this.colore);
  final String etichetta;
  final int centesimi;
  final IconData icona;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final testo = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      decoration: BoxDecoration(color: colori.velo, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icona, size: 14, color: colore),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    etichetta,
                    style: testo.labelSmall?.copyWith(color: colori.testoSuGradiente.withValues(alpha: 0.8)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              euro(centesimi),
              style: testo.titleSmall?.copyWith(color: colori.testoSuGradiente, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scorciatoie verso le pagine che non stanno nella barra principale.
class _Strumenti extends StatelessWidget {
  const _Strumenti({required this.coppia});
  final bool coppia;

  @override
  Widget build(BuildContext context) {
    final c = ColoriApp.of(context);
    return GrigliaScorciatoie(
      voci: [
        Scorciatoia('Patrimonio', Icons.trending_up_rounded, c.blu, () => apriPatrimonio(context)),
        Scorciatoia(
          'Salute',
          Icons.monitor_heart_outlined,
          c.menta,
          () => apriSalute(context),
          spiegazione: 'Salute finanziaria: fondo di emergenza e risparmio',
        ),
        if (coppia)
          Scorciatoia(
            'Coppia',
            Icons.balance_rounded,
            c.viola,
            () => apriCoppia(context),
            spiegazione: 'Spese di coppia: chi ha messo quanto',
          )
        else
          Scorciatoia('Consigli', Icons.lightbulb_outline, c.viola, () => apriConsigli(context)),
        Scorciatoia(
          'E se…',
          Icons.alt_route_rounded,
          c.blu,
          () => apriSimulatore(context),
          spiegazione: 'Simulatore: un aumento, un affitto, una rata o una spesa grande',
        ),
        Scorciatoia(
          'Amici',
          Icons.people_alt_outlined,
          c.pesca,
          () => apriAmici(context),
          spiegazione: 'Soldi con gli amici e rimborsi attesi',
        ),
        Scorciatoia(
          'Garanzie',
          Icons.verified_user_outlined,
          c.menta,
          () => apriGaranzie(context),
          spiegazione: 'Garanzie dei prodotti comprati',
        ),
        Scorciatoia(
          'Viaggi',
          Icons.flight_takeoff_rounded,
          c.rosa,
          () => apriViaggi(context),
          spiegazione: 'Viaggi ed eventi con budget',
        ),
        Scorciatoia(
          'Spese 730',
          Icons.receipt_long_outlined,
          c.ambra,
          () => apriDetraibili(context),
          spiegazione: 'Spese detraibili per il 730',
        ),
        Scorciatoia(
          'ISEE e bollo',
          Icons.account_balance_outlined,
          c.viola,
          () => apriGiacenze(context),
          spiegazione: 'Giacenza media, saldo al 31/12, imposta di bollo e interessi',
        ),
        Scorciatoia(
          'Esporta',
          Icons.file_download_outlined,
          c.blu,
          () => apriEsportazione(context),
          spiegazione: 'Resoconto in Excel o PDF',
        ),
      ],
    );
  }
}
