import 'package:dio/dio.dart';

import '../api/api_client.dart';
import 'auth_gateway.dart';

/// Firebase Auth over its REST API, in pure Dart (no plugin). Used by tests against the Auth
/// emulator (`emulatorHost: 'localhost:9099'`); the session lives in memory only.
class RestAuthGateway implements AuthGateway {
  RestAuthGateway({required this.apiKey, this.emulatorHost, Dio? dio}) : _dio = dio ?? Dio();

  final String apiKey;
  final String? emulatorHost;
  final Dio _dio;

  AuthUser? _user;
  String? _idToken;
  String? _refreshToken;
  DateTime _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);

  String _url(String host, String path) =>
      emulatorHost == null ? 'https://$host/$path?key=$apiKey' : 'http://$emulatorHost/$host/$path?key=$apiKey';

  @override
  AuthUser? get currentUser => _user;

  @override
  Future<AuthUser> signIn({required String email, required String password}) =>
      _account('accounts:signInWithPassword', email, password);

  @override
  Future<AuthUser> signUp({required String email, required String password}) =>
      _account('accounts:signUp', email, password);

  @override
  Future<AuthUser> signInWithGoogle() =>
      throw ApiException('AUTH_FAILED', 'Google sign-in is only supported with FirebaseAuthGateway.');

  @override
  bool get hasPasswordProvider => _user != null;

  @override
  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    if (_idToken == null) throw ApiException('AUTH_FAILED', 'Sign in again to change your password.');
    await _post(_url('identitytoolkit.googleapis.com', 'v1/accounts:update'), {
      'idToken': _idToken,
      'password': newPassword,
      'returnSecureToken': true,
    });
  }

  Future<AuthUser> _account(String op, String email, String password) async {
    final data = await _post(
      _url('identitytoolkit.googleapis.com', 'v1/$op'),
      {'email': email.trim(), 'password': password, 'returnSecureToken': true},
    );
    _idToken = data['idToken'] as String;
    _refreshToken = data['refreshToken'] as String;
    _expiresAt = DateTime.now().add(Duration(seconds: int.parse('${data['expiresIn']}')));
    return _user = AuthUser(uid: data['localId'] as String, email: data['email'] as String?);
  }

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    if (_user == null) return null;
    final soon = DateTime.now().add(const Duration(minutes: 5));
    if (!forceRefresh && _idToken != null && _expiresAt.isAfter(soon)) return _idToken;
    final data = await _post(
      _url('securetoken.googleapis.com', 'v1/token'),
      {'grant_type': 'refresh_token', 'refresh_token': _refreshToken},
    );
    _idToken = data['id_token'] as String;
    _refreshToken = data['refresh_token'] as String;
    _expiresAt = DateTime.now().add(Duration(seconds: int.parse('${data['expires_in']}')));
    return _idToken;
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _idToken = _refreshToken = null;
  }

  Future<Map<String, dynamic>> _post(String url, Map<String, dynamic> body) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(url, data: body);
      return res.data!;
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map && data['error'] is Map) {
        final message = '${(data['error'] as Map)['message']}';
        throw authError(message.split(' ').first, message);
      }
      throw ApiException('NETWORK', "Can't reach the sign-in service. Check your internet connection.");
    }
  }
}
