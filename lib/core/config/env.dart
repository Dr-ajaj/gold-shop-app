/// Build-time settings, passed with `--dart-define` (never committed).
///
/// ```sh
/// flutter run --dart-define=SHOP=dar_dahab \
///   --dart-define=SUPABASE_ANON_KEY=... [--dart-define=SUPABASE_URL=...]
/// ```
abstract final class Env {
  /// Folder name under `shops/`.
  static const shop = String.fromEnvironment('SHOP', defaultValue: 'dar_dahab');

  /// Overrides `supabase_url` from shop.json when given.
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Overrides `supabase_anon_key` from shop.json when given (the key is
  /// public-safe; RLS protects the data).
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// In-memory FAKE backend + demo accounts. Only for tests / development:
  /// `--dart-define=DEMO=true`. Production builds never set this.
  static const demo = bool.fromEnvironment('DEMO');
}
