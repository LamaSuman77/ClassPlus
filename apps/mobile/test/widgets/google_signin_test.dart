import 'package:classpluse/core/api/api_client.dart';
import 'package:classpluse/core/auth/auth_gateway.dart';
import 'package:classpluse/core/providers.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/auth/login_screen.dart';
import 'package:classpluse/features/auth/signup_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_auth_gateway.dart';

class _GoogleTestGateway extends FakeAuthGateway {
  _GoogleTestGateway({this.cancel = false});
  final bool cancel;
  int googleCalls = 0;

  @override
  Future<AuthUser> signInWithGoogle() async {
    googleCalls++;
    if (cancel) throw ApiException('AUTH_CANCELED', 'Google sign-in was canceled.');
    return super.signInWithGoogle();
  }
}

class _StubAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.endsWith('/auth/session')) {
      return ResponseBody.fromString(
        '{"role":"teacher","admin":null,"lecturer":{"id":"fake-google-uid","name":"Google Teacher","email":"google@classpluse.app","avatarUrl":null}}',
        200,
        headers: {'content-type': ['application/json']},
      );
    }
    if (options.path.endsWith('/auth/me')) {
      return ResponseBody.fromString(
        '{"lecturer":{"id":"fake-google-uid","name":"Google Teacher","email":"google@classpluse.app","avatarUrl":null}}',
        200,
        headers: {'content-type': ['application/json']},
      );
    }
    return ResponseBody.fromString('[]', 200, headers: {'content-type': ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

Future<Widget> _buildApp({required Widget screen, required AuthGateway gateway}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost:4000/api/v1'))..httpClientAdapter = _StubAdapter();
  final api = ApiClient(token: gateway.idToken, dio: dio);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => screen),
      GoRoute(path: '/lecturer', builder: (_, _) => const Scaffold(body: Text('Lecturer Dashboard'))),
    ],
  );
  return ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      authGatewayProvider.overrideWithValue(gateway),
      apiClientProvider.overrideWithValue(api),
    ],
    child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
  );
}

void main() {
  testWidgets('Signup screen signs up with Google and navigates to lecturer dashboard', (tester) async {
    final gateway = _GoogleTestGateway();
    await tester.pumpWidget(await _buildApp(screen: const SignupScreen(), gateway: gateway));
    final googleBtn = find.byKey(const ValueKey('signup-google'));
    await tester.scrollUntilVisible(googleBtn, 150, scrollable: find.byType(Scrollable).first);
    await tester.tap(googleBtn);
    await tester.pumpAndSettle();

    expect(gateway.googleCalls, 1);
    expect(find.text('Lecturer Dashboard'), findsOneWidget);
  });

  testWidgets('Login screen ignores canceled Google sign-in without an error banner', (tester) async {
    final gateway = _GoogleTestGateway(cancel: true);
    await tester.pumpWidget(await _buildApp(screen: const LoginScreen(), gateway: gateway));
    await tester.tap(find.byKey(const ValueKey('login-google')));
    await tester.pumpAndSettle();

    expect(gateway.googleCalls, 1);
    expect(find.text('Lecturer Dashboard'), findsNothing);
    expect(find.text("Couldn't log in"), findsNothing);
  });
}

