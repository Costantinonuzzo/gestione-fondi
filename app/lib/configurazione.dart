/// Configurazione dei servizi. I valori si possono sostituire in fase di build:
/// flutter run --dart-define=POWERSYNC_URL=https://xxxx.powersync.journeyapps.com
///
/// La chiave "publishable" di Supabase non e' un segreto: identifica il
/// progetto, mentre i dati sono protetti dai permessi del database (RLS).
abstract final class Configurazione {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://nvnaxqrtyxozflxwqddr.supabase.co',
  );
  static const supabaseChiave = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_BBYc5LJhjhDFIan5DGfnBQ_XbJp56yx',
  );

  /// Indirizzo dell'istanza PowerSync. Vuoto finche' non e' configurata.
  static const powersyncUrl = String.fromEnvironment(
    'POWERSYNC_URL',
    defaultValue: 'https://6b174d74d1877570e4eb36d7.powersync.journeyapps.com',
  );

  /// Unita' pubblicitaria AdMob del banner (solo Android). Di base quella di
  /// prova di Google, che mostra annunci finti "Test Ad": si sostituisce con
  /// il secret ADMOB_BANNER_ID del repo (vedi docs/rilasci.md, "Pubblicita'").
  /// Un valore vuoto passato dalla CI vale come "non impostato"; "spenta"
  /// toglie i banner.
  static const _admobBanner = String.fromEnvironment('ADMOB_BANNER_ID');
  static String get admobBanner => switch (_admobBanner) {
    '' => admobBannerProva,
    'spenta' => '',
    final id => id,
  };
  static const admobBannerProva = 'ca-app-pub-3940256099942544/9214589741';

  /// true finche' non c'e' un'unita' AdMob vera: banner "Test Ad" di Google.
  static bool get annunciDiProva => admobBanner == admobBannerProva;

  static bool get sincronizzazioneConfigurata => powersyncUrl.isNotEmpty;
}
