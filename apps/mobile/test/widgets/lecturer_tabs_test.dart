import 'package:classpluse/core/api/api_client.dart';
import 'package:classpluse/core/auth/auth_gateway.dart';
import 'package:classpluse/core/models.dart';
import 'package:classpluse/core/providers.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/auth/auth_controller.dart';
import 'package:classpluse/features/auth/signup_screen.dart';
import 'package:classpluse/features/lecturer/history_screen.dart';
import 'package:classpluse/features/lecturer/home_screen.dart';
import 'package:classpluse/features/lecturer/insights_screen.dart';
import 'package:classpluse/features/lecturer/lecturer_repository.dart';
import 'package:classpluse/features/lecturer/lecturer_shell.dart';
import 'package:classpluse/features/lecturer/presentations_controller.dart';
import 'package:classpluse/features/lecturer/profile_screen.dart';
import 'package:classpluse/features/student/student_signup_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_auth_gateway.dart';

class _FakeLecturerRepository extends LecturerRepository {
  _FakeLecturerRepository() : super(ApiClient(token: () async => 't', dio: Dio()));

  @override
  Future<Presentation> getPresentation(String id) async => const Presentation(
        id: 'p1',
        title: 'POP Lecture 4: Loops',
        slides: [
          Slide(id: 's1', order: 0, type: SlideType.poll, question: 'Existing poll', options: []),
        ],
      );
}

class _TeacherAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(
        lecturer: Lecturer(id: 't1', name: 'Demo Teacher', email: 'demo@classpluse.app'),
      );
}

class _FakePresentationsController extends PresentationsController {
  @override
  Future<List<PresentationSummary>> build() async => const [
        PresentationSummary(id: 'p1', title: 'POP Lecture 4: Loops', slideCount: 2),
      ];
}

void main() {
  final sampleInsights = Insights(
    sessions: 5,
    participants: 60,
    responses: 120,
    avgResponsesPerSession: 24,
    weekly: const InsightsWindow(sessions: 2, participants: 20, responses: 45),
    monthly: const InsightsWindow(sessions: 5, participants: 60, responses: 120),
    recent: [
      SessionActivity(
        sessionId: 's1',
        presentationTitle: 'POP Lecture 4: Loops',
        status: SessionStatus.ended,
        participants: 24,
        responses: 48,
        startedAt: DateTime.now(),
      ),
    ],
  );

  testWidgets('Teacher Home switches between Weekly and Monthly Overview', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(user: const AuthUser(uid: 't1'))),
        authControllerProvider.overrideWith(_TeacherAuthController.new),
        presentationsProvider.overrideWith(_FakePresentationsController.new),
        insightsProvider.overrideWith((_) async => sampleInsights),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const LecturerHomeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Weekly Overview'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('overview-monthly')));
    await tester.pumpAndSettle();

    expect(find.text('Monthly Overview'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
  });

  testWidgets('Teacher History screen displays previous sessions and counts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(user: const AuthUser(uid: 't1'))),
        insightsProvider.overrideWith((_) async => sampleInsights),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const LecturerHistoryScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.text('POP Lecture 4: Loops'), findsOneWidget);
    expect(find.textContaining('24 participants · 48 responses'), findsOneWidget);
  });

  testWidgets('Profile screen shows Edit profile and Change password rows', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(user: const AuthUser(uid: 't1'))),
        authControllerProvider.overrideWith(_TeacherAuthController.new),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const ProfileScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-change-password')), findsOneWidget);
  });

  testWidgets('Registration screens place Continue with Google below Sign up button', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final (screen, submitKey, googleKey) in [
      (const SignupScreen(), const ValueKey('signup-submit'), const ValueKey('signup-google')),
      (const StudentSignupScreen(), const ValueKey('student-signup-submit'), const ValueKey('student-signup-google')),
    ]) {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          authGatewayProvider.overrideWithValue(FakeAuthGateway()),
        ],
        child: MaterialApp(theme: buildAppTheme(), home: screen),
      ));
      await tester.pumpAndSettle();

      final submitY = tester.getTopLeft(find.byKey(submitKey)).dy;
      final googleY = tester.getTopLeft(find.byKey(googleKey)).dy;
      expect(googleY, greaterThan(submitY));
    }
  });

  testWidgets('Teacher Add button is enlarged, themed, and merges add slides & images', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String? pushedRoute;
    final router = GoRouter(
      initialLocation: '/lecturer',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => LecturerShell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/lecturer', builder: (_, _) => const Scaffold(body: Text('HomeTab')))]),
            StatefulShellBranch(routes: [GoRoute(path: '/lecturer/insights', builder: (_, _) => const Scaffold())]),
            StatefulShellBranch(routes: [GoRoute(path: '/lecturer/history', builder: (_, _) => const Scaffold())]),
            StatefulShellBranch(routes: [GoRoute(path: '/lecturer/profile', builder: (_, _) => const Scaffold())]),
          ],
        ),
        GoRoute(
          path: '/lecturer/presentations/:id/slides/new',
          builder: (_, s) {
            pushedRoute = s.uri.toString();
            return const Scaffold(body: Text('NewSlideEditor'));
          },
        ),
      ],
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(user: const AuthUser(uid: 't1'))),
        authControllerProvider.overrideWith(_TeacherAuthController.new),
        presentationsProvider.overrideWith(_FakePresentationsController.new),
        lecturerRepositoryProvider.overrideWithValue(_FakeLecturerRepository()),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ));
    await tester.pumpAndSettle();

    final addSize = tester.getSize(find.byKey(const ValueKey('tab-add')));
    expect(addSize.height, greaterThanOrEqualTo(64));

    await tester.tap(find.byKey(const ValueKey('tab-add')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('add-create-presentation')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-slides-images')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-upload-images')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('add-slides-images')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('add-new-poll-slide')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-new-quiz-slide')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-new-image-slide')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-existing-slide-s1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-new-poll-slide')));
    await tester.pumpAndSettle();

    expect(pushedRoute, '/lecturer/presentations/p1/slides/new?type=POLL');
    expect(find.text('NewSlideEditor'), findsOneWidget);
  });
}
