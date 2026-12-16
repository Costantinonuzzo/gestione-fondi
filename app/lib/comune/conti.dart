import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/interessi_deposito.dart';
import '../dati/servizi.dart';
import '../dati/sottoconti.dart';
import 'formati.dart';

/// Tipi di conto (enum account_kind del database) con il nome mostrato.
const tipiConto = <String, String>{
  'corrente': 'Conto corrente',
  'salvadanaio': 'Salvadanaio',
  'carta_prepagata': 'Carta prepagata',
  'carta_credito': 'Carta di credito',
  'contanti': 'Contanti',
  'risparmio': 'Conto deposito',
  'wallet': 'Wallet (PayPal, Satispay…)',
  'buoni_pasto': 'Buoni pasto',
  'investimenti': 'Investimenti e beni (casa, auto…)',
  'prestito': 'Prestito, mutuo o debito',
};

/// Spiegazione del saldo per i tipi di conto che non sono soldi da spendere.
String? aiutoSaldo(String tipo) => switch (tipo) {
  'investimenti' => 'Quanto vale oggi (casa, auto, fondi, BTP…). Lo aggiorni quando cambia.',
  'prestito' => 'Quanto devi ancora col meno (es. -12000). Se hai prestato soldi tu, in positivo.',
  _ => null,
};

/// Chiede il nuovo valore di un bene, un investimento o un prestito e lo registra.
///
/// Con [deposito] e' il saldo di un conto deposito o di un salvadanaio da
/// allineare a quello della banca: senza [interessiAutomatici] la differenza
/// in piu' sono interessi.
Future<void> aggiornaValoreConto(
  BuildContext context, {
  required String accountId,
  required String nome,
  required int saldoCent,
  int? propostoCent,
  bool deposito = false,
  bool interessiAutomatici = false,
}) async {
  final archivio = Servizi.of(context).archivio;
  final messaggi = ScaffoldMessenger.of(context);
  // [propostoCent] precompila il campo (per esempio il residuo del piano del mutuo);
  // [saldoCent] resta quello che il conto ha ora, ed e' quello che il testo "Ora ..." dice
  final valore = TextEditingController(text: formattaImportoSemplice(propostoCent ?? saldoCent));
  final oggi = DateTime.now();
  var giorno = DateTime(oggi.year, oggi.month, oggi.day);
  String? errore;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: Text(deposito ? 'Saldo di $nome' : 'Valore di $nome'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: valore,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: InputDecoration(
                  labelText: deposito ? 'Saldo in banca (€)' : 'Nuovo valore (€)',
                  helperText: deposito
                      ? 'Nell\'app ora ${euro(saldoCent)}.'
                      : 'Ora ${euro(saldoCent)}. I debiti col meno.',
                  helperMaxLines: 2,
                  errorText: errore,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('Al ${dataBreve(giorno)}')),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: giorno,
                        firstDate: DateTime(2000),
                        lastDate: oggi,
                      );
                      if (d != null) aggiorna(() => giorno = d);
                    },
                    child: const Text('Cambia data'),
                  ),
                ],
              ),
              Text(
                !deposito
                    ? 'La differenza diventa un movimento "$descrizioneAggiornamentoValore": '
                          'non conta né come spesa né come entrata.'
                    : interessiAutomatici
                    ? 'Gli interessi li calcola già l\'app: la differenza diventa una correzione del saldo, '
                          'che non conta né come spesa né come entrata.'
                    : 'La differenza in più diventa un\'entrata "Interessi"; quella in meno una correzione '
                          'che non conta come spesa.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              try {
                centesimiDigitati(valore.text);
              } on FormatException {
                return aggiorna(() => errore = 'Importo non valido');
              }
              Navigator.pop(context, true);
            },
            child: const Text('Aggiorna'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final saldoBanca = centesimiDigitati(valore.text);
  String? controllo;
  if (deposito && interessiAutomatici) {
    // il saldo vero dice se il tasso e' ancora quello giusto
    final v = await archivio.interessiDeposito.verifica(accountId, saldoBancaCent: saldoBanca, al: giorno);
    if (!context.mounted) return;
    switch (v?.esito) {
      case EsitoTasso.inLinea:
        controllo = 'interessi in linea con la banca';
      case EsitoTasso.tassoDiverso:
        final usa = await showDialog<bool>(context: context, builder: (context) => _TassoCambiato(v!));
        if (usa == true) {
          await archivio.interessiDeposito.cambiaTasso(accountId, dal: v!.dal, tasso: v.tassoStimato!);
          controllo = 'tasso ${_percento(v.tassoStimato!)} dal ${dataBreve(v.dal)}';
        }
      case EsitoTasso.nonSpiegabile:
        final avanti = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Manca un movimento?'),
            content: Text(
              'Il saldo in banca è ${v!.differenzaCent > 0 ? 'più alto' : 'più basso'} di '
              '${euro(v.differenzaCent.abs())} rispetto all\'app: troppo per essere colpa del tasso. '
              'Forse manca un ${v.differenzaCent > 0 ? 'versamento' : 'prelievo'} tra i movimenti del conto.\n\n'
              'Puoi controllare prima i movimenti, oppure correggere il saldo adesso.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Controllo prima'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Correggi il saldo'),
              ),
            ],
          ),
        );
        if (avanti != true) return;
      case EsitoTasso.pocoTempo || null:
        break;
    }
  }
  try {
    final id = await archivio.aggiornaValore(
      accountId,
      valoreCent: saldoBanca,
      data: giorno,
      descrizione: deposito ? ArchivioInteressiDeposito.descrizioneAllineamento : null,
      interessi: deposito && !interessiAutomatici,
    );
    final cosa = deposito ? 'Saldo' : 'Valore';
    final fatto = id == null ? '$cosa era già questo' : '$cosa di $nome aggiornato';
    messaggi.showSnackBar(SnackBar(content: Text(controllo == null ? fatto : '$fatto: $controllo')));
  } on ArgumentError catch (e) {
    messaggi.showSnackBar(SnackBar(content: Text('${e.message}')));
  }
}

IconData iconaConto(String tipo) => switch (tipo) {
  'salvadanaio' => Icons.savings_outlined,
  'contanti' => Icons.payments_outlined,
  'carta_credito' || 'carta_prepagata' => Icons.credit_card,
  'risparmio' || 'investimenti' => Icons.trending_up,
  'prestito' => Icons.request_quote_outlined,
  _ => Icons.account_balance_outlined,
};

/// Finestra per aggiungere un conto a uno degli spazi.
Future<void> aggiungiConto(BuildContext context, List<Spazio> spazi) async {
  final archivio = Servizi.of(context).archivio;
  final nome = TextEditingController();
  final istituto = TextEditingController(text: 'Revolut');
  final saldo = TextEditingController(text: '0,00');
  var tipo = 'corrente';
  var spazio = spazi.first.id;
  String? errore;
  final principali = await _contiPrincipali(archivio);
  String? padre;
  PianoRevolut? piano;
  if (!context.mounted) return;

  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: const Text('Nuovo conto'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nome,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nome', hintText: 'es. Revolut personale'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: spazio,
                decoration: const InputDecoration(labelText: 'Spazio'),
                items: [
                  for (final s in spazi)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(s.condiviso ? '${s.nome} (condiviso)' : 'Personale (solo tu)'),
                    ),
                ],
                onChanged: (v) => spazio = v ?? spazio,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: tipo,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [
                  for (final e in tipiConto.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => aggiorna(() {
                  tipo = v ?? tipo;
                  // proposta: il conto della stessa banca nello stesso spazio
                  padre ??= principali
                      .where(
                        (c) =>
                            c.spaceId == spazio &&
                            (c.istituto ?? '').trim().toLowerCase() == istituto.text.trim().toLowerCase(),
                      )
                      .firstOrNull
                      ?.id;
                }),
              ),
              if (ArchivioSottoconti.tipi.contains(tipo) && principali.isNotEmpty)
                _SceltaPadre(principali: principali, iniziale: padre, onChanged: (v) => padre = v),
              if (tipo == 'risparmio') ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<PianoRevolut?>(
                  isExpanded: true,
                  initialValue: piano,
                  decoration: const InputDecoration(
                    labelText: 'Interessi',
                    helperText: 'Calcolati ogni giorno come Revolut, con il tasso del tuo piano.',
                    helperMaxLines: 2,
                  ),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Non calcolarli')),
                    for (final p in PianoRevolut.values)
                      DropdownMenuItem(value: p, child: Text('Come Revolut, piano ${p.nome}')),
                  ],
                  onChanged: (v) => piano = v,
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: istituto,
                decoration: const InputDecoration(labelText: 'Banca o istituto'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: saldo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: InputDecoration(
                  labelText: tipiNonLiquidi.contains(tipo) ? 'Valore di oggi (€)' : 'Saldo di oggi (€)',
                  helperText: aiutoSaldo(tipo) ?? 'Se importi un estratto conto, il saldo viene preso da lì.',
                  helperMaxLines: 2,
                  errorText: errore,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              if (nome.text.trim().isEmpty) return aggiorna(() => errore = 'Scrivi il nome del conto');
              try {
                centesimiDigitati(saldo.text);
              } on FormatException {
                return aggiorna(() => errore = 'Importo non valido');
              }
              Navigator.pop(context, true);
            },
            child: const Text('Crea'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final sottoconto = ArchivioSottoconti.tipi.contains(tipo);
  final id = await archivio.creaConto(
    spaceId: spazio,
    nome: nome.text.trim(),
    tipo: tipo,
    istituto: istituto.text.trim().isEmpty ? null : istituto.text.trim(),
    saldoInizialeCent: centesimiDigitati(saldo.text),
    contoPadreId: sottoconto ? padre : null,
  );
  final scelto = piano;
  if (tipo == 'risparmio' && scelto != null) {
    await archivio.interessiDeposito.salva(id, ImpostazioniInteressi(piano: scelto));
  }
  if (sottoconto && padre != null) await archivio.sottoconti.collegaPassati();
}

/// Conti che possono riempire un conto deposito o un salvadanaio.
Future<List<Conto>> _contiPrincipali(Archivio archivio, {String? escluso}) async => [
  for (final c in await archivio.conti().first)
    if (ArchivioSottoconti.tipiPrincipali.contains(c.tipo) && c.id != escluso) c,
];

/// Il conto principale da cui si riempie un conto deposito o un salvadanaio.
class _SceltaPadre extends StatelessWidget {
  const _SceltaPadre({required this.principali, required this.iniziale, required this.onChanged});
  final List<Conto> principali;
  final String? iniziale;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DropdownButtonFormField<String?>(
      isExpanded: true,
      initialValue: principali.any((c) => c.id == iniziale) ? iniziale : null,
      decoration: const InputDecoration(
        labelText: 'Si riempie dal conto',
        helperText:
            'Per un conto che la banca non fa leggere all\'app (es. il conto deposito Revolut): '
            'i trasferimenti letti da questo conto aggiornano anche il suo saldo.',
        helperMaxLines: 3,
      ),
      items: [
        const DropdownMenuItem(value: null, child: Text('Nessuno: lo aggiorno io')),
        for (final c in principali)
          DropdownMenuItem(value: c.id, child: Text('${c.nome}${c.spazioCondiviso ? ' (condiviso)' : ''}')),
      ],
      onChanged: onChanged,
    ),
  );
}

/// Scheda di un conto: nome, tipo, banca, saldo di partenza, posizione,
/// archiviazione ed eliminazione (solo senza movimenti).
Future<void> apriConto(BuildContext context, Conto conto) async {
  final archivio = Servizi.of(context).archivio;
  final messaggi = ScaffoldMessenger.of(context);
  final dati = await archivio.datiConto(conto.id);
  if (!context.mounted) return;
  final nome = TextEditingController(text: dati.nome);
  final istituto = TextEditingController(text: dati.istituto ?? '');
  final saldo = TextEditingController(text: formattaImportoSemplice(dati.saldoInizialeCent));
  var tipo = tipiConto.containsKey(dati.tipo) ? dati.tipo : 'corrente';
  var giorno = dati.dataSaldoIniziale;
  String? errore;
  final principali = await _contiPrincipali(archivio, escluso: conto.id);
  var padre = dati.contoPadreId;
  if (!context.mounted) return;

  final azione = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: const Text('Conto'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nome,
                  decoration: const InputDecoration(labelText: 'Nome'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: tipo,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: [
                    for (final e in tipiConto.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => aggiorna(() => tipo = v ?? tipo),
                ),
                if (ArchivioSottoconti.tipi.contains(tipo) && principali.isNotEmpty)
                  _SceltaPadre(principali: principali, iniziale: padre, onChanged: (v) => padre = v),
                const SizedBox(height: 8),
                TextField(
                  controller: istituto,
                  decoration: const InputDecoration(labelText: 'Banca o istituto'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: saldo,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                    labelText: 'Saldo di partenza (€)',
                    helperText: 'Il saldo del conto all\'inizio del giorno qui sotto.',
                    errorText: errore,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Dal ${dataBreve(giorno)}')),
                    TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: giorno,
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now(),
                          helpText: 'Data del saldo di partenza',
                        );
                        if (d != null) aggiorna(() => giorno = d);
                      },
                      child: const Text('Cambia data'),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!dati.archiviato) ...[
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'su'),
                        icon: const Icon(Icons.arrow_upward),
                        label: const Text('Sposta su'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'giu'),
                        icon: const Icon(Icons.arrow_downward),
                        label: const Text('Sposta giù'),
                      ),
                    ],
                    if (tipiNonLiquidi.contains(dati.tipo) && !dati.archiviato)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'valore'),
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Aggiorna valore'),
                      ),
                    if (ArchivioSottoconti.tipi.contains(dati.tipo) && !dati.archiviato)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'saldo'),
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Aggiorna saldo'),
                      ),
                    if (dati.tipo == 'risparmio' && !dati.archiviato)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'interessi'),
                        icon: const Icon(Icons.percent),
                        label: const Text('Interessi'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, dati.archiviato ? 'riprendi' : 'archivia'),
                      icon: Icon(dati.archiviato ? Icons.unarchive_outlined : Icons.archive_outlined),
                      label: Text(dati.archiviato ? 'Riprendi' : 'Archivia'),
                    ),
                    if (dati.movimenti == 0)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'elimina'),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Elimina'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  dati.movimenti == 0
                      ? 'Il conto non ha movimenti: puoi eliminarlo.'
                      : 'Il conto ha ${dati.movimenti} movimenti: archiviandolo sparisce da elenchi e totali, '
                            'ma i movimenti restano.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(
            onPressed: () {
              if (nome.text.trim().isEmpty) return aggiorna(() => errore = 'Scrivi il nome del conto');
              try {
                centesimiDigitati(saldo.text);
              } on FormatException {
                return aggiorna(() => errore = 'Importo non valido');
              }
              Navigator.pop(context, 'salva');
            },
            child: const Text('Salva'),
          ),
        ],
      ),
    ),
  );
  switch (azione) {
    case 'salva':
      await archivio.modificaConto(
        conto.id,
        nome: nome.text.trim(),
        tipo: tipo,
        istituto: istituto.text.trim().isEmpty ? null : istituto.text.trim(),
        saldoInizialeCent: centesimiDigitati(saldo.text),
        dataSaldoIniziale: giorno,
        contoPadreId: ArchivioSottoconti.tipi.contains(tipo) ? padre : null,
      );
      final collegati = ArchivioSottoconti.tipi.contains(tipo) && padre != null
          ? await archivio.sottoconti.collegaPassati()
          : 0;
      messaggi.showSnackBar(
        SnackBar(
          content: Text(
            collegati == 0
                ? 'Conto aggiornato'
                : 'Conto aggiornato: collegati $collegati trasferimenti dal conto principale',
          ),
        ),
      );
    case 'valore':
      if (context.mounted) {
        await aggiornaValoreConto(context, accountId: conto.id, nome: dati.nome, saldoCent: conto.saldoCent);
      }
    case 'saldo':
      final automatici = await archivio.interessiDeposito.impostazioni(conto.id) != null;
      if (context.mounted) {
        await aggiornaValoreConto(
          context,
          accountId: conto.id,
          nome: dati.nome,
          saldoCent: conto.saldoCent,
          deposito: true,
          interessiAutomatici: automatici,
        );
      }
    case 'interessi':
      if (context.mounted) {
        await apriInteressiDeposito(
          context,
          contoId: conto.id,
          nome: dati.nome,
          cointestato: conto.spazioCondiviso,
        );
      }
    case 'su' || 'giu':
      await archivio.spostaConto(conto.id, su: azione == 'su');
    case 'archivia' || 'riprendi':
      await archivio.archiviaConto(conto.id, archiviato: azione == 'archivia');
      messaggi.showSnackBar(
        SnackBar(
          content: Text(azione == 'archivia' ? '${dati.nome} archiviato' : '${dati.nome} di nuovo attivo'),
        ),
      );
    case 'elimina':
      try {
        await archivio.eliminaConto(conto.id);
        messaggi.showSnackBar(SnackBar(content: Text('${dati.nome} eliminato')));
      } on StateError catch (e) {
        messaggi.showSnackBar(SnackBar(content: Text(e.message)));
      }
  }
}

/// Importo da scrivere in un campo, es. 1234,50 o -12,00.
String formattaImportoSemplice(int centesimi) {
  final segno = centesimi < 0 ? '-' : '';
  final a = centesimi.abs();
  return '$segno${a ~/ 100},${(a % 100).toString().padLeft(2, '0')}';
}

/// Come calcolare gli interessi di un conto deposito: il piano Revolut (o un
/// tasso scritto a mano). L'app li calcola ogni giorno come la banca.
Future<void> apriInteressiDeposito(
  BuildContext context, {
  required String contoId,
  required String nome,
  required bool cointestato,
}) async {
  final archivio = Servizi.of(context).archivio;
  final messaggi = ScaffoldMessenger.of(context);
  final attuali = await archivio.interessiDeposito.impostazioni(contoId);
  if (!context.mounted) return;
  final scelta = await showDialog<(ImpostazioniInteressi?,)>(
    context: context,
    builder: (_) => _Interessi(nome: nome, cointestato: cointestato, attuali: attuali),
  );
  if (scelta == null) return;
  await archivio.interessiDeposito.salva(contoId, scelta.$1);
  messaggi.showSnackBar(
    SnackBar(
      content: Text(
        scelta.$1 == null
            ? 'Interessi di $nome non più calcolati'
            : 'Interessi di $nome calcolati ogni giorno: ${scelta.$1!.descrizione(cointestato: cointestato)}',
      ),
    ),
  );
}

class _Interessi extends StatefulWidget {
  const _Interessi({required this.nome, required this.cointestato, required this.attuali});
  final String nome;
  final bool cointestato;
  final ImpostazioniInteressi? attuali;

  @override
  State<_Interessi> createState() => _InteressiState();
}

class _InteressiState extends State<_Interessi> {
  late PianoRevolut? _piano = widget.attuali?.piano;
  late final _tasso = TextEditingController(
    text: widget.attuali?.tassoLordo?.toString().replaceAll('.', ',') ?? '',
  );
  String? _errore;

  @override
  void dispose() {
    _tasso.dispose();
    super.dispose();
  }

  void _salva() {
    final piano = _piano;
    if (piano == null) return Navigator.pop(context, (null,));
    double? tasso;
    final testo = _tasso.text.trim().replaceAll('%', '').replaceAll(',', '.');
    if (testo.isNotEmpty) {
      tasso = double.tryParse(testo);
      if (tasso == null || tasso < 0 || tasso > 20) {
        return setState(() => _errore = 'Scrivi un tasso come 2,5');
      }
    }
    Navigator.pop(context, (ImpostazioniInteressi(piano: piano, tassoLordo: tasso),));
  }

  @override
  Widget build(BuildContext context) {
    final piccolo = Theme.of(context).textTheme.bodySmall;
    return AlertDialog(
      title: Text('Interessi di ${widget.nome}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<PianoRevolut?>(
                isExpanded: true,
                initialValue: _piano,
                decoration: const InputDecoration(labelText: 'Il tuo piano Revolut'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Non calcolarli')),
                  for (final p in PianoRevolut.values)
                    DropdownMenuItem(
                      value: p,
                      child: Text(
                        ImpostazioniInteressi(piano: p).descrizione(cointestato: widget.cointestato),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _piano = v),
              ),
              if (_piano != null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _tasso,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Tasso lordo diverso (%)',
                    hintText: 'vuoto = quello del piano',
                    helperText:
                        'Solo se Revolut ti mostra un altro tasso, per esempio la promozione per i nuovi '
                        'clienti (3,50% sui primi 15.000 € per 4 mesi) o un tasso cambiato.',
                    helperMaxLines: 3,
                    errorText: _errore,
                  ),
                  onSubmitted: (_) => _salva(),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Come fa Revolut: ogni giorno sul saldo di fine giornata, tasso lordo diviso i giorni '
                'dell\'anno; il giorno dopo arriva l\'accredito al netto della ritenuta del 26%, solo '
                'quando arriva a 0,01 € (prima si accumula). Nell\'app è un\'entrata al mese, '
                '"Interessi di dicembre", che cresce ogni giorno. Tassi del foglio informativo '
                'Revolut del $tassiRevolutAggiornatiAl: sono variabili, se cambiano scrivi qui il nuovo tasso.',
                style: piccolo,
              ),
              const SizedBox(height: 8),
              Text(
                'Sul conto deposito Revolut non si paga lo 0,20% di bollo: conta insieme al conto '
                'principale per i 34,20 € sopra i 5.000 € di giacenza media.',
                style: piccolo,
              ),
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

String _percento(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')}%';

/// Il saldo vero si spiega con un tasso diverso: lo si usa da qui in poi?
class _TassoCambiato extends StatelessWidget {
  const _TassoCambiato(this.v);
  final VerificaTasso v;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Revolut ha cambiato il tasso?'),
    content: SizedBox(
      width: 420,
      child: Text(
        'Dal ${data(v.dal)} l\'app ha calcolato ${euro(v.interessiCalcolatiCent)} di interessi netti, '
        'ma dal saldo in banca ne risultano ${euro(v.interessiVeriCent)}. È come un tasso del '
        '${_percento(v.tassoStimato!)} lordo invece del ${_percento(v.tassoLordo)}.\n\n'
        'Se Revolut ha cambiato il tasso (lo trovi nei dettagli del conto deposito), l\'app usa il '
        '${_percento(v.tassoStimato!)} dal ${data(v.dal)} in poi.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text('Lascia ${_percento(v.tassoLordo)}'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text('Usa ${_percento(v.tassoStimato!)}'),
      ),
    ],
  );
}
