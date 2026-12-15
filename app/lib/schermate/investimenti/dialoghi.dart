// Investimenti: dialoghi per posizioni, prezzi, acquisti e vendite.
part of '../investimenti.dart';

/// Chiede i dati di una posizione nuova o da modificare; null se annullato.
Future<Posizione?> apriPosizione(BuildContext context, {Posizione? attuale, required DateTime oggi}) =>
    showDialog<Posizione>(
      context: context,
      builder: (_) => _DialogoPosizione(attuale: attuale, oggi: oggi),
    );

class _DialogoPosizione extends StatefulWidget {
  const _DialogoPosizione({this.attuale, required this.oggi});
  final Posizione? attuale;
  final DateTime oggi;

  @override
  State<_DialogoPosizione> createState() => _DialogoPosizioneState();
}

class _DialogoPosizioneState extends State<_DialogoPosizione> {
  late final _nome = TextEditingController(text: widget.attuale?.nome ?? '');
  late final _codice = TextEditingController(text: widget.attuale?.codice ?? '');
  late final _quantita = TextEditingController(
    text: widget.attuale == null ? '' : _testoQuantita(widget.attuale!.quantita),
  );
  late final _carico = TextEditingController(
    text: widget.attuale == null ? '' : formattaImportoSemplice(widget.attuale!.prezzoCaricoCent),
  );
  late final _prezzo = TextEditingController(
    text: widget.attuale == null ? '' : formattaImportoSemplice(widget.attuale!.prezzoCent),
  );
  late final _cedole = TextEditingController(
    text: widget.attuale == null || widget.attuale!.cedoleCent == 0
        ? ''
        : formattaImportoSemplice(widget.attuale!.cedoleCent),
  );
  late TipoStrumento _tipo = widget.attuale?.tipo ?? TipoStrumento.etf;
  late DateTime? _acquisto = widget.attuale?.dataAcquisto;
  String? _errore;

  @override
  void dispose() {
    for (final c in [_nome, _codice, _quantita, _carico, _prezzo, _cedole]) {
      c.dispose();
    }
    super.dispose();
  }

  void _salva() {
    final nome = _nome.text.trim();
    final quantita = _numero(_quantita.text);
    final carico = _cent(_carico.text);
    final prezzo = _prezzo.text.trim().isEmpty ? carico : _cent(_prezzo.text);
    final cedole = _cedole.text.trim().isEmpty ? 0 : _cent(_cedole.text);
    final errore = nome.isEmpty
        ? 'Scrivi il nome dello strumento.'
        : quantita == null || quantita <= 0
        ? 'La quantità deve essere un numero maggiore di zero.'
        : carico == null || carico < 0
        ? 'Scrivi il prezzo medio a cui hai comprato una unità.'
        : prezzo == null || prezzo < 0
        ? 'Il prezzo di oggi non è un importo valido.'
        : cedole == null
        ? 'Le cedole non sono un importo valido.'
        : null;
    if (errore != null) {
      setState(() => _errore = errore);
      return;
    }
    final a = widget.attuale;
    final oggi = _giorno(widget.oggi);
    Navigator.pop(
      context,
      Posizione(
        id: a?.id ?? ArchivioInvestimenti.nuovoId(),
        nome: nome,
        tipo: _tipo,
        codice: _codice.text.trim().isEmpty ? null : _codice.text.trim(),
        quantita: quantita!,
        prezzoCaricoCent: carico!,
        prezzoCent: prezzo!,
        dataPrezzo: a != null && a.prezzoCent == prezzo ? a.dataPrezzo : oggi,
        dataAcquisto: _acquisto,
        cedoleCent: cedole!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final quantita = _numero(_quantita.text);
    final carico = _cent(_carico.text);
    final prezzo = _prezzo.text.trim().isEmpty ? carico : _cent(_prezzo.text);
    final anteprima = quantita != null && quantita > 0 && carico != null && prezzo != null
        ? Posizione(
            id: '',
            nome: '',
            tipo: _tipo,
            quantita: quantita,
            prezzoCaricoCent: carico,
            prezzoCent: prezzo,
          )
        : null;
    return AlertDialog(
      title: Text(widget.attuale == null ? 'Nuova posizione' : 'Modifica ${widget.attuale!.nome}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nome,
                autofocus: widget.attuale == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'es. ETF azionario mondo'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TipoStrumento>(
                      initialValue: _tipo,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: [
                        for (final t in TipoStrumento.values) DropdownMenuItem(value: t, child: Text(t.nome)),
                      ],
                      onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _codice,
                      decoration: const InputDecoration(labelText: 'ISIN o ticker (facoltativo)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quantita,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Quantità',
                        helperText: 'quote, azioni, unità',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _carico,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Prezzo medio di carico (€)',
                        helperText: 'a quanto hai comprato una unità',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _prezzo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Prezzo di oggi (€)',
                        helperText: 'vuoto = come il carico',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _cedole,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Cedole incassate (€)',
                        helperText: 'dividendi e cedole netti, facoltativo',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _acquisto == null
                          ? 'Data del primo acquisto: non indicata (serve per il rendimento annuo)'
                          : 'Primo acquisto: ${data(_acquisto!)}',
                      style: testo.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _acquisto ?? widget.oggi,
                        firstDate: DateTime(1990),
                        lastDate: widget.oggi,
                      );
                      if (d != null) setState(() => _acquisto = d);
                    },
                    child: Text(_acquisto == null ? 'Scegli' : 'Cambia'),
                  ),
                ],
              ),
              if (anteprima != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Vale ${euro(anteprima.valoreCent)}, investiti ${euro(anteprima.investitoCent)}: '
                  '${_conSegno(anteprima.guadagnoCent)}'
                  '${anteprima.impostaStimataCent > 0 ? ', imposta se vendessi ${euro(anteprima.impostaStimataCent)}' : ''}',
                  style: testo.bodyMedium,
                ),
              ],
              if (_errore != null) ...[
                const SizedBox(height: 8),
                Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}

/// Nuovi prezzi per le posizioni date; torna id -> centesimi solo per quelle cambiate.
class _DialogoPrezzi extends StatefulWidget {
  const _DialogoPrezzi({required this.posizioni});
  final List<Posizione> posizioni;

  @override
  State<_DialogoPrezzi> createState() => _DialogoPrezziState();
}

class _DialogoPrezziState extends State<_DialogoPrezzi> {
  late final Map<String, TextEditingController> _campi = {
    for (final p in widget.posizioni)
      p.id: TextEditingController(text: formattaImportoSemplice(p.prezzoCent)),
  };
  String? _errore;

  @override
  void dispose() {
    for (final c in _campi.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _salva() {
    final nuovi = <String, int>{};
    for (final p in widget.posizioni) {
      final v = _cent(_campi[p.id]!.text);
      if (v == null || v < 0) {
        setState(() => _errore = 'Il prezzo di ${p.nome} non è un importo valido.');
        return;
      }
      if (v != p.prezzoCent) nuovi[p.id] = v;
    }
    Navigator.pop(context, nuovi);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(
        widget.posizioni.length == 1 ? 'Prezzo di ${widget.posizioni.single.nome}' : 'Aggiorna i prezzi',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Il prezzo di una unità, come lo vedi oggi sulla tua banca o sul sito del fondo.',
                style: testo.bodySmall,
              ),
              for (final p in widget.posizioni)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    controller: _campi[p.id],
                    autofocus: p == widget.posizioni.first,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: '${p.nome} (€)',
                      helperText: p.dataPrezzo == null ? null : 'prezzo del ${data(p.dataPrezzo!)}',
                    ),
                  ),
                ),
              if (_errore != null) ...[
                const SizedBox(height: 8),
                Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: _salva, child: const Text('Salva')),
      ],
    );
  }
}

/// Un acquisto in piu' sulla stessa posizione: quantita' e prezzo pagato.
class _DialogoAcquisto extends StatefulWidget {
  const _DialogoAcquisto({required this.posizione});
  final Posizione posizione;

  @override
  State<_DialogoAcquisto> createState() => _DialogoAcquistoState();
}

class _DialogoAcquistoState extends State<_DialogoAcquisto> {
  final _quantita = TextEditingController();
  late final _prezzo = TextEditingController(text: formattaImportoSemplice(widget.posizione.prezzoCent));
  String? _errore;

  @override
  void dispose() {
    _quantita.dispose();
    _prezzo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.posizione;
    final testo = Theme.of(context).textTheme;
    final q = _numero(_quantita.text);
    final prezzo = _cent(_prezzo.text);
    final valido = q != null && q > 0 && prezzo != null && prezzo >= 0;
    return AlertDialog(
      title: Text('Ho comprato altre ${p.nome}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _quantita,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantità comprata',
                helperText: 'ne hai già ${_testoQuantita(p.quantita)}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prezzo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Prezzo pagato per unità (€)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            if (valido)
              Text(
                'Spesi ${euro((q * prezzo).round())}. Nuovo prezzo medio di carico: '
                '${euro(prezzoMedioDopoAcquisto(p.quantita, p.prezzoCaricoCent, q, prezzo))} '
                'su ${_testoQuantita(p.quantita + q)} unità.',
                style: testo.bodyMedium,
              )
            else
              Text(
                'Il prezzo medio di carico si aggiorna da solo. Ricorda di segnare l\'uscita sul conto da cui hai pagato.',
                style: testo.bodySmall,
              ),
            if (_errore != null) ...[
              const SizedBox(height: 8),
              Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () => valido
              ? Navigator.pop(context, (q, prezzo))
              : setState(() => _errore = 'Scrivi quantità e prezzo.'),
          child: const Text('Registra'),
        ),
      ],
    );
  }
}

/// Una vendita: quante unita' e a che prezzo; mostra plusvalenza e imposta.
class _DialogoVendita extends StatefulWidget {
  const _DialogoVendita({required this.posizione});
  final Posizione posizione;

  @override
  State<_DialogoVendita> createState() => _DialogoVenditaState();
}

class _DialogoVenditaState extends State<_DialogoVendita> {
  late final _quantita = TextEditingController(text: _testoQuantita(widget.posizione.quantita));
  late final _prezzo = TextEditingController(text: formattaImportoSemplice(widget.posizione.prezzoCent));
  String? _errore;

  @override
  void dispose() {
    _quantita.dispose();
    _prezzo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.posizione;
    final testo = Theme.of(context).textTheme;
    final q = _numero(_quantita.text);
    final prezzo = _cent(_prezzo.text);
    final valido = q != null && q > 0 && q <= p.quantita + 1e-9 && prezzo != null && prezzo >= 0;
    final v = valido ? p.vendita(q, prezzo) : null;
    return AlertDialog(
      title: Text('Ho venduto ${p.nome}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _quantita,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantità venduta',
                helperText: 'al massimo ${_testoQuantita(p.quantita)}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prezzo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Prezzo di vendita per unità (€)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            if (v != null) ...[
              _RigaVendita('Incassi', euro(v.ricavoCent)),
              _RigaVendita(
                v.plusvalenzaCent < 0 ? 'Minusvalenza' : 'Plusvalenza',
                _conSegno(v.plusvalenzaCent),
              ),
              _RigaVendita(
                'Imposta (${_percento(p.tipo.aliquota * 100, decimali: (p.tipo.aliquota * 1000).round() % 10 == 0 ? 0 : 1)})',
                euro(v.impostaCent),
              ),
              _RigaVendita('Netto', euro(v.nettoCent), forte: true),
              const SizedBox(height: 6),
              Text(
                v.residua == null
                    ? 'La posizione viene chiusa. L\'entrata sul conto che riceve i soldi la registri tu.'
                    : 'Restano ${_testoQuantita(v.residua!.quantita)} unità. L\'entrata sul conto che riceve i soldi la registri tu.',
                style: testo.bodySmall,
              ),
              if (v.plusvalenzaCent < 0)
                Text(
                  'Una minusvalenza si può usare per compensare plusvalenze future entro quattro anni: chiedi alla tua banca.',
                  style: testo.bodySmall,
                ),
            ],
            if (_errore != null) ...[
              const SizedBox(height: 8),
              Text(_errore!, style: testo.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(
          onPressed: () => valido
              ? Navigator.pop(context, (q, prezzo))
              : setState(() => _errore = 'Controlla quantità (al massimo quella che hai) e prezzo.'),
          child: const Text('Registra'),
        ),
      ],
    );
  }
}

class _RigaVendita extends StatelessWidget {
  const _RigaVendita(this.nome, this.valore, {this.forte = false});
  final String nome;
  final String valore;
  final bool forte;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final cifre = testo.bodyMedium?.copyWith(fontFeatures: cifreTabellari);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(nome, style: forte ? testo.titleSmall : null)),
          Text(valore, style: forte ? cifre?.copyWith(fontWeight: FontWeight.w600) : cifre),
        ],
      ),
    );
  }
}
