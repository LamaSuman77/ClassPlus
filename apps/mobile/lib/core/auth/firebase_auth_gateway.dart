import 'package:firebase_auth/firebase_auth.dart';

import 'auth_gateway.dart';

/// Firebase Auth (email + password), the same sign-in the team's Firebase backend uses.
class FirebaseAuthGateway implements AuthGateway {
  FirebaseAuthGateway([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  static AuthUser _user(User u) => AuthUser(uid: u.uid, email: u.email);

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
  Future<void> signOut() => _auth.signOut();
}
