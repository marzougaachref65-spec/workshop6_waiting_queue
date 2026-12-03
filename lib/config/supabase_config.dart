import 'dart:convert';

/// Supabase configuration supplied at build/run time.
///
/// ```sh
/// flutter run \
///   --dart-define=SUPABASE_URL=https://your-project.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=your-publishable-key
/// ```
///
/// When either value is empty, or when a privileged secret/service_role key is
/// supplied, the app runs in offline-only mode and keeps all clients in the
/// local SQLite database.
class SupabaseConfig {
  const SupabaseConfig._();

  static const String url = String.fromEnvironment('SUPABASE_URL');

  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get isConfigured =>
      url.isNotEmpty && anonKey.isNotEmpty && isPublishableKey(anonKey);

  static bool get hasPrivilegedKey =>
      anonKey.isNotEmpty && !isPublishableKey(anonKey);

  static bool isPublishableKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (trimmed.startsWith('sb_secret_')) {
      return false;
    }
    if (trimmed.startsWith('sb_publishable_')) {
      return true;
    }

    final parts = trimmed.split('.');
    if (parts.length != 3) {
      return true;
    }

    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      return !payload.contains('"service_role"');
    } catch (_) {
      return true;
    }
  }
}
