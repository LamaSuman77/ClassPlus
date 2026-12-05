import 'package:classpluse/core/auth/auth_gateway.dart';
import 'package:classpluse/core/providers.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/admin/admin_admins_screen.dart';
import 'package:classpluse/features/admin/admin_overview_screen.dart';
import 'package:classpluse/features/admin/admin_repository.dart';
import 'package:classpluse/features/auth/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_auth_gateway.dart';

class _TestAuthController extends AuthController {
  _TestAuthController(this._admin);
  final SystemAdmin _admin;

  @override
  AuthState build() => AuthState(admin: _admin);
}

Future<Widget> _wrap({
  required SystemAdmin admin,
  required Widget child,
  List<AdminAccountItem> admins = const [],
  AdminOverview? overview,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      authGatewayProvider.overrideWithValue(FakeAuthGateway(user: AuthUser(uid: admin.id, email: admin.email))),
      authControllerProvider.overrideWith(() => _TestAuthController(admin)),
      adminAdminsProvider.overrideWith((_) async => admins),
      if (overview != null) adminOverviewProvider.overrideWith((_) async => overview),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: child),
  );
}

void main() {
  const mainAdmin = SystemAdmin(id: 'a1', name: 'Main Admin', email: 'admin@classpluse.app', isMainAdmin: true);
  const subAdmin = SystemAdmin(id: 'a2', name: 'Sub Admin', email: 'sub@classpluse.app', isMainAdmin: false);
  final adminsList = [
    const AdminAccountItem(id: 'a1', name: 'Main Admin', email: 'admin@classpluse.app', isMainAdmin: true),
    const AdminAccountItem(id: 'a2', name: 'Sub Admin', email: 'sub@classpluse.app', isMainAdmin: false),
  ];

  testWidgets('Main admin sees Add admin button on AdminAdminsScreen', (tester) async {
    await tester.pumpWidget(await _wrap(admin: mainAdmin, child: const AdminAdminsScreen(), admins: adminsList));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('admin-add-admin')), findsOneWidget);
    expect(find.text('Main admin permission required'), findsNothing);
  });

  testWidgets('Regular admin cannot add admins and sees permission notice', (tester) async {
    await tester.pumpWidget(await _wrap(admin: subAdmin, child: const AdminAdminsScreen(), admins: adminsList));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('admin-add-admin')), findsNothing);
    expect(find.text('Main admin permission required'), findsOneWidget);
  });

  testWidgets('AdminOverviewScreen shows running sessions, students, and teacher login counts', (tester) async {
    const overview = AdminOverview(
      runningSessionsCount: 1,
      waitingSessionsCount: 0,
      liveSessionsCount: 1,
      totalSessionsCount: 5,
      activeStudentsCount: 24,
      totalStudentsCount: 60,
      teachersCount: 4,
      authUsersCount: 6,
      disabledAuthUsersCount: 0,
      presentationsCount: 9,
      adminsCount: 2,
      runningSessions: [
        RunningSessionInfo(
          id: 's1',
          code: '482913',
          presentationTitle: 'POP Lecture 4: Loops',
          status: 'LIVE',
          lecturerName: 'Demo Lecturer',
          lecturerEmail: 'demo@classpluse.app',
          participantsCount: 24,
          totalSlides: 2,
          currentSlideIndex: 0,
        ),
      ],
    );
    await tester.pumpWidget(await _wrap(admin: mainAdmin, child: const AdminOverviewScreen(), overview: overview));
    await tester.pumpAndSettle();

    expect(find.text('System Admin'), findsOneWidget);
    expect(find.text('POP Lecture 4: Loops'), findsOneWidget);
    expect(find.text('24 students'), findsOneWidget);
    expect(find.text('Force end session'), findsOneWidget);
  });
}

