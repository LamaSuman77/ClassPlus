import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_gateway.dart';
import '../../core/providers.dart';

class Lecturer {
  const Lecturer({required this.id, required this.name, required this.email, this.avatarUrl});

  final String id;
  final String name;
  final String email;
  final String? avatarUrl;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  factory Lecturer.fromJson(Map<String, dynamic> j) => Lecturer(
        id: j['id'] as String,
        name: j['name'] as String,
        email: j['email'] as String,
        avatarUrl: j['avatarUrl'] as String?,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email, 'avatarUrl': avatarUrl};
}

class SystemAdmin {
  const SystemAdmin({required this.id, required this.name, required this.email, required this.isMainAdmin});

  final String id;
  final String name;
  final String email;
  final bool isMainAdmin;

  factory SystemAdmin.fromJson(Map<String, dynamic> j) => SystemAdmin(
        id: j['id'] as String,
        name: j['name'] as String,
        email: j['email'] as String,
        isMainAdmin: j['isMainAdmin'] == true || j['role'] == 'main_admin',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'isMainAdmin': isMainAdmin,
      };
}

class AuthState {
  const AuthState({this.lecturer, this.admin, this.sessionExpired = false});

  /// The teacher profile from our server (teachers/{uid}); null when signed out or admin-only.
  final Lecturer? lecturer;

  /// The system admin profile (admins/{uid}); null for teachers or when signed out.
  final SystemAdmin? admin;

  /// True right after an automatic logout caused by a 401 (shown on the login screen).
  final bool sessionExpired;

  bool get isLoggedIn => lecturer != null || admin != null;
  bool get isAdmin => admin != null;
  bool get isTeacher => lecturer != null;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Sign-in with Firebase Auth, then the teacher or admin profile from our server.
class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    // Firebase keeps the sign-in between launches; the profile is cached so the app opens offline.
    final user = _gateway.currentUser;
    if (user == null) return const AuthState();
    final store = ref.read(localStoreProvider);
    SystemAdmin? admin;
    Lecturer? lecturer;
    final rawAdmin = store.adminProfile;
    if (rawAdmin != null) {
      try {
        final parsed = SystemAdmin.fromJson(rawAdmin);
        if (parsed.id == user.uid) admin = parsed;
      } catch (_) {}
    }
    final rawProfile = store.lecturerProfile;
    if (rawProfile != null) {
      try {
        final parsed = Lecturer.fromJson(rawProfile);
        if (parsed.id == user.uid) lecturer = parsed;
      } catch (_) {}
    }
    if (admin != null || lecturer != null) {
      return AuthState(lecturer: lecturer, admin: admin);
    }
    return const AuthState();
  }

  AuthGateway get _gateway => ref.read(authGatewayProvider);
  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> login({required String email, required String password}) =>
      _completeSignIn(() => _gateway.signIn(email: email, password: password), fallbackEmail: email);

  /// Signs in (or creates an account) with Google, then loads or registers the teacher profile.
  Future<void> loginWithGoogle() => _completeSignIn(_gateway.signInWithGoogle);

  Future<void> _completeSignIn(Future<AuthUser> Function() authenticate, {String? fallbackEmail}) async {
    final user = await authenticate();
    try {
      final rawName = user.displayName?.trim();
      final fallbackName = (rawName != null && rawName.isNotEmpty)
          ? (rawName.length > 100 ? rawName.substring(0, 100) : rawName)
          : _nameFromEmail(user.email ?? fallbackEmail ?? '');
      await _loadProfile(fallbackName: fallbackName);
    } catch (_) {
      await _gateway.signOut();
      rethrow;
    }
  }

  /// Creates the Firebase account, then the teacher profile. If an earlier attempt created the
  /// account but not the profile (e.g. the connection dropped), signing up again finishes it.
  Future<void> register({required String name, required String email, required String password}) async {
    try {
      await _gateway.signUp(email: email, password: password);
    } on ApiException catch (e) {
      if (e.code != 'CONFLICT') rethrow;
      try {
        await _gateway.signIn(email: email, password: password);
      } on ApiException {
        throw e; // a different password: it's someone's existing account
      }
      if (await _hasProfile()) {
        await _gateway.signOut();
        rethrow; // already a teacher: log in instead
      }
    }
    try {
      final res = await _api.post<Map<String, dynamic>>('/auth/register', {'name': name.trim()});
      await _save(Lecturer.fromJson(res['lecturer'] as Map<String, dynamic>));
    } catch (_) {
      await _gateway.signOut();
      rethrow;
    }
  }

  /// Refreshes the profile; a 401 logs out via the API client's handler.
  Future<void> refreshMe() async {
    if (!state.isLoggedIn) return;
    try {
      final res = await _api.get<Map<String, dynamic>>('/auth/session');
      final adminJson = res['admin'] as Map<String, dynamic>?;
      final lecturerJson = res['lecturer'] as Map<String, dynamic>?;
      if (adminJson == null && lecturerJson == null) {
        await logout(expired: true);
        return;
      }
      await _saveSession(
        admin: adminJson == null ? null : SystemAdmin.fromJson(adminJson),
        lecturer: lecturerJson == null ? null : Lecturer.fromJson(lecturerJson),
      );
    } on ApiException catch (e) {
      // Offline etc.: keep the cached profile. Signed out elsewhere: log out here too.
      if (e.code == 'PROFILE_REQUIRED' || _gateway.currentUser == null) await logout(expired: true);
    }
  }

  /// Saves a new avatar URL (from a signed upload), or removes the avatar with null.
  Future<void> updateAvatar(String? avatarUrl) async {
    if (!state.isTeacher) return;
    final res = await _api.patch<Map<String, dynamic>>('/auth/me', {'avatarUrl': avatarUrl});
    await _save(Lecturer.fromJson(res['lecturer'] as Map<String, dynamic>));
  }

  Future<void> logout({bool expired = false}) async {
    await _gateway.signOut();
    await ref.read(localStoreProvider).clearLecturer();
    state = AuthState(sessionExpired: expired);
  }

  Future<bool> _hasProfile() async {
    try {
      await _api.get<Map<String, dynamic>>('/auth/me');
      return true;
    } on ApiException catch (e) {
      if (e.code == 'PROFILE_REQUIRED') return false;
      rethrow;
    }
  }

  Future<void> _loadProfile({required String fallbackName}) async {
    final session = await _api.get<Map<String, dynamic>>('/auth/session');
    final adminJson = session['admin'] as Map<String, dynamic>?;
    final lecturerJson = session['lecturer'] as Map<String, dynamic>?;
    if (adminJson != null || lecturerJson != null) {
      await _saveSession(
        admin: adminJson == null ? null : SystemAdmin.fromJson(adminJson),
        lecturer: lecturerJson == null ? null : Lecturer.fromJson(lecturerJson),
      );
      return;
    }
    // A Firebase account without a teacher/admin profile: register as teacher now.
    final res = await _api.post<Map<String, dynamic>>('/auth/register', {'name': fallbackName});
    await _save(Lecturer.fromJson(res['lecturer'] as Map<String, dynamic>));
  }

  static String _nameFromEmail(String email) {
    final local = email.split('@').first.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
    return local.isEmpty ? 'Teacher' : local[0].toUpperCase() + local.substring(1);
  }

  Future<void> _save(Lecturer lecturer) => _saveSession(lecturer: lecturer);

  Future<void> _saveSession({Lecturer? lecturer, SystemAdmin? admin}) async {
    final store = ref.read(localStoreProvider);
    await store.clearLecturer();
    if (lecturer != null) await store.saveLecturer(lecturer.toJson());
    if (admin != null) await store.saveAdmin(admin.toJson());
    state = AuthState(lecturer: lecturer, admin: admin);
  }
}
