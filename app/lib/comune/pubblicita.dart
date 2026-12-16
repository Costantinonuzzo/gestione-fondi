import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../configurazione.dart';
import '../dati/pubblicita.dart';
import '../dati/registro.dart';

/// Banner AdMob largo quanto lo schermo, da mettere in fondo a una pagina.
/// Occupa spazio solo quando un annuncio e' arrivato: prima, senza consenso,
/// senza rete o fuori da Android non disegna niente.
class BannerPubblicita extends StatefulWidget {
  const BannerPubblicita({super.key});

  @override
  State<BannerPubblicita> createState() => _BannerPubblicitaState();
}

class _BannerPubblicitaState extends State<BannerPubblicita> {
  BannerAd? _banner;
  bool _caricato = false;
  int? _larghezza;

  @override
  void initState() {
    super.initState();
    Pubblicita.istanza.puoMostrare.addListener(_carica);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _carica();
  }

  Future<void> _carica() async {
    if (!Pubblicita.supportata || !Pubblicita.istanza.puoMostrare.value || !mounted) return;
    final larghezza = MediaQuery.sizeOf(context).width.truncate();
    // stessa larghezza: il banner c'e' gia' (o si sta caricando)
    if (larghezza == _larghezza) return;
    _larghezza = larghezza;
    final misura = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(larghezza);
    if (misura == null || !mounted || larghezza != _larghezza) return;
    final vecchio = _banner;
    final banner = BannerAd(
      adUnitId: Configurazione.admobBanner,
      request: const AdRequest(),
      size: misura,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _caricato = true);
        },
        onAdFailedToLoad: (annuncio, errore) {
          annuncio.dispose();
          // "nessun annuncio" e' normale: niente righe nel registro
          if (errore.code != 3) Registro.avviso('Banner non caricato', errore.message);
          if (mounted) setState(() => _banner = null);
        },
      ),
    );
    setState(() {
      _banner = banner;
      _caricato = false;
    });
    await vecchio?.dispose();
    await banner.load();
  }

  @override
  void dispose() {
    Pubblicita.istanza.puoMostrare.removeListener(_carica);
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banner = _banner;
    if (banner == null || !_caricato) return const SizedBox.shrink();
    return Semantics(
      label: 'Pubblicità',
      container: true,
      child: SizedBox(
        width: double.infinity,
        height: banner.size.height.toDouble(),
        child: Center(
          child: SizedBox(
            width: banner.size.width.toDouble(),
            height: banner.size.height.toDouble(),
            child: AdWidget(ad: banner),
          ),
        ),
      ),
    );
  }
}
