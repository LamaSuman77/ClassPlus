import 'package:go_router/go_router.dart';

import '../features/lecturer/builder_screen.dart';
import '../features/lecturer/home_screen.dart';
import '../features/lecturer/live_session_screen.dart';
import '../features/lecturer/slide_editor_screen.dart';
import '../features/lecturer/summary_screen.dart';
import 'models.dart';
import 'page_transitions.dart';

/// Lecturer area (requires login; see the redirect in router.dart).
final lecturerRoutes = <RouteBase>[
  GoRoute(path: '/lecturer', pageBuilder: (_, s) => appPage(s, const LecturerHomeScreen())),
  GoRoute(
    path: '/lecturer/presentations/:id',
    pageBuilder: (_, s) => appPage(s, BuilderScreen(presentationId: s.pathParameters['id']!)),
  ),
  GoRoute(
    path: '/lecturer/presentations/:id/slides/new',
    pageBuilder: (_, s) => appPage(s, SlideEditorScreen(
      presentationId: s.pathParameters['id']!,
      initialType: SlideType.parse(s.uri.queryParameters['type']),
    )),
  ),
  GoRoute(
    path: '/lecturer/presentations/:id/slides/:slideId',
    pageBuilder: (_, s) => appPage(s, SlideEditorScreen(presentationId: s.pathParameters['id']!, slideId: s.pathParameters['slideId'])),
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
    pageBuilder: (_, s) => appPage(s, QuestionDetailScreen(
      sessionId: s.pathParameters['id']!,
      index: int.tryParse(s.pathParameters['index']!) ?? 0,
    )),
  ),
];
