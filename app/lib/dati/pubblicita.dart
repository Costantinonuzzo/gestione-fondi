import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../configurazione.dart';
import 'registro.dart';

/// Pubblicita' con Google AdMob, solo sul telefono Android.
///
/// All'avvio chiede a Google (UMP) se serve il consenso GDPR e, se serve,
/// mostra il modulo di Google. I banner si caricano solo quando Google dice
/// che si possono chiedere annunci ([puoMostrare]). Su Windows, sul web e nei
/// test non fa nulla.
class Pubblicita {
  Pubblicita._();

  static final istanza = Pubblicita._();

  /// Android, e l'unita' pubblicitaria non e' stata spenta con un ID vuoto.
  static bool get supportata => !kIsWeb && Platform.isAndroid && Configurazione.admobBanner.isNotEmpty;

  /// true quando si possono caricare i banner (consenso dato o non richiesto).
  final puoMostrare = ValueNotifier<bool>(false);

  /// true quando va offerto in Profilo il bottone per cambiare le scelte
  /// sulla privacy (in Europa e' obbligatorio).
  final serveSceltaPrivacy = ValueNotifier<bool>(false);

  bool _avviata = false;

  /// Da chiamare una volta, dopo il primo disegno dell'app.
  Future<void> avvia() async {
    if (!supportata || _avviata) return;
    _avviata = true;
    final fatto = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        ConsentForm.loadAndShowConsentFormIfRequired((errore) async {
          if (errore != null) Registro.avviso('Modulo del consenso pubblicita\'', errore.message);
          await _aggiorna();
          if (!fatto.isCompleted) fatto.complete();
        });
      },
      (errore) async {
        // senza rete: se il consenso era gia' stato dato, canRequestAds e' comunque vero
        if (!Configurazione.annunciDiProva) Registro.avviso('Consenso pubblicita\' non aggiornato', errore.message);
        await _aggiorna();
        if (!fatto.isCompleted) fatto.complete();
      },
    );
    // anche se il modulo e' ancora aperto, si prova con l'ultimo consenso noto
    await _aggiorna();
    await fatto.future;
  }

  Future<void> _aggiorna() async {
    try {
      // con gli ID di prova di Google il modulo del consenso non e' configurato
      // (manca l'account AdMob) e gli annunci sono finti: si mostrano comunque
      final puo = await ConsentInformation.instance.canRequestAds() || Configurazione.annunciDiProva;
      if (puo && !puoMostrare.value) {
        await MobileAds.instance.initialize();
      }
      puoMostrare.value = puo;
      serveSceltaPrivacy.value =
          await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (e, pila) {
      Registro.errore('Pubblicita\' non avviata', e, pila);
    }
  }

  /// Riapre il modulo di Google per cambiare le scelte (Profilo > Privacy).
  Future<void> cambiaScelte() async {
    final fatto = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((errore) async {
      if (errore != null) Registro.avviso('Scelte sulla pubblicita\'', errore.message);
      await _aggiorna();
      fatto.complete();
    });
    return fatto.future;
  }
}
