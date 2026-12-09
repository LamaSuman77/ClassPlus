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

class StudentUser {
  const StudentUser({required this.id, required this.name, required this.email});

  final String id;
  final String name;
  final String email;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  factory StudentUser.fromJson(Map<String, dynamic> j) => StudentUser(
        id: j['id'] as String,
        name: j['name'] as String,
        email: j['email'] as String,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email};
}

class AuthState {
  const AuthState({this.lecturer, this.admin, this.student, this.sessionExpired = false});

  /// The teacher profile from our server (teachers/{uid}); null when signed out or non-teacher.
  final Lecturer? lecturer;

  /// The system admin profile (admins/{uid}); null for non-admins or when signed out.
  final SystemAdmin? admin;

  /// Optional student profile (students/{uid}); null when signed out or non-student.
  final StudentUser? student;

  /// True right after an automatic logout caused by a 401 (shown on the login screen).
  final bool sessionExpired;

  bool get isLoggedIn => lecturer != null || admin != null || student != null;
  bool get isAdmin => admin != null;
  bool get isTeacher => lecturer != null;
  bool get isStudent => student != null;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Sign-in with Firebase Auth, then the teacher, admin, or student profile from our server.
class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    // Firebase keeps the sign-in between launches; the profile is cached so the app opens offline.
    final user = _gateway.currentUser;
    if (user == null) return const AuthState();
    final store = ref.read(localStoreProvider);
    SystemAdmin? admin;
    Lecturer? lecturer;
    StudentUser? student;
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
    final rawStudent = store.studentProfile;
    if (rawStudent != null) {
      try {
        final parsed = StudentUser.fromJson(rawStudent);
        if (parsed.id == user.uid) student = parsed;
      } catch (_) {}
    }
    if (admin != null || lecturer != null || student != null) {
      return AuthState(lecturer: lecturer, admin: admin, student: student);
    }
    return const AuthState();
  }

  AuthGateway get _gateway => ref.read(authGatewayProvider);
  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> login({required String email, required String password, bool asStudent = false}) =>
      _completeSignIn(() => _gateway.signIn(email: email, password: password), fallbackEmail: email, asStudent: asStudent);

  /// Signs in (or creates an account) with Google, then loads or registers the profile.
  Future<void> loginWithGoogle({bool asStudent = false}) => _completeSignIn(_gateway.signInWithGoogle, asStudent: asStudent);

  Future<void> _completeSignIn(
    Future<AuthUser> Function() authenticate, {
    String? fallbackEmail,
    bool asStudent = false,
  }) async {
    final user = await authenticate();
    try {
      final rawName = user.displayName?.trim();
      final fallbackName = (rawName != null && rawName.isNotEmpty)
          ? (rawName.length > 100 ? rawName.substring(0, 100) : rawName)
          : _nameFromEmail(user.email ?? fallbackEmail ?? '', defaultName: asStudent ? 'Student' : 'Teacher');
      await _loadProfile(fallbackName: fallbackName, asStudent: asStudent);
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

  /// Creates the Firebase account, then the student profile for saving class history & favorites.
  Future<void> registerStudent({required String name, required String email, required String password}) async {
    try {
      await _gateway.signUp(email: email, password: password);
    } on ApiException catch (e) {
      if (e.code != 'CONFLICT') rethrow;
      try {
        await _gateway.signIn(email: email, password: password);
      } on ApiException {
        throw e;
      }
    }
    try {
      final res = await _api.post<Map<String, dynamic>>('/auth/student/register', {'name': name.trim()});
      await _saveSession(student: StudentUser.fromJson(res['student'] as Map<String, dynamic>));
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
      final studentJson = res['student'] as Map<String, dynamic>?;
      if (adminJson == null && lecturerJson == null && studentJson == null) {
        await logout(expired: true);
        return;
      }
      await _saveSession(
        admin: adminJson == null ? null : SystemAdmin.fromJson(adminJson),
        lecturer: lecturerJson == null ? null : Lecturer.fromJson(lecturerJson),
        student: studentJson == null ? null : StudentUser.fromJson(studentJson),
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

  /// Updates the teacher's full name on the server and caches it locally.
  Future<void> updateName(String name) async {
    if (!state.isTeacher) return;
    final res = await _api.patch<Map<String, dynamic>>('/auth/me', {'name': name.trim()});
    await _save(Lecturer.fromJson(res['lecturer'] as Map<String, dynamic>));
  }

  bool get canChangePassword => _gateway.hasPasswordProvider;

  Future<void> changePassword({required String currentPassword, required String newPassword}) =>
      _gateway.changePassword(currentPassword: currentPassword, newPassword: newPassword);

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

  Future<void> _loadProfile({required String fallbackName, bool asStudent = false}) async {
    final session = await _api.get<Map<String, dynamic>>('/auth/session');
    final adminJson = session['admin'] as Map<String, dynamic>?;
    final lecturerJson = session['lecturer'] as Map<String, dynamic>?;
    final studentJson = session['student'] as Map<String, dynamic>?;
    if (adminJson != null || lecturerJson != null || studentJson != null) {
      // If a user signs in via Student Login and has no student profile yet, create one.
      if (asStudent && studentJson == null && adminJson == null && lecturerJson == null) {
        final res = await _api.post<Map<String, dynamic>>('/auth/student/register', {'name': fallbackName});
        await _saveSession(student: StudentUser.fromJson(res['student'] as Map<String, dynamic>));
        return;
      }
      await _saveSession(
        admin: adminJson == null ? null : SystemAdmin.fromJson(adminJson),
        lecturer: lecturerJson == null ? null : Lecturer.fromJson(lecturerJson),
        student: studentJson == null ? null : StudentUser.fromJson(studentJson),
      );
      return;
    }
    if (asStudent) {
      final res = await _api.post<Map<String, dynamic>>('/auth/student/register', {'name': fallbackName});
      await _saveSession(student: StudentUser.fromJson(res['student'] as Map<String, dynamic>));
      return;
    }
    // A Firebase account without a teacher/admin profile: register as teacher now.
    final res = await _api.post<Map<String, dynamic>>('/auth/register', {'name': fallbackName});
    await _save(Lecturer.fromJson(res['lecturer'] as Map<String, dynamic>));
  }

  static String _nameFromEmail(String email, {String defaultName = 'Teacher'}) {
    final local = email.split('@').first.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
    return local.isEmpty ? defaultName : local[0].toUpperCase() + local.substring(1);
  }

  Future<void> _save(Lecturer lecturer) => _saveSession(lecturer: lecturer);

  Future<void> _saveSession({Lecturer? lecturer, SystemAdmin? admin, StudentUser? student}) async {
    final store = ref.read(localStoreProvider);
    await store.clearLecturer();
    if (lecturer != null) await store.saveLecturer(lecturer.toJson());
    if (admin != null) await store.saveAdmin(admin.toJson());
    if (student != null) await store.saveStudent(student.toJson());
    state = AuthState(lecturer: lecturer, admin: admin, student: student);
  }
}
