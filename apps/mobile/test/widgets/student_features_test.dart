import 'dart:convert';

import 'package:classpluse/core/api/api_client.dart';
import 'package:classpluse/core/auth/auth_gateway.dart';
import 'package:classpluse/core/models.dart';
import 'package:classpluse/core/providers.dart';
import 'package:classpluse/core/theme/app_theme.dart';
import 'package:classpluse/features/auth/auth_controller.dart';
import 'package:classpluse/features/student/ended_screen.dart';
import 'package:classpluse/features/student/student_home_screen.dart';
import 'package:classpluse/features/student/student_repository.dart';
import 'package:classpluse/features/welcome/welcome_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_auth_gateway.dart';

class _ReviewStubAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.contains('/review')) {
      return ResponseBody.fromString(
        jsonEncode({
          'sessionId': 's1',
          'presentationTitle': 'POP Lecture 4: Loops',
          'code': '482913',
          'status': 'ENDED',
          'score': {'correct': 1, 'totalQuiz': 2, 'answered': 2, 'totalSlides': 2},
          'questions': [
            {
              'slideId': 'sl1',
              'order': 0,
              'type': 'QUIZ',
              'question': 'Which loop always runs at least once?',
              'imageUrl': null,
              'options': [
                {'id': 'o1', 'label': 'for', 'isCorrect': false},
                {'id': 'o2', 'label': 'do-while', 'isCorrect': true},
              ],
              'selectedOptionId': 'o2',
              'correctOptionId': 'o2',
              'isCorrect': true,
            },
            {
              'slideId': 'sl2',
              'order': 1,
              'type': 'QUIZ',
              'question': 'Which keyword exits a loop early?',
              'imageUrl': null,
              'options': [
                {'id': 'o3', 'label': 'continue', 'isCorrect': false},
                {'id': 'o4', 'label': 'break', 'isCorrect': true},
              ],
              'selectedOptionId': 'o3',
              'correctOptionId': 'o4',
              'isCorrect': false,
            },
          ],
        }),
        200,
        headers: {'content-type': ['application/json']},
      );
    }
    return ResponseBody.fromString('{"favorites":[]}', 200, headers: {'content-type': ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

class _StudentAuthController extends AuthController {
  _StudentAuthController(this._student);
  final StudentUser _student;

  @override
  AuthState build() => AuthState(student: _student);
}

void main() {
  testWidgets('WelcomeScreen shows Student Login and Student Register buttons', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway()),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const WelcomeScreen()),
    ));

    expect(find.byKey(const ValueKey('welcome-join')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-student-login')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-student-signup')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-teacher')), findsOneWidget);
  });

  testWidgets('SessionEndedScreen shows right and wrong answers for joined student', (tester) async {
    SharedPreferences.setMockInitialValues({
      'student.lastEndedSession': jsonEncode({'participantToken': 'pt-123', 'sessionId': 's1', 'code': '482913'}),
    });
    final prefs = await SharedPreferences.getInstance();
    final gateway = FakeAuthGateway();
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:4000/api/v1'))..httpClientAdapter = _ReviewStubAdapter();
    final api = ApiClient(token: gateway.idToken, dio: dio);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(gateway),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const SessionEndedScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('thanks')), findsOneWidget);
    expect(find.text('1/2 right'), findsOneWidget);
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('Wrong'), findsOneWidget);
    expect(find.text('Your answer · Correct'), findsOneWidget);
    expect(find.text('Your answer'), findsOneWidget);
  });

  testWidgets('StudentHomeScreen shows recorded classes and favorite questions tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const student = StudentUser(id: 'st1', name: 'Aarav Gurung', email: 'aarav@example.com');

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(user: const AuthUser(uid: 'st1', email: 'aarav@example.com'))),
        authControllerProvider.overrideWith(() => _StudentAuthController(student)),
        studentHistoryProvider.overrideWith((_) async => [
              const StudentHistoryItem(
                sessionId: 's1',
                presentationTitle: 'Midterm Quiz',
                code: '482913',
                status: SessionStatus.ended,
                score: SessionReviewScore(correct: 2, totalQuiz: 3, answered: 3, totalSlides: 3),
              ),
            ]),
        studentFavoritesProvider.overrideWith((_) async => [
              const FavoriteQuestionItem(
                slideId: 'sl1',
                sessionId: 's1',
                presentationTitle: 'Midterm Quiz',
                question: 'Which loop always runs at least once?',
                type: SlideType.quiz,
                options: [
                  ReviewOption(id: 'o1', label: 'for', isCorrect: false),
                  ReviewOption(id: 'o2', label: 'do-while', isCorrect: true),
                ],
                selectedOptionId: 'o2',
                correctOptionId: 'o2',
                isCorrect: true,
                answerAvailable: true,
              ),
            ]),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const StudentHomeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Hi, Aarav'), findsOneWidget);
    expect(find.text('Midterm Quiz'), findsOneWidget);
    expect(find.text('2/3 right'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('student-tab-favorites')));
    await tester.pumpAndSettle();

    expect(find.text('Which loop always runs at least once?'), findsOneWidget);
    expect(find.text('Your answer · Correct'), findsOneWidget);
  });
}
