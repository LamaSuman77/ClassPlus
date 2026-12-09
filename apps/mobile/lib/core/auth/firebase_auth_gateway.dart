import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_client.dart';
import 'auth_gateway.dart';

/// Firebase Auth (email + password, and Google), matching the server's Firebase Auth project.
class FirebaseAuthGateway implements AuthGateway {
  FirebaseAuthGateway([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;

  /// Web OAuth 2.0 client ID for Firebase project `classplus-0707` (needed by Credential Manager on Android).
  static const _googleServerClientId = '14744157960-k2i8fvmjisbmf8ft25hq3u98nq9mhusa.apps.googleusercontent.com';

  final FirebaseAuth _auth;
  bool _googleInitialized = false;

  static AuthUser _user(User u, {String? fallbackName}) {
    final name = (u.displayName?.trim().isNotEmpty ?? false) ? u.displayName!.trim() : fallbackName?.trim();
    return AuthUser(uid: u.uid, email: u.email, displayName: name);
  }

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: _googleServerClientId);
    _googleInitialized = true;
  }

  @override
  AuthUser? get currentUser {
    final u = _auth.currentUser;
    return u == null ? null : _user(u);
  }

  @override
  Future<AuthUser> signIn({required String email, required String password}) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
      return _user(cred.user!);
    } on FirebaseAuthException catch (e) {
      throw authError(e.code, e.message);
    }
  }

  @override
  Future<AuthUser> signUp({required String email, required String password}) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      return _user(cred.user!);
    } on FirebaseAuthException catch (e) {
      throw authError(e.code, e.message);
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    try {
      await _ensureGoogleInitialized();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw ApiException('AUTH_FAILED', 'Google sign-in did not return an ID token. Please try again.');
      }
      final cred = await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return _user(cred.user!, fallbackName: account.displayName);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) {
        throw ApiException('AUTH_CANCELED', 'Google sign-in was canceled.');
      }
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError) {
        throw ApiException('AUTH_FAILED', 'Google sign-in is not configured for this app build.');
      }
      throw ApiException('AUTH_FAILED', e.description ?? 'Google sign-in failed, please try again.');
    } on FirebaseAuthException catch (e) {
      throw authError(e.code, e.message);
    }
  }

  @override
  bool get hasPasswordProvider =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  @override
  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw ApiException('AUTH_FAILED', 'Sign in again to change your password.');
    }
    try {
      final cred = EmailAuthProvider.credential(email: user.email!, password: currentPassword);
      await user.reauthenticateWithCredential(cred);
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      throw authError(e.code, e.message);
    }
  }

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    final u = _auth.currentUser;
    if (u == null) return null;
    try {
      return await u.getIdToken(forceRefresh);
    } on FirebaseAuthException catch (e) {
      throw authError(e.code, e.message);
    }
  }

  @override
  Future<void> signOut() async {
    await _auth.signOut();
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Best-effort Google sign-out so the account picker shows again next time.
      }
    }
  }
}
