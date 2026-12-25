/// Build-time settings, passed with `--dart-define` (never committed).
///
/// ```sh
/// flutter run --dart-define=SHOP=dar_dahab \
///   --dart-define=SUPABASE_ANON_KEY=... [--dart-define=SUPABASE_URL=...]
/// ```
abstract final class Env {
  /// Folder name under `shops/` (or under `saudi/` for a Saudi shop).
  static const shop = String.fromEnvironment('SHOP', defaultValue: 'dar_dahab');

  /// Overrides `supabase_url` from shop.json when given.
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Overrides `supabase_anon_key` from shop.json when given (the key is
  /// public-safe; RLS protects the data).
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// In-memory FAKE backend + demo accounts. Only for tests / development:
  /// `--dart-define=DEMO=true`. Production builds never set this.
  static const demo = bool.fromEnvironment('DEMO');

  /// Demo only: open the shop tools and add sample workshops / orders, for a
  /// clickable preview (`--dart-define=TOOLS_PREVIEW=true`).
  static const toolsPreview = bool.fromEnvironment('TOOLS_PREVIEW');

  /// Trial copy of a shop made with tool/new_shop.py: opens on sample data by
  /// itself, with no server. Only the gold price is real. Nothing is kept.
  static const trial = bool.fromEnvironment('TRIAL');

  /// Build number (pubspec `+N`) passed by the release workflow; fallback
  /// when the platform does not report one.
  static const appBuild = int.fromEnvironment('APP_BUILD');
}

/// The running build number: the platform's (`PackageInfo.buildNumber`),
/// else [fallback] (`--dart-define=APP_BUILD`), else 0 (unknown).
int resolveAppBuild(String platformBuild, {int fallback = Env.appBuild}) {
  final n = int.tryParse(platformBuild.trim());
  return n != null && n > 0 ? n : (fallback > 0 ? fallback : 0);
}
