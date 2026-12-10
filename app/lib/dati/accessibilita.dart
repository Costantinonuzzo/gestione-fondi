import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart';

/// Quanto grande e' il testo rispetto a quello del sistema.
enum DimensioneTesto {
  normale(1, 'Normale'),
  grande(1.15, 'Grande'),
  moltoGrande(1.3, 'Molto grande');

  const DimensioneTesto(this.fattore, this.nome);

  /// Moltiplica la scala scelta nelle impostazioni del telefono o del PC.
  final double fattore;
  final String nome;
}

/// Dimensione del testo e contrasto scelti in Profilo > App, in aggiunta a
/// quelli del sistema (che l'app segue comunque).
@immutable
class ImpostazioniAccessibilita {
  const ImpostazioniAccessibilita({this.testo = DimensioneTesto.normale, this.altoContrasto = false});

  factory ImpostazioniAccessibilita.daJson(Map<String, Object?> json) => ImpostazioniAccessibilita(
    testo: DimensioneTesto.values.asNameMap()[json['testo']] ?? DimensioneTesto.normale,
    altoContrasto: json['altoContrasto'] == true,
  );

  final DimensioneTesto testo;

  /// Testi secondari e bordi piu' marcati. Si accende da solo anche quando il
  /// sistema chiede il contrasto alto.
  final bool altoContrasto;

  Map<String, Object?> toJson() => {'testo': testo.name, 'altoContrasto': altoContrasto};

  ImpostazioniAccessibilita copyWith({DimensioneTesto? testo, bool? altoContrasto}) =>
      ImpostazioniAccessibilita(
        testo: testo ?? this.testo,
        altoContrasto: altoContrasto ?? this.altoContrasto,
      );

  @override
  bool operator ==(Object other) =>
      other is ImpostazioniAccessibilita && other.testo == testo && other.altoContrasto == altoContrasto;

  @override
  int get hashCode => Object.hash(testo, altoContrasto);
}

/// Le impostazioni di accessibilita' salvate su questo dispositivo.
class Accessibilita extends ValueNotifier<ImpostazioniAccessibilita> {
  Accessibilita(this.db) : super(const ImpostazioniAccessibilita());
  final PowerSyncDatabase db;

  static const _chiave = 'accessibilita';

  /// Da chiamare prima di disegnare l'app, cosi' il testo non cambia misura sotto gli occhi.
  Future<void> carica() async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiave]);
    final testo = r?['valore'] as String?;
    if (testo == null) return;
    try {
      value = ImpostazioniAccessibilita.daJson(jsonDecode(testo) as Map<String, Object?>);
    } catch (_) {
      value = const ImpostazioniAccessibilita();
    }
  }

  Future<void> imposta(ImpostazioniAccessibilita nuove) async {
    value = nuove;
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        _chiave,
        jsonEncode(nuove.toJson()),
      ]);
    });
  }
}

/// La scala del testo dell'app: quella del sistema moltiplicata per il fattore scelto.
class ScalaTesto extends TextScaler {
  const ScalaTesto(this.sistema, this.fattore);
  final TextScaler sistema;
  final double fattore;

  @override
  double scale(double fontSize) => sistema.scale(fontSize) * fattore;

  @override
  double get textScaleFactor => sistema.scale(1) * fattore;

  @override
  bool operator ==(Object other) =>
      other is ScalaTesto && other.sistema == sistema && other.fattore == fattore;

  @override
  int get hashCode => Object.hash(sistema, fattore);
}
