// Investimenti: righe delle posizioni, composizione per tipo e note.
part of '../investimenti.dart';

class _RigaPosizione extends StatelessWidget {
  const _RigaPosizione({required this.posizione, required this.peso, required this.onTap});
  final Posizione posizione;
  final double peso;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = posizione;
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriApp.of(context);
    final guadagno = p.guadagnoTotaleCent;
    final coloreGuadagno = guadagno < 0
        ? schema.error
        : (guadagno > 0 ? colori.positivo : schema.onSurfaceVariant);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: _PallinoTipo(p.tipo),
      title: Text(p.nome),
      subtitle: Text(
        [
          '${_testoQuantita(p.quantita)} × ${euro(p.prezzoCent)}',
          'carico ${euro(p.prezzoCaricoCent)}',
          if (p.codice case final c? when c.isNotEmpty) c,
          '${_percento(peso, decimali: 0)} del portafoglio',
        ].join(' · '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(euro(p.valoreCent), style: testo.titleSmall?.copyWith(fontFeatures: cifreTabellari)),
          Text(
            '${_conSegno(guadagno)}${p.rendimento == null ? '' : ' (${_percento(p.rendimento!, segno: true)})'}',
            style: testo.bodySmall?.copyWith(color: coloreGuadagno, fontFeatures: cifreTabellari),
          ),
        ],
      ),
    );
  }
}

Color _coloreTipo(ColoriApp colori, TipoStrumento t) => colori.accenti[t.index % colori.accenti.length];

class _PallinoTipo extends StatelessWidget {
  const _PallinoTipo(this.tipo);
  final TipoStrumento tipo;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final testo = Theme.of(context).textTheme;
    return Tooltip(
      message: tipo.nome,
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _coloreTipo(colori, tipo).withValues(alpha: 0.25),
          shape: BoxShape.circle,
        ),
        child: Text(switch (tipo) {
          TipoStrumento.etf => 'ETF',
          TipoStrumento.azione => 'AZ',
          TipoStrumento.fondo => 'FND',
          TipoStrumento.obbligazione => 'OBB',
          TipoStrumento.titoloStato => 'BTP',
          TipoStrumento.cripto => '₿',
          TipoStrumento.altro => '…',
        }, style: testo.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// Barra con i tipi di strumento, il peso sul patrimonio e il bollo.
class _Composizione extends StatelessWidget {
  const _Composizione({required this.quadro});
  final QuadroInvestimenti quadro;

  @override
  Widget build(BuildContext context) {
    final p = quadro.portafoglio;
    final tipi = p.perTipo();
    final testo = Theme.of(context).textTheme;
    final colori = ColoriApp.of(context);
    final grande = p.piuGrande;
    final peso = quadro.pesoSulPatrimonio;
    return SchedaSezione(
      titolo: 'Com\'è composto',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (p.valoreCent > 0)
            Semantics(
              label:
                  'Composizione per tipo: ${tipi.map((t) => '${t.tipo.nome} ${_percento(t.quota)}').join(', ')}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 14,
                  child: Row(
                    children: [
                      for (final t in tipi)
                        if (t.valoreCent > 0)
                          Expanded(
                            flex: t.valoreCent,
                            child: Container(
                              color: _coloreTipo(colori, t.tipo),
                              margin: const EdgeInsets.only(right: 2),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final t in tipi)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: _coloreTipo(colori, t.tipo), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${t.tipo.nome} · ${_percento(t.quota)} · ${euro(t.valoreCent)}',
                      style: testo.bodySmall,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (p.concentrato && grande != null)
            _Nota(
              Icons.pie_chart_outline,
              'La posizione più grande, ${grande.$1.nome}, è il ${_percento(grande.$2, decimali: 0)} del portafoglio.',
            ),
          if (peso != null)
            _Nota(
              Icons.account_balance_wallet_outlined,
              'Il portafoglio è il ${_percento(peso)} del tuo patrimonio netto (${euro(quadro.patrimonioCent)}).',
            ),
          _Nota(
            Icons.receipt_outlined,
            'Imposta di bollo sul deposito titoli: circa ${euro(p.bolloAnnuoCent)} l\'anno (0,20% del valore).',
          ),
        ],
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.icona, this.testo);
  final IconData icona;
  final String testo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icona, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(child: Text(testo, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );
}
