import 'package:classpluse/core/auth/auth_gateway.dart';

/// In-memory sign-in for widget tests (Firebase can't start in the test VM).
class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({AuthUser? user}) : _user = user; // ignore: prefer_initializing_formals

  AuthUser? _user;

  @override
  AuthUser? get currentUser => _user;

  @override
  Future<AuthUser> signIn({required String email, required String password}) async =>
      _user = AuthUser(uid: 'fake-uid', email: email);

  @override
  Future<AuthUser> signUp({required String email, required String password}) async =>
      _user = AuthUser(uid: 'fake-uid', email: email);

  @override
  Future<AuthUser> signInWithGoogle() async =>
      _user = const AuthUser(uid: 'fake-google-uid', email: 'google@classpluse.app', displayName: 'Google Teacher');

  @override
  bool get hasPasswordProvider => true;

  @override
  Future<void> changePassword({required String currentPassword, required String newPassword}) async {}

  @override
  Future<String?> idToken({bool forceRefresh = false}) async => _user == null ? null : 'fake-id-token';

  @override
  Future<void> signOut() async => _user = null;
}
