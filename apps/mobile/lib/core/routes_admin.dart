import 'package:go_router/go_router.dart';

import '../features/admin/admin_admins_screen.dart';
import '../features/admin/admin_overview_screen.dart';
import '../features/admin/admin_shell.dart';
import '../features/admin/admin_teachers_screen.dart';
import 'page_transitions.dart';

/// System Admin area (requires admin role; see redirect in router.dart).
final adminRoutes = <RouteBase>[
  StatefulShellRoute.indexedStack(
    pageBuilder: (_, s, shell) => appPage(s, AdminShell(shell: shell)),
    branches: [
      StatefulShellBranch(
        routes: [GoRoute(path: '/admin', builder: (_, _) => const AdminOverviewScreen())],
      ),
      StatefulShellBranch(
        routes: [GoRoute(path: '/admin/teachers', builder: (_, _) => const AdminTeachersScreen())],
      ),
      StatefulShellBranch(
        routes: [GoRoute(path: '/admin/admins', builder: (_, _) => const AdminAdminsScreen())],
      ),
    ],
  ),
];

