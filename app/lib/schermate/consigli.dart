import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/ascolti.dart';
import '../comune/formati.dart';
import '../comune/tema.dart';
import '../comune/moduli.dart';
import '../dati/servizi.dart';
import 'banca.dart' show apriBanca;
import 'detraibili.dart';
import 'dettaglio_categoria.dart';
import 'piani.dart';
import 'scadenze.dart';

const _avvertenza =
    'I consigli nascono da regole semplici applicate ai tuoi movimenti: sono informazioni generali, '
    'non consulenza finanziaria personalizzata.';

(IconData, Color) _aspetto(TonoConsiglio tono, ColorScheme schema, ColoriApp colori) => switch (tono) {
  TonoConsiglio.attenzione => (Icons.warning_amber_rounded, schema.error),
  TonoConsiglio.suggerimento => (Icons.lightbulb_outline, schema.primary),
  TonoConsiglio.positivo => (Icons.check_circle_outline, colori.positivo),
};

String? _etichettaAzione(AzioneConsiglio? a) => switch (a) {
  AzioneConsiglio.creaFondoEmergenze => 'Crea l\'obiettivo',
  AzioneConsiglio.apriScadenze => 'Vedi le scadenze',
  AzioneConsiglio.apriCategoria => 'Vedi la categoria',
  AzioneConsiglio.apriDetraibili => 'Vedi le spese',
  AzioneConsiglio.aggiornaScadenza => 'Aggiorna la scadenza',
  AzioneConsiglio.apriBanca => 'Apri Banca',
  null => null,
};

Future<void> _esegui(BuildContext context, Consiglio c) async {
  final navigatore = Navigator.of(context);
  switch (c.azione) {
    case AzioneConsiglio.creaFondoEmergenze:
      await apriEditorObiettivo(context, nome: 'Fondo emergenze', importoCent: c.importoCent);
    case AzioneConsiglio.apriScadenze:
      await navigatore.push(MaterialPageRoute<void>(builder: (_) => const Scadenze()));
    case AzioneConsiglio.apriCategoria:
      final albero = await Servizi.of(context).archivio.categorie().first;
      final percorso = c.categoryId == null ? const [] : albero.percorso(c.categoryId!);
      if (percorso.isEmpty) return;
      await navigatore.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              DettaglioCategoria(macroId: percorso.first.id, nome: percorso.first.nome, mese: c.periodo),
        ),
      );
    case AzioneConsiglio.apriDetraibili:
      await apriDetraibili(context);
    case AzioneConsiglio.aggiornaScadenza:
      final id = c.riferimentoId, importo = c.importoCent;
      if (id == null || importo == null) return;
      final messaggi = ScaffoldMessenger.of(context);
      await Servizi.of(context).archivio.scadenze.aggiornaImporto(id, -importo);
      messaggi.showSnackBar(SnackBar(content: Text('Scadenza aggiornata a ${euro(importo)}')));
    case AzioneConsiglio.apriBanca:
      await apriBanca(context);
    case null:
      return;
  }
}

/// Ascolta i consigli finché il widget è montato.
mixin _AscoltaConsigli<T extends StatefulWidget> on State<T>, Ascolti<T> {
  List<Consiglio>? consigli;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('consigli', Servizi.of(context).archivio.consigli.consigli, (c) => consigli = c);
  }
}

/// I tre consigli più importanti, nel cruscotto.
class PuntiDiAttenzione extends StatefulWidget {
  const PuntiDiAttenzione({super.key});

  @override
  State<PuntiDiAttenzione> createState() => _PuntiDiAttenzioneState();
}

class _PuntiDiAttenzioneState extends State<PuntiDiAttenzione> with Ascolti, _AscoltaConsigli {
  @override
  Widget build(BuildContext context) {
    final elenco = consigli;
    if (elenco == null || elenco.isEmpty) return const SizedBox.shrink();
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.flag_outlined, size: 20, color: schema.primary),
                  const SizedBox(width: 8),
                  Text('Punti di attenzione', style: testo.titleMedium),
                ],
              ),
              const SizedBox(height: 8),
              for (final c in elenco.take(3))
                if (_aspetto(c.tono, schema, ColoriApp.of(context)) case (final icona, final colore))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconaModulo(icona, colore: colore, dimensione: 36),
                    title: Text(c.titolo),
                    subtitle: Text(c.testo, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => apriConsigli(context),
                  ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => apriConsigli(context),
                  child: Text('Tutti i consigli (${elenco.length})'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> apriConsigli(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Consigli()));

/// Elenco completo dei consigli, con il dato da cui nasce ciascuno.
class Consigli extends StatefulWidget {
  const Consigli({super.key});

  @override
  State<Consigli> createState() => _ConsigliState();
}

class _ConsigliState extends State<Consigli> with Ascolti, _AscoltaConsigli {
  int _nascosti = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _contaNascosti();
  }

  Future<void> _contaNascosti() async {
    if (!mounted) return;
    final n = await Servizi.of(context).archivio.consigli.contaNascosti();
    if (mounted) setState(() => _nascosti = n);
  }

  Future<void> _nascondi(Consiglio c) async {
    final archivio = Servizi.of(context).archivio.consigli;
    await archivio.nascondi(c);
    await _contaNascosti();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Consiglio nascosto. Torna se la situazione cambia.'),
        // con un'azione la SnackBar resterebbe aperta per sempre, anche sulle pagine dopo
        persist: false,
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () async {
            await archivio.ripristina(c);
            // la pagina puo' essere gia' chiusa: l'avviso resta qualche secondo
            if (mounted) await _contaNascosti();
          },
        ),
      ),
    );
  }

  Future<void> _ripristina() async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await Servizi.of(context).archivio.consigli.ripristinaNascosti();
    await _contaNascosti();
  }

  @override
  Widget build(BuildContext context) {
    final elenco = consigli;
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Consigli')),
      body: elenco == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (elenco.isEmpty)
                  const StatoVuoto(
                    icona: Icons.lightbulb_outline,
                    testo: 'Nessun consiglio per ora',
                    spiegazione: 'Serve almeno un mese completo di movimenti; con più mesi i confronti '
                        'diventano più utili.',
                  ),
                for (final c in elenco)
                  _SchedaConsiglio(c, onNascondi: () => _nascondi(c), onAzione: () => _esegui(context, c)),
                const SizedBox(height: 8),
                if (_nascosti > 0)
                  Center(
                    child: TextButton(
                      onPressed: _ripristina,
                      child: Text(
                        _nascosti == 1
                            ? 'Mostra il consiglio nascosto'
                            : 'Mostra i $_nascosti consigli nascosti',
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(_avvertenza, style: testo.bodySmall, textAlign: TextAlign.center),
                ),
              ],
            ),
    );
  }
}

class _SchedaConsiglio extends StatelessWidget {
  const _SchedaConsiglio(this.c, {required this.onNascondi, required this.onAzione});
  final Consiglio c;
  final VoidCallback onNascondi;
  final VoidCallback onAzione;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    final (icona, colore) = _aspetto(c.tono, schema, ColoriApp.of(context));
    final azione = _etichettaAzione(c.azione);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icona, color: colore),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.titolo, style: testo.titleMedium),
                        const SizedBox(height: 4),
                        Text(c.testo, style: testo.bodyMedium),
                        const SizedBox(height: 6),
                        Text(
                          'Perché: ${c.dato}',
                          style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: onNascondi, child: const Text('Nascondi')),
                      if (azione != null) ...[
                        const SizedBox(width: 4),
                        FilledButton.tonal(onPressed: onAzione, child: Text(azione)),
                      ],
                      const SizedBox(width: 8),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
