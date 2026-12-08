import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/servizi.dart';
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
Future<void> aggiornaValoreConto(
  BuildContext context, {
  required String accountId,
  required String nome,
  required int saldoCent,
}) async {
  final archivio = Servizi.of(context).archivio;
  final messaggi = ScaffoldMessenger.of(context);
  final valore = TextEditingController(text: formattaImportoSemplice(saldoCent));
  final oggi = DateTime.now();
  var giorno = DateTime(oggi.year, oggi.month, oggi.day);
  String? errore;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, aggiorna) => AlertDialog(
        title: Text('Valore di $nome'),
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
                  labelText: 'Nuovo valore (€)',
                  helperText: 'Ora ${euro(saldoCent)}. I debiti col meno.',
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
                'La differenza diventa un movimento "$descrizioneAggiornamentoValore": '
                'non conta né come spesa né come entrata.',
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
                centesimiDaTesto(valore.text);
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
  try {
    final id = await archivio.aggiornaValore(
      accountId,
      valoreCent: centesimiDaTesto(valore.text),
      data: giorno,
    );
    messaggi.showSnackBar(
      SnackBar(content: Text(id == null ? 'Il valore era già questo' : 'Valore di $nome aggiornato')),
    );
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
                onChanged: (v) => aggiorna(() => tipo = v ?? tipo),
              ),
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
                centesimiDaTesto(saldo.text);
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
  await archivio.creaConto(
    spaceId: spazio,
    nome: nome.text.trim(),
    tipo: tipo,
    istituto: istituto.text.trim().isEmpty ? null : istituto.text.trim(),
    saldoInizialeCent: centesimiDaTesto(saldo.text),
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
                  onChanged: (v) => tipo = v ?? tipo,
                ),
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
                centesimiDaTesto(saldo.text);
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
        saldoInizialeCent: centesimiDaTesto(saldo.text),
        dataSaldoIniziale: giorno,
      );
      messaggi.showSnackBar(const SnackBar(content: Text('Conto aggiornato')));
    case 'valore':
      if (context.mounted) {
        await aggiornaValoreConto(context, accountId: conto.id, nome: dati.nome, saldoCent: conto.saldoCent);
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
