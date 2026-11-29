/// Derleme zamanı ayarları: `--dart-define-from-file=env/dev.json`
/// (anahtarlar için env/dev.example.json).
class Env {
  const Env._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const _demo = bool.fromEnvironment('DEMO');

  static bool get supabaseConfigured => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// Demo: açıkça istenmişse ya da Supabase ayarlanmamışsa.
  static bool get demo => _demo || !supabaseConfigured;
}
