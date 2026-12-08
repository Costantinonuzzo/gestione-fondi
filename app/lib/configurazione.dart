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

  static bool get sincronizzazioneConfigurata => powersyncUrl.isNotEmpty;
}
