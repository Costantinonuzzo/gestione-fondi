import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/categorie.dart';
import '../comune/conti.dart';
import '../comune/formati.dart';
import '../dati/archivio.dart';
import '../dati/lettura_scontrini.dart';
import '../dati/cambi.dart';
import '../dati/servizi.dart';

enum TipoInserimento { spesa, entrata, trasferimento }

/// Apre la scheda per inserire a mano una spesa, un'entrata o un trasferimento.
/// Con [contoId] parte da quel conto (es. dalla pagina dei contanti); con
/// [leggiScontrino] apre subito la fotocamera per lo scontrino.
Future<void> apriNuovoMovimento(
  BuildContext context, {
  TipoInserimento tipo = TipoInserimento.spesa,
  String? contoId,
  bool leggiScontrino = false,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => SchedaMovimento(tipo: tipo, contoId: contoId, leggiScontrino: leggiScontrino),
  ),
);

/// Apre la modifica di un movimento inserito a mano.
Future<void> apriModificaMovimento(BuildContext context, VoceMovimento m) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => SchedaMovimento(modifica: m)));

/// Inserimento o modifica di un movimento a mano.
class SchedaMovimento extends StatefulWidget {
  const SchedaMovimento({
    super.key,
    this.tipo = TipoInserimento.spesa,
    this.modifica,
    this.contoId,
    this.leggiScontrino = false,
  });
  final TipoInserimento tipo;
  final VoceMovimento? modifica;

  /// Apre subito la fotocamera per leggere lo scontrino (dal foglio "Aggiungi").
  final bool leggiScontrino;

  /// Conto da proporre al posto di quello predefinito.
  final String? contoId;

  @override
  State<SchedaMovimento> createState() => _SchedaMovimentoState();
}

class _SchedaMovimentoState extends State<SchedaMovimento> with Ascolti {
  late TipoInserimento _tipo = widget.modifica == null
      ? widget.tipo
      : widget.modifica!.giroconto
      ? TipoInserimento.trasferimento
      : (widget.modifica!.importoCent > 0 ? TipoInserimento.entrata : TipoInserimento.spesa);
  late final _importo = TextEditingController(
    text: widget.modifica == null ? '' : euroSenzaSimbolo(widget.modifica!.importoCent.abs()),
  );
  late final _descrizione = TextEditingController(text: widget.modifica?.descrizione ?? '');
  late final _note = TextEditingController(text: widget.modifica?.note ?? '');
  late DateTime _data = widget.modifica?.data ?? _oggi();
  String? _conto;
  String? _verso;
  Categoria? _categoria;
  String? _errore;
  bool _salvataggio = false;
  Stream<List<Conto>>? _conti;
  List<Conto> _elencoConti = const [];

  /// Le categorie usate di piu' (per spese e per entrate) e l'albero per i loro nomi.
  final _frequenti = <bool, List<String>>{};
  AlberoCategorie? _albero;

  /// Foto dello scontrino letto: si allega al movimento salvato.
  FotoScontrino? _foto;
  bool _lettura = false;

  /// Valuta in cui e' scritto l'importo (null = euro): si converte col cambio
  /// BCE del giorno del movimento e il conto resta in euro.
  String? _valuta;
  Future<TabellaCambi?>? _caricamentoCambi;
  TabellaCambi? _cambi;
  bool _cambiCaricati = false;

  /// Mostra la scelta della valuta e scarica i cambi della BCE se servono.
  /// Le valute da proporre: quelle della BCE appena la tabella c'e', prima l'elenco dei viaggi.
  Iterable<String> get _valuteDisponibili {
    final v = _cambi?.valute;
    return v == null || v.isEmpty ? valuteViaggio.keys : v;
  }

  /// Dollaro, se c'e' (c'e' sempre); altrimenti la prima valuta disponibile.
  /// Mai la prima in ordine alfabetico, che sarebbe il dollaro australiano.
  String _valutaIniziale() {
    final valute = _valuteDisponibili.toList();
    return valute.isEmpty || valute.contains('USD') ? 'USD' : valute.first;
  }

  void _attivaValuta() {
    setState(() => _valuta = _valutaIniziale());
    _caricaCambi();
  }

  /// [forza]: l'utente ha premuto "Riprova" dopo che i cambi non sono arrivati.
  void _caricaCambi({bool forza = false}) {
    if (forza) {
      setState(() {
        _caricamentoCambi = null;
        _cambiCaricati = false;
      });
    }
    _caricamentoCambi ??= Servizi.of(context).archivio.cambi.tabella(forza: forza).then((t) {
      if (mounted) {
        setState(() {
          _cambi = t;
          _cambiCaricati = true;
          // scelta prima che arrivasse la tabella BCE: potrebbe non esserci piu' (MAD, EGP...)
          if (_valuta != null && !_valuteDisponibili.contains(_valuta)) _valuta = _valutaIniziale();
        });
      }
      return t;
    });
  }

  /// Importo scritto, in centesimi della valuta scelta (o di euro); null se non valido.
  int? get _importoScritto {
    try {
      final v = centesimiDigitati(_importo.text).abs();
      return v == 0 ? null : v;
    } on FormatException {
      return null;
    }
  }

  (double, DateTime)? get _quotazione => _valuta == null ? null : _cambi?.quotazione(_valuta!, data: _data);

  /// "= 41,63 € · 1 € = 1,0812 USD (BCE 10/12)", o perche' non si puo' convertire.
  String _testoConversione() {
    if (!_cambiCaricati) return 'Scarico i cambi della BCE…';
    final q = _quotazione;
    if (_cambi == null) {
      return 'Cambi BCE non disponibili: controlla la connessione o scrivi l\'importo in euro.';
    }
    if (q == null) return 'Nessun cambio BCE per $_valuta in questa data.';
    final importo = _importoScritto;
    final cambio = descriviCambio(q.$1, q.$2, _valuta!);
    if (importo == null) return cambio;
    return '= ${euro((importo / q.$1).round())} · $cambio';
  }

  static DateTime _oggi() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool get _modifica => widget.modifica != null;

  @override
  void initState() {
    super.initState();
    if (widget.leggiScontrino && !_modifica) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final lettore = mounted ? Servizi.of(context).lettore : null;
        if (lettore != null) unawaited(_leggiScontrino(lettore));
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final archivio = Servizi.of(context).archivio;
    _conti ??= archivio.conti();
    if (!_modifica && _frequenti.isEmpty) {
      ascolta('categorie', archivio.categorie, (a) => _albero = a);
      for (final entrata in [false, true]) {
        _frequenti[entrata] = const [];
        unawaited(
          archivio.categorieFrequenti(entrata: entrata).then((l) {
            if (mounted) setState(() => _frequenti[entrata] = l);
          }, onError: (Object _) {}),
        );
      }
    }
  }

  @override
  void dispose() {
    _importo.dispose();
    _descrizione.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Conto proposto: i contanti per le spese, se ci sono.
  String? _predefinito(List<Conto> conti, {String? diverso}) {
    final validi = [
      for (final c in conti)
        if (c.id != diverso) c,
    ];
    if (validi.isEmpty) return null;
    if (widget.contoId case final scelto? when validi.any((c) => c.id == scelto)) return scelto;
    if (_tipo == TipoInserimento.spesa) {
      final contanti = validi.where((c) => c.tipo == 'contanti').firstOrNull;
      if (contanti != null) return contanti.id;
    }
    if (diverso != null && _tipo == TipoInserimento.trasferimento) {
      final contanti = validi.where((c) => c.tipo == 'contanti').firstOrNull;
      if (contanti != null) return contanti.id;
    }
    return validi.first.id;
  }

  Future<void> _scegliData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(_oggi().year + 1, 12, 31),
      helpText: 'Data del movimento',
    );
    if (d != null) setState(() => _data = d);
  }

  /// Fotografa lo scontrino e riempie importo, data e descrizione con quello che legge.
  Future<void> _leggiScontrino(LettoreScontrini lettore, {bool galleria = false}) async {
    setState(() => _lettura = true);
    try {
      final f = await lettore.scatta(galleria: galleria);
      if (f == null || !mounted) return;
      final l = f.lettura;
      setState(() {
        _foto = f;
        if (l.totaleCent != null) _importo.text = euroSenzaSimbolo(l.totaleCent!);
        if (l.data != null) _data = l.data!;
        if (l.negozio != null && _descrizione.text.trim().isEmpty) _descrizione.text = l.negozio!;
      });
    } catch (e) {
      if (mounted) setState(() => _errore = 'Non sono riuscito a usare la fotocamera: $e');
    } finally {
      if (mounted) setState(() => _lettura = false);
    }
  }

  Future<void> _scegliCategoria() async {
    final c = await scegliCategoria(
      context,
      tipo: _tipo == TipoInserimento.entrata ? 'entrata' : 'spesa',
      attuale: _categoria?.id,
    );
    if (c != null) setState(() => _categoria = c);
  }

  Future<void> _salva() async {
    // Invio premuto due volte non deve creare due movimenti
    if (_salvataggio) return;
    final servizi = Servizi.of(context);
    final archivio = servizi.archivio;
    int importo;
    try {
      importo = centesimiDigitati(_importo.text).abs();
    } on FormatException {
      setState(() => _errore = 'Scrivi un importo valido, es. 12,50');
      return;
    }
    if (importo == 0) {
      setState(() => _errore = 'L\'importo non può essere zero');
      return;
    }
    final descrizione = _descrizione.text.trim();
    var note = _note.text.trim().isEmpty ? null : _note.text.trim();
    // importo in valuta: si salva in euro al cambio BCE del giorno, e la nota ricorda l'originale
    if (_valuta case final valuta? when _tipo != TipoInserimento.trasferimento) {
      final q = _quotazione;
      if (q == null) {
        setState(() => _errore = 'Cambio BCE non disponibile per questa data: scrivi l\'importo in euro');
        return;
      }
      final inEuro = (importo / q.$1).round();
      if (inEuro == 0) {
        setState(() => _errore = 'L\'importo in euro viene zero');
        return;
      }
      final originale = '${formattaValuta(importo, valuta)} · ${descriviCambio(q.$1, q.$2, valuta)}';
      note = note == null ? originale : '$note · $originale';
      importo = inEuro;
    }
    setState(() {
      _errore = null;
      _salvataggio = true;
    });
    final navigatore = Navigator.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    try {
      if (_modifica) {
        await archivio.modificaMovimento(
          widget.modifica!,
          importoCent: importo,
          data: _data,
          descrizione: descrizione.isEmpty ? widget.modifica!.descrizione : descrizione,
          note: note,
        );
      } else if (_tipo == TipoInserimento.trasferimento) {
        if (_conto == null || _verso == null || _conto == _verso) {
          setState(() {
            _errore = 'Scegli due conti diversi';
            _salvataggio = false;
          });
          return;
        }
        await archivio.creaTrasferimento(
          daContoId: _conto!,
          aContoId: _verso!,
          importoCent: importo,
          data: _data,
          descrizione: descrizione,
        );
      } else {
        if (_conto == null) {
          setState(() {
            _errore = 'Crea prima un conto dal Cruscotto';
            _salvataggio = false;
          });
          return;
        }
        final id = await archivio.creaMovimento(
          accountId: _conto!,
          entrata: _tipo == TipoInserimento.entrata,
          importoCent: importo,
          data: _data,
          descrizione: descrizione.isEmpty
              ? (_categoria?.nome ?? (_tipo == TipoInserimento.entrata ? 'Entrata' : 'Spesa'))
              : descrizione,
          categoryId: _categoria?.id,
          note: note,
        );
        final foto = _foto;
        final scontrini = servizi.scontrini;
        final spazio = _elencoConti.where((c) => c.id == _conto).firstOrNull?.spaceId;
        if (foto != null && scontrini != null && spazio != null && _tipo == TipoInserimento.spesa) {
          try {
            await scontrini.aggiungi(
              spaceId: spazio,
              transactionId: id,
              byte: foto.byte,
              estensione: foto.estensione,
            );
          } catch (_) {
            // il movimento e' salvato; lo scontrino si puo' riallegare dalla sua scheda
          }
        }
      }
    } catch (e) {
      setState(() {
        _errore = e is ArgumentError ? '${e.message}' : (e is StateError ? e.message : '$e');
        _salvataggio = false;
      });
      return;
    }
    navigatore.pop();
    messaggi.showSnackBar(
      SnackBar(
        content: Text(
          _modifica
              ? 'Movimento aggiornato'
              : switch (_tipo) {
                  TipoInserimento.spesa => 'Spesa di ${euro(importo)} salvata',
                  TipoInserimento.entrata => 'Entrata di ${euro(importo)} salvata',
                  TipoInserimento.trasferimento => 'Trasferimento di ${euro(importo)} salvato',
                },
        ),
      ),
    );
  }

  Future<void> _elimina() async {
    final m = widget.modifica!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare il movimento?'),
        content: Text(
          m.giroconto
              ? 'Viene eliminato anche l\'altro lato del trasferimento.'
              : '${m.descrizione} · ${euro(m.importoCent)}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigatore = Navigator.of(context);
    final messaggi = ScaffoldMessenger.of(context);
    await Servizi.of(context).archivio.eliminaMovimento(m);
    navigatore.pop();
    messaggi.showSnackBar(const SnackBar(content: Text('Movimento eliminato')));
  }

  /// Cambia tra spesa, entrata e trasferimento: categoria e conti ripartono da capo.
  void _cambiaTipo(TipoInserimento t, List<Conto> conti) => setState(() {
    _tipo = t;
    _categoria = null;
    // i trasferimenti sono sempre in euro: la valuta scelta per una spesa non resta
    if (_tipo == TipoInserimento.trasferimento) _valuta = null;
    _conto = _predefinito(conti);
    _verso = _tipo == TipoInserimento.trasferimento ? _predefinito(conti, diverso: _conto) : null;
  });

  String _testoData() {
    final oggi = _oggi();
    final giorni = oggi.difference(DateTime(_data.year, _data.month, _data.day)).inDays;
    return switch (giorni) {
      0 => 'Oggi · ${data(_data)}',
      1 => 'Ieri · ${data(_data)}',
      _ => data(_data),
    };
  }

  /// Le categorie usate di piu' come pastiglie da toccare, piu' "Altre categorie".
  Widget _pastiglieCategorie(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final albero = _albero;
    final entrata = _tipo == TipoInserimento.entrata;
    final tipo = entrata ? 'entrata' : 'spesa';
    final frequenti = [
      for (final id in _frequenti[entrata] ?? const <String>[])
        if (albero?.perId[id] case final c? when c.tipo == tipo) c,
    ];
    final scelta = _categoria;
    final pastiglie = [
      if (scelta != null && !frequenti.any((c) => c.id == scelta.id)) scelta,
      ...frequenti,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Categoria', style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in pastiglie)
              ChoiceChip(
                avatar: albero == null ? null : Icon(iconaCategoria(albero, c.id), size: 18),
                label: Text(c.nome),
                selected: scelta?.id == c.id,
                onSelected: (si) => setState(() => _categoria = si ? c : null),
              ),
            ActionChip(
              avatar: Icon(pastiglie.isEmpty ? Icons.label_outline : Icons.more_horiz, size: 18),
              label: Text(pastiglie.isEmpty ? 'Scegli la categoria' : 'Altre categorie'),
              onPressed: _scegliCategoria,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          scelta != null
              ? (albero?.nomeCompleto(scelta.id) ?? scelta.nome)
              : entrata
              ? 'Senza categoria va in "Varie", tra quelle da categorizzare: la puoi scegliere anche dopo.'
              : 'Senza categoria va in "Da categorizzare": la puoi scegliere anche dopo.',
          style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        // il titolo a sinistra e mai tagliato: si rimpicciolisce se il testo e' grande
        centerTitle: false,
        titleSpacing: 0,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_modifica ? 'Modifica movimento' : 'Nuovo movimento'),
        ),
        actions: [
          if (_modifica)
            IconButton(tooltip: 'Elimina', onPressed: _elimina, icon: const Icon(Icons.delete_outline)),
          Padding(
            padding: const EdgeInsets.only(left: 8, right: 12),
            child: FilledButton(onPressed: _salvataggio ? null : _salva, child: const Text('Salva')),
          ),
        ],
      ),
      body: StreamBuilder<List<Conto>>(
        stream: _conti,
        builder: (context, s) {
          final conti = s.data;
          if (conti == null) return const Center(child: CircularProgressIndicator());
          _elencoConti = conti;
          final lettore = Servizi.of(context).lettore;
          if (!_modifica) {
            if (_conto == null || !conti.any((c) => c.id == _conto)) _conto = _predefinito(conti);
            if (_tipo == TipoInserimento.trasferimento &&
                (_verso == null || _verso == _conto || !conti.any((c) => c.id == _verso))) {
              _verso = _predefinito(conti, diverso: _conto);
            }
          }
          DropdownMenuItem<String> voce(Conto c) => DropdownMenuItem(
            value: c.id,
            child: Row(
              children: [
                Icon(iconaConto(c.tipo), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c.nome} · ${c.spazioCondiviso ? 'condiviso' : 'personale'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
          const spazio = SizedBox(height: 16);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  // 1. che cosa: tre pastiglie, con i nomi interi
                  if (!_modifica) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // senza icone: le tre pastiglie stanno in una riga anche sul telefono
                        for (final (t, nome) in const [
                          (TipoInserimento.spesa, 'Spesa'),
                          (TipoInserimento.entrata, 'Entrata'),
                          (TipoInserimento.trasferimento, 'Trasferimento'),
                        ])
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(nome),
                            selected: _tipo == t,
                            onSelected: (_) => _tipo == t ? null : _cambiaTipo(t, conti),
                          ),
                      ],
                    ),
                    spazio,
                  ],
                  // 2. quanto: l'importo grande, in alto
                  TextField(
                    controller: _importo,
                    autofocus: !_modifica && !widget.leggiScontrino,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: testo.headlineLarge?.copyWith(fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      labelText: 'Importo',
                      suffixText: _valuta ?? '€',
                      errorText: _errore,
                    ),
                    // un errore vecchio sparisce appena si corregge l'importo
                    onChanged: (_) {
                      if (_valuta != null || _errore != null) setState(() => _errore = null);
                    },
                    onSubmitted: (_) => _salva(),
                  ),
                  if (!_modifica && _tipo != TipoInserimento.trasferimento)
                    if (_valuta == null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _attivaValuta,
                          icon: const Icon(Icons.currency_exchange, size: 18),
                          label: Text(
                            _tipo == TipoInserimento.entrata
                                ? 'Ricevuto in un\'altra valuta?'
                                : 'Pagato in un\'altra valuta?',
                          ),
                        ),
                      )
                    else ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('valuta-${_cambi?.valute.length ?? 0}'),
                              isExpanded: true,
                              initialValue: _valuta,
                              decoration: const InputDecoration(labelText: 'Valuta'),
                              items: [
                                for (final v in _valuteDisponibili)
                                  DropdownMenuItem(value: v, child: Text('$v · ${valuteViaggio[v] ?? v}')),
                              ],
                              onChanged: (v) => setState(() => _valuta = v),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Torna agli euro',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _valuta = null),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(_testoConversione(), style: testo.bodySmall),
                      ),
                      if (_cambiCaricati && _cambi == null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => _caricaCambi(forza: true),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Riprova a scaricare i cambi'),
                          ),
                        ),
                    ],
                  if (!_modifica && lettore != null && _tipo == TipoInserimento.spesa) ...[
                    const SizedBox(height: 8),
                    _LeggiScontrino(
                      foto: _foto,
                      lettura: _lettura,
                      fotografa: () => _leggiScontrino(lettore),
                      galleria: () => _leggiScontrino(lettore, galleria: true),
                    ),
                  ],
                  // 3. per cosa: le categorie che usi di piu'
                  if (!_modifica && _tipo != TipoInserimento.trasferimento) ...[
                    spazio,
                    _pastiglieCategorie(context),
                  ],
                  spazio,
                  // 4. conto, data e descrizione: tutti campi dello stesso stile
                  if (_modifica)
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Conto',
                        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                      ),
                      child: Text(widget.modifica!.conto),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey('da-$_tipo'),
                      isExpanded: true,
                      initialValue: _conto,
                      decoration: InputDecoration(
                        labelText: _tipo == TipoInserimento.trasferimento ? 'Dal conto' : 'Conto',
                      ),
                      items: [for (final c in conti) voce(c)],
                      onChanged: (v) => setState(() {
                        _conto = v;
                        if (_verso == v) _verso = _predefinito(conti, diverso: v);
                      }),
                    ),
                    if (_tipo == TipoInserimento.trasferimento) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('a-$_conto'),
                        isExpanded: true,
                        initialValue: _verso,
                        decoration: const InputDecoration(labelText: 'Al conto'),
                        items: [
                          for (final c in conti)
                            if (c.id != _conto) voce(c),
                        ],
                        onChanged: (v) => setState(() => _verso = v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Un prelievo al bancomat è un trasferimento dal conto ai Contanti: '
                        'non conta come spesa. Le spese le segni poi dai Contanti.',
                        style: testo.bodySmall,
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  Semantics(
                    button: true,
                    hint: 'Tocca per cambiare la data',
                    child: InkWell(
                      onTap: _scegliData,
                      borderRadius: BorderRadius.circular(16),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Data',
                          suffixIcon: Icon(Icons.event_outlined),
                        ),
                        child: Text(_testoData()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _descrizione,
                    textCapitalization: TextCapitalization.sentences,
                    // sul PC Invio salva, come nel campo dell'importo
                    onSubmitted: (_) => _salva(),
                    decoration: InputDecoration(
                      labelText: 'Descrizione',
                      hintText: switch (_tipo) {
                        TipoInserimento.spesa => 'es. Mercato, Caffè',
                        TipoInserimento.entrata => 'es. Regalo, Vendita',
                        TipoInserimento.trasferimento => 'es. Prelievo, Ricarica',
                      },
                    ),
                  ),
                  if (_tipo != TipoInserimento.trasferimento) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _note,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Note (facoltative)'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Importo senza simbolo, nel formato che si scrive a mano (es. 12,50).
String euroSenzaSimbolo(int centesimi) =>
    '${centesimi ~/ 100},${(centesimi % 100).toString().padLeft(2, '0')}';

/// Pulsanti per leggere lo scontrino e riquadro con quello che si e' letto.
class _LeggiScontrino extends StatelessWidget {
  const _LeggiScontrino({
    required this.foto,
    required this.lettura,
    required this.fotografa,
    required this.galleria,
  });

  final FotoScontrino? foto;
  final bool lettura;
  final VoidCallback fotografa;
  final VoidCallback galleria;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final l = foto?.lettura;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: lettura ? null : fotografa,
              icon: lettura
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.document_scanner_outlined),
              label: Text(foto == null ? 'Leggi lo scontrino' : 'Rifai la foto'),
            ),
            TextButton.icon(
              onPressed: lettura ? null : galleria,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Dalla galleria'),
            ),
          ],
        ),
        if (l != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l.vuota
                  ? 'Non sono riuscito a leggere i dati: scrivili tu. La foto resta allegata alla spesa.'
                  : 'Letto dallo scontrino: ${[if (l.totaleCent != null) euro(l.totaleCent!), if (l.data != null) data(l.data!), ?l.negozio].join(' · ')}. Controlla prima di salvare; la foto resta allegata.',
              style: testo.bodySmall,
            ),
          ),
      ],
    );
  }
}
