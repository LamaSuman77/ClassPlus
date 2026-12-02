import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/auth_controller.dart';
import 'api/api_client.dart';
import 'auth/auth_gateway.dart';
import 'auth/firebase_auth_gateway.dart';
import 'storage/local_store.dart';

/// Overridden in main() with the instance loaded before runApp.
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

final localStoreProvider = Provider<LocalStore>((ref) => LocalStore(ref.watch(sharedPrefsProvider)));

/// Firebase Auth in the app; tests override this with a fake or the REST version.
final authGatewayProvider = Provider<AuthGateway>((ref) => FirebaseAuthGateway());

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    token: () => ref.read(authGatewayProvider).idToken(),
    onUnauthorized: () => ref.read(authControllerProvider.notifier).logout(expired: true),
  );
});
