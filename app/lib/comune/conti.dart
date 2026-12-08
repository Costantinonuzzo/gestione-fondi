import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../dati/archivio.dart';
import '../dati/servizi.dart';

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
  'investimenti': 'Investimenti',
  'prestito': 'Prestito o finanziamento',
};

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
                  labelText: 'Saldo di oggi (€)',
                  helperText: 'Se importi un estratto conto, il saldo viene preso da lì.',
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
