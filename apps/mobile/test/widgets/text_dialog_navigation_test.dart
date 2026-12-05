import 'package:classpluse/core/page_transitions.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/lecturer/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Same shape as the lecturer area: a tab shell (StatefulShellRoute) whose Home tab opens the
/// "New presentation" dialog, then pushes a full-screen page over the shell, like Quick Start.
GoRouter _router({Future<void> Function()? createDelay}) {
  return GoRouter(
    initialLocation: '/lecturer',
    routes: [
      StatefulShellRoute.indexedStack(
        pageBuilder: (_, s, shell) => appPage(s, Scaffold(body: shell)),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/lecturer',
              builder: (_, _) => Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    key: const ValueKey('quick-start'),
                    onPressed: () async {
                      final title = await showTextInputDialog(context, title: 'New presentation', label: 'Title');
                      if (title == null || !context.mounted) return;
                      await createDelay?.call();
                      if (context.mounted) context.push('/lecturer/presentations/p1');
                    },
                    child: const Text('Quick Start'),
                  ),
                ),
              ),
            ),
          ]),
        ],
      ),
      GoRoute(
        path: '/lecturer/presentations/:id',
        pageBuilder: (_, s) => appPage(s, const Scaffold(body: Text('Builder screen'))),
      ),
    ],
  );
}

Future<void> _quickStart(WidgetTester tester, GoRouter router) async {
  await tester.pumpWidget(MaterialApp.router(theme: buildAppTheme(), routerConfig: router));
  await tester.tap(find.byKey(const ValueKey('quick-start')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('text-input-dialog-field')), 'POP Lecture 5');
  await tester.tap(find.byKey(const ValueKey('text-input-dialog-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Quick Start: closing the title dialog and opening the new presentation does not crash', (tester) async {
    await _quickStart(tester, _router());
    expect(tester.takeException(), isNull);
    expect(find.text('Builder screen'), findsOneWidget);
  });

  testWidgets('Quick Start with a slow server: no crash while the dialog closes', (tester) async {
    await _quickStart(tester, _router(createDelay: () => Future<void>.delayed(const Duration(milliseconds: 50))));
    expect(tester.takeException(), isNull);
    expect(find.text('Builder screen'), findsOneWidget);
  });
}
