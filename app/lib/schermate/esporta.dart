import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/errori.dart';
import '../dati/archivio.dart';
import '../dati/resoconto.dart';
import '../dati/servizi.dart';

/// Salva i byte di un file scelto dall'utente; restituisce dove (null = annullato).
typedef SalvaFile = Future<String?> Function(String nome, Uint8List byte);

/// Dialogo "Salva con nome" per un file Excel o zip (dall'estensione di [nome]).
Future<String?> salvaFileConDialogo(String nome, Uint8List byte, {String titolo = 'Salva il file'}) async {
  final zip = nome.toLowerCase().endsWith('.zip');
  final estensioni = [zip ? 'zip' : 'xlsx'];
  final uri = await FilePicker.saveFile(
    dialogTitle: titolo,
    fileName: nome,
    bytes: byte,
    mimeType: zip ? 'application/zip' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    darwinOptions: DarwinOptions(saveExtensions: estensioni),
    windowsOptions: WindowsOptions(saveExtensions: estensioni),
    linuxOptions: LinuxOptions(saveExtensions: estensioni),
  );
  if (uri == null) return null;
  return uri.scheme == 'file' ? uri.toFilePath() : nome;
}

Future<String?> _salvaConDialogo(String nome, Uint8List byte) =>
    salvaFileConDialogo(nome, byte, titolo: 'Salva il resoconto');

/// Crea e salva il resoconto Excel di un periodo qualsiasi (es. un anno intero).
Future<void> esportaResoconto(
  BuildContext context, {
  required DateTime da,
  required DateTime a,
  Spazio? spazio,
  SalvaFile? salva,
}) async {
  final archivio = Servizi.of(context).archivio;
  final messaggi = ScaffoldMessenger.of(context);
  try {
    final resoconto = await archivio.resoconto(da: da, a: a, spazio: spazio);
    final byte = creaResocontoXlsx(resoconto, comprimi: ZLibEncoder(raw: true).convert);
    final dove = await (salva ?? _salvaConDialogo)(nomeResoconto(resoconto.spazio, da, a), byte);
    if (dove == null) return;
    messaggi.showSnackBar(
      SnackBar(content: Text('Resoconto salvato: $dove (${resoconto.righe.length} movimenti)')),
    );
  } catch (e) {
    messaggi.showSnackBar(
      SnackBar(content: Text('Non sono riuscito a creare il file: ${messaggioErrore(e)}')),
    );
  }
}

/// Nome del file del resoconto: Resoconto_Casa_2026-01_2026-12.xlsx
String nomeResoconto(String spazio, DateTime da, DateTime a) {
  String mese(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
  final nome = spazio.replaceAll(RegExp(r'[^A-Za-z0-9À-ÿ ]'), '').trim().replaceAll(' ', '_');
  final periodo = mese(da) == mese(a) ? mese(da) : '${mese(da)}_${mese(a)}';
  return 'Resoconto_${nome.isEmpty ? 'spazio' : nome}_$periodo.xlsx';
}

/// "al 3 marzo" ma "all'8 marzo" e "all'11 marzo" (dal / dall').
String _preposizione(String p, DateTime d) => d.day == 8 || d.day == 11 ? "${p}l'" : '$p ';

/// Finestra "Esporta in Excel": periodo di 1, 3, 6 o 12 mesi e spazio.
Future<void> apriEsportazione(BuildContext context, {SalvaFile? salva, DateTime Function()? oggi}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _Esporta(salva: salva ?? _salvaConDialogo, oggi: oggi ?? DateTime.now),
  );
}

class _Esporta extends StatefulWidget {
  const _Esporta({required this.salva, required this.oggi});
  final SalvaFile salva;
  final DateTime Function() oggi;

  @override
  State<_Esporta> createState() => _EsportaState();
}

class _EsportaState extends State<_Esporta> {
  static final _giorno = DateFormat('d MMMM yyyy', 'it_IT');
  Future<List<Spazio>>? _spazi;
  int _mesi = 1;
  bool _meseInCorso = true;
  String? _spazio; // null = tutti
  bool _lavoro = false;
  String? _errore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spazi ??= Servizi.of(context).archivio.spazi().first;
  }

  Future<void> _crea(List<Spazio> spazi) async {
    final archivio = Servizi.of(context).archivio;
    final messaggi = ScaffoldMessenger.of(context);
    final navigatore = Navigator.of(context);
    setState(() {
      _lavoro = true;
      _errore = null;
    });
    try {
      final (da, a) = periodoResoconto(_mesi, oggi: widget.oggi(), meseInCorso: _meseInCorso);
      final spazio = spazi.where((s) => s.id == _spazio).firstOrNull;
      final resoconto = await archivio.resoconto(da: da, a: a, spazio: spazio);
      final byte = creaResocontoXlsx(resoconto, comprimi: ZLibEncoder(raw: true).convert);
      final dove = await widget.salva(nomeResoconto(resoconto.spazio, da, a), byte);
      if (dove == null) {
        if (mounted) setState(() => _lavoro = false);
        return;
      }
      navigatore.pop();
      messaggi.showSnackBar(
        SnackBar(content: Text('Resoconto salvato: $dove (${resoconto.righe.length} movimenti)')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lavoro = false;
        _errore = 'Non sono riuscito a creare il file: ${messaggioErrore(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final (da, a) = periodoResoconto(_mesi, oggi: widget.oggi(), meseInCorso: _meseInCorso);
    final testo = Theme.of(context).textTheme;
    return FutureBuilder<List<Spazio>>(
      future: _spazi,
      builder: (context, s) {
        final spazi = s.data ?? const <Spazio>[];
        return AlertDialog(
          title: const Text('Esporta in Excel'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Periodo', style: testo.labelLarge),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1 mese')),
                    ButtonSegment(value: 3, label: Text('3 mesi')),
                    ButtonSegment(value: 6, label: Text('6 mesi')),
                    ButtonSegment(value: 12, label: Text('12 mesi')),
                  ],
                  selected: {_mesi},
                  onSelectionChanged: (v) => setState(() => _mesi = v.first),
                ),
                CheckboxListTile(
                  value: _meseInCorso,
                  onChanged: (v) => setState(() => _meseInCorso = v ?? true),
                  title: const Text('Comprendi il mese in corso'),
                  subtitle: const Text('Togli la spunta per avere solo mesi interi'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                Text(
                  '${_preposizione('Dal', da)}${_giorno.format(da)} ${_preposizione('al', a)}${_giorno.format(a)}',
                  style: testo.bodyMedium,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _spazio,
                  decoration: const InputDecoration(labelText: 'Spazio'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Tutti gli spazi')),
                    for (final x in spazi)
                      DropdownMenuItem(
                        value: x.id,
                        child: Text('${x.nome} · ${x.condiviso ? 'condiviso' : 'personale'}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _spazio = v),
                ),
                const SizedBox(height: 16),
                Text(
                  'Il file contiene: riepilogo mese per mese, spese per categoria e in dettaglio, '
                  'entrate, tutti i movimenti e le scadenze per settore.',
                  style: testo.bodySmall,
                ),
                if (_errore != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_errore!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
            FilledButton.icon(
              onPressed: _lavoro || !s.hasData ? null : () => _crea(spazi),
              icon: _lavoro
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.file_download_outlined),
              label: const Text('Crea file Excel'),
            ),
          ],
        );
      },
    );
  }
}
