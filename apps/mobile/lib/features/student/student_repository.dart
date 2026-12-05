import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/storage/local_store.dart';

final studentRepositoryProvider = Provider<StudentRepository>(
  (ref) => StudentRepository(ref.watch(apiClientProvider), ref.watch(localStoreProvider)),
);

final studentHistoryProvider = FutureProvider.autoDispose<List<StudentHistoryItem>>(
  (ref) => ref.watch(studentRepositoryProvider).history(),
);

final studentFavoritesProvider = FutureProvider.autoDispose<List<FavoriteQuestionItem>>(
  (ref) => ref.watch(studentRepositoryProvider).favorites(),
);

/// Extracts a 6-digit code from a scanned QR value: `classpluse://join/482913` or `482913`.
String? parseSessionCode(String raw) {
  final v = raw.trim();
  final link = RegExp(r'^classpluse://join/(\d{6})/?$', caseSensitive: false).firstMatch(v);
  if (link != null) return link.group(1);
  final plain = RegExp(r'^\d{6}$').firstMatch(v.replaceAll(' ', ''));
  return plain?.group(0);
}

class ReviewOption {
  const ReviewOption({required this.id, required this.label, this.isCorrect = false});
  final String id;
  final String label;
  final bool isCorrect;

  factory ReviewOption.fromJson(Map<String, dynamic> j) => ReviewOption(
        id: j['id'] as String,
        label: j['label'] as String,
        isCorrect: j['isCorrect'] == true,
      );
}

class SessionReviewScore {
  const SessionReviewScore({
    required this.correct,
    required this.totalQuiz,
    required this.answered,
    required this.totalSlides,
  });

  final int correct;
  final int totalQuiz;
  final int answered;
  final int totalSlides;

  factory SessionReviewScore.fromJson(Map<String, dynamic> j) => SessionReviewScore(
        correct: (j['correct'] as num?)?.toInt() ?? 0,
        totalQuiz: (j['totalQuiz'] as num?)?.toInt() ?? 0,
        answered: (j['answered'] as num?)?.toInt() ?? 0,
        totalSlides: (j['totalSlides'] as num?)?.toInt() ?? 0,
      );
}

class ReviewQuestion {
  const ReviewQuestion({
    required this.slideId,
    required this.order,
    required this.type,
    required this.question,
    this.imageUrl,
    required this.options,
    this.selectedOptionId,
    this.correctOptionId,
    this.isCorrect,
  });

  final String slideId;
  final int order;
  final SlideType type;
  final String question;
  final String? imageUrl;
  final List<ReviewOption> options;
  final String? selectedOptionId;
  final String? correctOptionId;
  final bool? isCorrect;

  factory ReviewQuestion.fromJson(Map<String, dynamic> j) => ReviewQuestion(
        slideId: j['slideId'] as String,
        order: (j['order'] as num?)?.toInt() ?? 0,
        type: SlideType.parse(j['type'] as String),
        question: j['question'] as String,
        imageUrl: j['imageUrl'] as String?,
        options: (j['options'] as List<dynamic>).map((e) => ReviewOption.fromJson(e as Map<String, dynamic>)).toList(),
        selectedOptionId: j['selectedOptionId'] as String?,
        correctOptionId: j['correctOptionId'] as String?,
        isCorrect: j['isCorrect'] as bool?,
      );
}

class StudentSessionReview {
  const StudentSessionReview({
    required this.sessionId,
    required this.presentationTitle,
    required this.code,
    required this.status,
    this.startedAt,
    this.endedAt,
    required this.score,
    required this.questions,
  });

  final String sessionId;
  final String presentationTitle;
  final String code;
  final SessionStatus status;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final SessionReviewScore score;
  final List<ReviewQuestion> questions;

  factory StudentSessionReview.fromJson(Map<String, dynamic> j) => StudentSessionReview(
        sessionId: j['sessionId'] as String,
        presentationTitle: j['presentationTitle'] as String,
        code: j['code'] as String,
        status: SessionStatus.parse(j['status'] as String),
        startedAt: j['startedAt'] == null ? null : DateTime.tryParse(j['startedAt'] as String),
        endedAt: j['endedAt'] == null ? null : DateTime.tryParse(j['endedAt'] as String),
        score: SessionReviewScore.fromJson(j['score'] as Map<String, dynamic>),
        questions: (j['questions'] as List<dynamic>)
            .map((e) => ReviewQuestion.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class StudentHistoryItem {
  const StudentHistoryItem({
    required this.sessionId,
    required this.presentationTitle,
    required this.code,
    required this.status,
    this.joinedAt,
    this.endedAt,
    required this.score,
  });

  final String sessionId;
  final String presentationTitle;
  final String code;
  final SessionStatus status;
  final DateTime? joinedAt;
  final DateTime? endedAt;
  final SessionReviewScore score;

  factory StudentHistoryItem.fromJson(Map<String, dynamic> j) => StudentHistoryItem(
        sessionId: j['sessionId'] as String,
        presentationTitle: j['presentationTitle'] as String,
        code: j['code'] as String,
        status: SessionStatus.parse(j['status'] as String),
        joinedAt: j['joinedAt'] == null ? null : DateTime.tryParse(j['joinedAt'] as String),
        endedAt: j['endedAt'] == null ? null : DateTime.tryParse(j['endedAt'] as String),
        score: SessionReviewScore.fromJson(j['score'] as Map<String, dynamic>),
      );
}

class FavoriteQuestionItem {
  const FavoriteQuestionItem({
    required this.slideId,
    required this.sessionId,
    required this.presentationTitle,
    required this.question,
    required this.type,
    this.imageUrl,
    required this.options,
    this.selectedOptionId,
    this.correctOptionId,
    this.isCorrect,
    required this.answerAvailable,
    this.savedAt,
  });

  final String slideId;
  final String sessionId;
  final String presentationTitle;
  final String question;
  final SlideType type;
  final String? imageUrl;
  final List<ReviewOption> options;
  final String? selectedOptionId;
  final String? correctOptionId;
  final bool? isCorrect;
  final bool answerAvailable;
  final DateTime? savedAt;

  ReviewQuestion toReviewQuestion() => ReviewQuestion(
        slideId: slideId,
        order: 0,
        type: type,
        question: question,
        imageUrl: imageUrl,
        options: options,
        selectedOptionId: selectedOptionId,
        correctOptionId: correctOptionId,
        isCorrect: isCorrect,
      );

  factory FavoriteQuestionItem.fromJson(Map<String, dynamic> j) => FavoriteQuestionItem(
        slideId: j['slideId'] as String,
        sessionId: j['sessionId'] as String,
        presentationTitle: j['presentationTitle'] as String,
        question: j['question'] as String,
        type: SlideType.parse(j['type'] as String),
        imageUrl: j['imageUrl'] as String?,
        options: (j['options'] as List<dynamic>).map((e) => ReviewOption.fromJson(e as Map<String, dynamic>)).toList(),
        selectedOptionId: j['selectedOptionId'] as String?,
        correctOptionId: j['correctOptionId'] as String?,
        isCorrect: j['isCorrect'] as bool?,
        answerAvailable: j['answerAvailable'] == true,
        savedAt: j['savedAt'] == null ? null : DateTime.tryParse(j['savedAt'] as String),
      );
}

class StudentRepository {
  StudentRepository(this._api, this._store);
  final ApiClient _api;
  final LocalStore _store;

  /// Joins (anonymously, or linked to the signed-in student account if logged in).
  Future<StudentSession> join(String code) async {
    final previous = _store.studentSession;
    final res = await _api.post<Map<String, dynamic>>('/join', {
      'code': code,
      if (previous != null && previous.code == code) 'participantToken': previous.participantToken,
    });
    final session = StudentSession(
      participantToken: res['participantToken'] as String,
      sessionId: res['sessionId'] as String,
      code: code,
    );
    if (previous != null && previous.sessionId != session.sessionId) await _store.clearStudentSession();
    await _store.saveStudentSession(session);
    return session;
  }

  /// Fetches what this student answered & right/wrong status after a session ends.
  Future<StudentSessionReview> sessionReview(String sessionId, {String? participantToken}) async {
    final res = await _api.get<Map<String, dynamic>>(
      '/sessions/$sessionId/review',
      headers: participantToken == null ? null : {'x-participant-token': participantToken},
    );
    return StudentSessionReview.fromJson(res);
  }

  Future<List<StudentHistoryItem>> history() async {
    final res = await _api.get<Map<String, dynamic>>('/student/history');
    return (res['history'] as List<dynamic>)
        .map((e) => StudentHistoryItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<FavoriteQuestionItem>> favorites() async {
    final res = await _api.get<Map<String, dynamic>>('/student/favorites');
    return (res['favorites'] as List<dynamic>)
        .map((e) => FavoriteQuestionItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<FavoriteQuestionItem> addFavorite({
    required String sessionId,
    required String slideId,
    String? participantToken,
  }) async {
    final res = await _api.post<Map<String, dynamic>>('/student/favorites', {
      'sessionId': sessionId,
      'slideId': slideId,
      'participantToken': ?participantToken,
    });
    return FavoriteQuestionItem.fromJson(res['favorite'] as Map<String, dynamic>);
  }

  Future<void> removeFavorite(String slideId) => _api.delete('/student/favorites/$slideId');

  Future<void> leave() => _store.clearStudentSession();
}
