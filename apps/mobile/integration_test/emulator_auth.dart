// Firebase Auth for the integration tests: the Auth emulator, through the pure-Dart REST
// gateway (the Firebase plugin can't run on the flutter-tester device).
//
// Needs the server running against the emulators (see README "Testing") and the demo
// teacher seeded with `npm run db:seed`.
import 'package:classpluse/core/auth/rest_auth_gateway.dart';
import 'package:classpluse/core/config.dart';

const demoEmail = 'demo@classpluse.app';
const demoPassword = 'Password123!';

/// `--dart-define=FIREBASE_AUTH_EMULATOR=host:port`, else the server's host on port 9099.
String get authEmulatorHost {
  final e = AppConfig.authEmulator;
  if (e != null) return '${e.host}:${e.port}';
  return '${Uri.parse(AppConfig.serverUrl).host}:9099';
}

RestAuthGateway emulatorAuthGateway() => RestAuthGateway(apiKey: 'test-api-key', emulatorHost: authEmulatorHost);

/// A fresh ID token for the seeded demo teacher.
Future<String> demoIdToken() async {
  final gateway = emulatorAuthGateway();
  await gateway.signIn(email: demoEmail, password: demoPassword);
  return (await gateway.idToken())!;
}
