import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../features/student/ended_screen.dart';
import '../features/student/join_screen.dart';
import '../features/student/scan_screen.dart';
import '../features/student/student_history_detail_screen.dart';
import '../features/student/student_home_screen.dart';
import '../features/student/student_login_screen.dart';
import '../features/student/student_session_screen.dart';
import '../features/student/student_signup_screen.dart';
import 'page_transitions.dart';

/// Student area (anonymous join + optional student login/history/favorites).
final studentRoutes = <RouteBase>[
  GoRoute(
    path: '/join',
    pageBuilder: (_, s) => appPage(s, JoinScreen(key: ValueKey(s.uri.toString()), initialCode: s.uri.queryParameters['code'])),
  ),
  GoRoute(path: '/join/scan', pageBuilder: (_, s) => appPage(s, const ScanScreen())),
  GoRoute(path: '/student/login', pageBuilder: (_, s) => appPage(s, const StudentLoginScreen())),
  GoRoute(path: '/student/signup', pageBuilder: (_, s) => appPage(s, const StudentSignupScreen())),
  GoRoute(path: '/student/home', pageBuilder: (_, s) => appPage(s, const StudentHomeScreen())),
  GoRoute(
    path: '/student/history/:sessionId',
    pageBuilder: (_, s) => appPage(s, StudentHistoryDetailScreen(sessionId: s.pathParameters['sessionId']!)),
  ),
  GoRoute(path: '/student/session', pageBuilder: (_, s) => appPage(s, const StudentSessionScreen())),
  GoRoute(path: '/student/ended', pageBuilder: (_, s) => appPage(s, const SessionEndedScreen())),
];
