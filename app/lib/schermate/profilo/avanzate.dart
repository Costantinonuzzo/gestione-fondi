// Profilo: pagina Avanzate (sincronizzazione, diagnostica, informazioni).
part of '../profilo.dart';

/// Ultima modifica rifiutata dal server, se c'e'.
class _Rifiuto extends StatelessWidget {
  const _Rifiuto();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Servizi.of(context).sinc.ultimoRifiuto,
    builder: (context, rifiuto, _) => rifiuto == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Una modifica è stata rifiutata dal server'),
                subtitle: Text(rifiuto),
              ),
            ),
          ),
  );
}

/// Le cose tecniche, lontane dall'uso di tutti i giorni.
Future<void> apriAvanzate(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaAvanzate()));

class PaginaAvanzate extends StatelessWidget {
  const PaginaAvanzate({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avanzate')),
      body: ListView(
        padding: paddingImpostazioni(context),
        children: [
          GruppoImpostazioni(
            titolo: 'Sincronizzazione',
            icona: Icons.cloud_outlined,
            children: [const _StatoConAttesa(), const _Rifiuto()],
          ),
          const GruppoImpostazioni(
            titolo: 'Diagnostica',
            icona: Icons.bug_report_outlined,
            children: [RigaRegistro(), RigaSegnalazione()],
          ),
          GruppoImpostazioni(
            titolo: 'Informazioni',
            icona: Icons.info_outline,
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Licenze'),
                  subtitle: const Text('Pacchetti e carattere usati dall\'app'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(context: context, applicationName: 'Gestione Fondi'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stato della sincronizzazione con le modifiche ancora da inviare.
class _StatoConAttesa extends StatefulWidget {
  const _StatoConAttesa();

  @override
  State<_StatoConAttesa> createState() => _StatoConAttesaState();
}

class _StatoConAttesaState extends State<_StatoConAttesa> {
  Stream<int>? _attesa;

  @override
  Widget build(BuildContext context) {
    final servizi = Servizi.of(context);
    _attesa ??= servizi.sinc.osservaModificheInAttesa();
    final db = servizi.archivio.db;
    return StreamBuilder<SyncStatus>(
      stream: db.statusStream,
      initialData: db.currentStatus,
      builder: (context, s) => StreamBuilder<int>(
        stream: _attesa,
        initialData: 0,
        builder: (context, n) => _StatoSincronizzazione(s.data!, inAttesa: n.data ?? 0),
      ),
    );
  }
}

class _StatoSincronizzazione extends StatelessWidget {
  const _StatoSincronizzazione(this.stato, {this.inAttesa = 0});
  final SyncStatus stato;

  /// Modifiche salvate qui e non ancora arrivate al server.
  final int inAttesa;

  @override
  Widget build(BuildContext context) {
    final (icona, titolo) = descriviSincronizzazione(stato);
    final ultima = stato.lastSyncedAt;
    final righe = [
      if (ultima != null)
        'Ultima sincronizzazione: ${data(ultima)} '
            '${ultima.hour.toString().padLeft(2, '0')}:${ultima.minute.toString().padLeft(2, '0')}',
      if (inAttesa > 0)
        inAttesa == 1 ? '1 modifica in attesa di invio' : '$inAttesa modifiche in attesa di invio',
    ];
    return Card(
      child: ListTile(
        leading: Icon(icona),
        title: Text(titolo),
        subtitle: righe.isEmpty ? null : Text(righe.join('\n')),
      ),
    );
  }
}
