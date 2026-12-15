// Profilo: account, uscita ed eliminazione dell'account.
part of '../profilo.dart';

/// Intestazione del profilo: iniziale, email, stato in breve e azioni dell'account.
class _Account extends StatelessWidget {
  const _Account({
    required this.email,
    required this.onCambiaPassword,
    required this.onEsci,
    required this.onElimina,
  });
  final String email;
  final VoidCallback onCambiaPassword;
  final VoidCallback onEsci;
  final VoidCallback onElimina;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriApp.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final iniziale = email.isEmpty ? '?' : email[0].toUpperCase();
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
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
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [schema.primary, schema.secondary]),
                ),
                child: Text(
                  iniziale,
                  style: testo.titleLarge?.copyWith(color: schema.onPrimary, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: testo.titleMedium?.copyWith(color: colori.testoSuGradiente),
                    ),
                    const SizedBox(height: 2),
                    const _StatoBreve(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton(onPressed: onCambiaPassword, child: const Text('Cambia password')),
              TextButton(onPressed: onEsci, child: const Text('Esci')),
              TextButton(onPressed: onElimina, child: const Text('Elimina account')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stato della sincronizzazione in una riga (i dettagli stanno in Avanzate).
class _StatoBreve extends StatelessWidget {
  const _StatoBreve();

  @override
  Widget build(BuildContext context) {
    final db = Servizi.of(context).archivio.db;
    final colore = ColoriApp.of(context).testoSuGradiente.withValues(alpha: 0.8);
    return StreamBuilder<SyncStatus>(
      stream: db.statusStream,
      initialData: db.currentStatus,
      builder: (context, s) {
        final (icona, titolo) = descriviSincronizzazione(s.data!, breve: true);
        return Row(
          children: [
            Icon(icona, size: 16, color: colore),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                titolo,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colore),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Cosa succede uscendo: se ci sono modifiche non inviate, lo dice chiaro.
String testoUscita(int inAttesa) {
  if (inAttesa == 0) {
    return 'I dati salvati su questo dispositivo vengono cancellati: sono già tutti sul server '
        'e li ritrovi al prossimo accesso.';
  }
  final quante = inAttesa == 1
      ? 'c\'è 1 modifica non ancora inviata'
      : 'ci sono $inAttesa modifiche non ancora inviate';
  return 'Attenzione: $quante al server, probabilmente perché manca la connessione. '
      'Se esci adesso ${inAttesa == 1 ? 'va persa' : 'vanno perse'}. '
      'Meglio aspettare che la sincronizzazione finisca.';
}

/// Conferma della cancellazione dell'account: cosa sparisce e la parola ELIMINA.
class _DialogoEliminaAccount extends StatefulWidget {
  const _DialogoEliminaAccount();

  @override
  State<_DialogoEliminaAccount> createState() => _DialogoEliminaAccountState();
}

class _DialogoEliminaAccountState extends State<_DialogoEliminaAccount> {
  final _parola = TextEditingController();

  @override
  void dispose() {
    _parola.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final pronta = _parola.text.trim().toUpperCase() == 'ELIMINA';
    return AlertDialog(
      title: const Text('Eliminare l\'account?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vengono cancellati per sempre dal server il tuo account e tutti i dati dei tuoi spazi '
                'personali: conti, movimenti, scadenze, obiettivi, budget, scontrini, garanzie, viaggi, '
                'collegamenti con la banca. Anche i dati su questo dispositivo vengono cancellati.',
                style: testo.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Lo spazio di coppia, se c\'è un\'altra persona, passa a lei e resta con i suoi dati. '
                'Se ci sei solo tu, viene cancellato anche quello.',
                style: testo.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Non si può annullare. Se vuoi tenere una copia, prima esporta un backup da Profilo > Backup.',
                style: testo.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _parola,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Scrivi ELIMINA per confermare'),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: schema.error, foregroundColor: schema.onError),
          onPressed: pronta ? () => Navigator.pop(context, true) : null,
          child: const Text('Elimina per sempre'),
        ),
      ],
    );
  }
}
