import '../api/api_client.dart';

/// The signed-in Firebase account (not yet the teacher profile, which comes from our server).
class AuthUser {
  const AuthUser({required this.uid, this.email, this.displayName});

  final String uid;
  final String? email;
  final String? displayName;
}

/// Sign-in provider. The app uses Firebase Auth ([FirebaseAuthGateway]); tests can use the
/// pure-Dart REST version against the Auth emulator ([RestAuthGateway]).
///
/// Errors are thrown as [ApiException] with the same codes the server used before, so the
/// screens show them the same way: INVALID_CREDENTIALS, CONFLICT, VALIDATION_ERROR (with
/// field details), NETWORK, RATE_LIMITED.
abstract class AuthGateway {
  AuthUser? get currentUser;

  Future<AuthUser> signIn({required String email, required String password});

  Future<AuthUser> signUp({required String email, required String password});

  Future<AuthUser> signInWithGoogle();

  bool get hasPasswordProvider;

  Future<void> changePassword({required String currentPassword, required String newPassword});

  /// A valid ID token for our server (refreshed automatically when close to expiry), or null
  /// when nobody is signed in.
  Future<String?> idToken({bool forceRefresh = false});

  Future<void> signOut();
}

/// Maps Firebase Auth error codes (plugin `e.code` or REST `error.message`) to [ApiException].
ApiException authError(String code, [String? fallback]) {
  final c = code.toLowerCase().replaceAll('_', '-');
  if (c.startsWith('weak-password')) {
    return ApiException('VALIDATION_ERROR', 'Password is too weak', details: [
      {'path': 'password', 'message': 'Use at least 8 characters'},
    ]);
  }
  switch (c) {
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'wrong-password':
    case 'user-not-found':
    case 'email-not-found':
    case 'invalid-password':
      return ApiException('INVALID_CREDENTIALS', 'Email or password is incorrect', status: 401);
    case 'email-already-in-use':
    case 'email-exists':
      return ApiException('CONFLICT', 'An account with this email already exists', status: 409, details: [
        {'path': 'email', 'message': 'An account with this email already exists'},
      ]);
    case 'invalid-email':
      return ApiException('VALIDATION_ERROR', 'Enter a valid email address', details: [
        {'path': 'email', 'message': 'Enter a valid email address'},
      ]);
    case 'user-disabled':
      return ApiException('ACCOUNT_DISABLED', 'This account has been disabled', status: 403);
    case 'too-many-requests':
    case 'too-many-attempts-try-later':
      return ApiException('RATE_LIMITED', 'Too many attempts, please try again later', status: 429);
    case 'network-request-failed':
      return ApiException('NETWORK', "Can't reach the sign-in service. Check your internet connection.");
    default:
      return ApiException('AUTH_FAILED', fallback ?? 'Sign-in failed, please try again');
  }
}
