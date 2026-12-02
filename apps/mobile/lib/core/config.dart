import 'dart:io' show Platform;

/// Server base URL (REST + Socket.io), e.g. `--dart-define=API_URL=http://192.168.1.20:4000`.
/// Defaults: Android emulator → host machine via 10.0.2.2; iOS simulator → localhost.
/// Physical phones need API_URL set to the computer's LAN IP.
abstract final class AppConfig {
  static const _fromEnv = String.fromEnvironment('API_URL');

  static String get serverUrl {
    if (_fromEnv.isNotEmpty) return _fromEnv.endsWith('/') ? _fromEnv.substring(0, _fromEnv.length - 1) : _fromEnv;
    try {
      if (Platform.isAndroid) return 'http://10.0.2.2:4000';
    } catch (_) {
      // Platform is unavailable on some test hosts.
    }
    return 'http://localhost:4000';
  }

  static String get apiBase => '$serverUrl/api/v1';

  /// Firebase Auth emulator for local development, e.g.
  /// `--dart-define=FIREBASE_AUTH_EMULATOR=localhost:9099` (with `adb reverse tcp:9099 tcp:9099`
  /// on a USB phone). Unset: the real Firebase project.
  static ({String host, int port})? get authEmulator {
    const raw = String.fromEnvironment('FIREBASE_AUTH_EMULATOR');
    if (raw.isEmpty) return null;
    final i = raw.lastIndexOf(':');
    return (host: raw.substring(0, i), port: int.parse(raw.substring(i + 1)));
  }

  /// Scheme used in session QR codes: classpluse://join/<code>
  static const deepLinkScheme = 'classpluse';
}
