import 'package:go_router/go_router.dart';

import '../features/lecturer/builder_screen.dart';
import '../features/lecturer/history_screen.dart';
import '../features/lecturer/home_screen.dart';
import '../features/lecturer/insights_screen.dart';
import '../features/lecturer/lecturer_shell.dart';
import '../features/lecturer/live_session_screen.dart';
import '../features/lecturer/profile_screen.dart';
import '../features/lecturer/slide_editor_screen.dart';
import '../features/lecturer/summary_screen.dart';
import 'models.dart';
import 'page_transitions.dart';

/// Lecturer area (requires login; see the redirect in router.dart).
final lecturerRoutes = <RouteBase>[
  // Branches: Home (0), Insights (1), History (2), Profile (3). The Add tab opens an action sheet.
  StatefulShellRoute.indexedStack(
    pageBuilder: (_, s, shell) => appPage(s, LecturerShell(shell: shell)),
    branches: [
      StatefulShellBranch(
        routes: [GoRoute(path: '/lecturer', builder: (_, _) => const LecturerHomeScreen())],
      ),
      StatefulShellBranch(
        routes: [GoRoute(path: '/lecturer/insights', builder: (_, _) => const InsightsScreen())],
      ),
      StatefulShellBranch(
        routes: [GoRoute(path: '/lecturer/history', builder: (_, _) => const LecturerHistoryScreen())],
      ),
      StatefulShellBranch(
        routes: [GoRoute(path: '/lecturer/profile', builder: (_, _) => const ProfileScreen())],
      ),
    ],
  ),
  GoRoute(
    path: '/lecturer/presentations/:id',
    pageBuilder: (_, s) => appPage(s, BuilderScreen(presentationId: s.pathParameters['id']!)),
  ),
  GoRoute(
    path: '/lecturer/presentations/:id/slides/new',
    pageBuilder: (_, s) => appPage(
      s,
      SlideEditorScreen(
        presentationId: s.pathParameters['id']!,
        initialType: SlideType.parse(s.uri.queryParameters['type']),
        autoPickImage: s.uri.queryParameters['pickImage'] == '1',
      ),
    ),
  ),
  GoRoute(
    path: '/lecturer/presentations/:id/slides/:slideId',
    pageBuilder: (_, s) => appPage(
      s,
      SlideEditorScreen(
        presentationId: s.pathParameters['id']!,
        slideId: s.pathParameters['slideId'],
        autoPickImage: s.uri.queryParameters['pickImage'] == '1',
      ),
    ),
  ),
  GoRoute(
    path: '/lecturer/sessions/:id',
    pageBuilder: (_, s) => appPage(s, LiveSessionScreen(sessionId: s.pathParameters['id']!)),
  ),
  GoRoute(
    path: '/lecturer/sessions/:id/summary',
    pageBuilder: (_, s) => appPage(s, SummaryScreen(sessionId: s.pathParameters['id']!)),
  ),
  GoRoute(
    path: '/lecturer/sessions/:id/summary/:index',
    pageBuilder: (_, s) => appPage(
      s,
      QuestionDetailScreen(sessionId: s.pathParameters['id']!, index: int.tryParse(s.pathParameters['index']!) ?? 0),
    ),
  ),
];
