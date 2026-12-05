import 'package:classpluse/core/models.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/lecturer/insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Insights insights) => ProviderScope(
      overrides: [insightsProvider.overrideWith((ref) async => insights)],
      child: MaterialApp(theme: buildAppTheme(), home: const InsightsScreen()),
    );

void main() {
  testWidgets('shows totals and recent sessions', (tester) async {
    await tester.pumpWidget(_wrap(Insights.fromJson({
      'sessions': 14,
      'participants': 312,
      'responses': 1284,
      'avgResponsesPerSession': 91,
      'recent': [
        {
          'sessionId': 's1',
          'presentationTitle': 'POP · Lecture 4',
          'status': 'ENDED',
          'startedAt': DateTime.now().toIso8601String(),
          'endedAt': null,
          'participants': 24,
          'responses': 96,
        },
      ],
    })));
    await tester.pumpAndSettle();

    expect(find.text('14'), findsOneWidget);
    expect(find.text('312'), findsOneWidget);
    expect(find.text('1284'), findsOneWidget);
    expect(find.text('91'), findsOneWidget);
    expect(find.text('POP · Lecture 4'), findsOneWidget);
    expect(find.textContaining('24 joined · 96 responses'), findsOneWidget);
    expect(find.text('No sessions yet'), findsNothing);
  });

  testWidgets('empty state when there are no sessions', (tester) async {
    await tester.pumpWidget(_wrap(const Insights(
      sessions: 0,
      participants: 0,
      responses: 0,
      avgResponsesPerSession: 0,
      recent: [],
    )));
    await tester.pumpAndSettle();

    expect(find.text('No sessions yet'), findsOneWidget);
    expect(find.text('Sessions'), findsOneWidget);
  });
}
