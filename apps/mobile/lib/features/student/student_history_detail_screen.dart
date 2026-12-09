import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../lecturer/dialogs.dart';
import 'review_question_card.dart';
import 'student_repository.dart';

final _historyReviewProvider = FutureProvider.autoDispose.family<StudentSessionReview, String>(
  (ref, sessionId) => ref.watch(studentRepositoryProvider).sessionReview(sessionId),
);

/// Full answer review for a past session from the student's history.
class StudentHistoryDetailScreen extends ConsumerWidget {
  const StudentHistoryDetailScreen({super.key, required this.sessionId});
  final String sessionId;

  Future<void> _toggleFav(BuildContext context, WidgetRef ref, ReviewQuestion q, bool currentlyFav) async {
    try {
      final repo = ref.read(studentRepositoryProvider);
      if (currentlyFav) {
        await repo.removeFavorite(q.slideId);
      } else {
        await repo.addFavorite(sessionId: sessionId, slideId: q.slideId);
      }
      ref.invalidate(studentFavoritesProvider);
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewAsync = ref.watch(_historyReviewProvider(sessionId));
    final favIds = ref.watch(studentFavoritesProvider).maybeWhen(
          data: (list) => list.map((f) => f.slideId).toSet(),
          orElse: () => <String>{},
        );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: reviewAsync.maybeWhen(data: (r) => r.presentationTitle, orElse: () => 'Session review'),
              subtitle: reviewAsync.maybeWhen(
                data: (r) => 'Code ${r.code} · ${r.score.answered}/${r.score.totalSlides} answered',
                orElse: () => null,
              ),
              onLeading: () => context.canPop() ? context.pop() : context.go('/student/home'),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.s16),
                children: switch (reviewAsync) {
                  AsyncData(:final value) => [
                      if (value.score.totalQuiz > 0) ...[
                        StatCard(
                          icon: Icons.emoji_events_outlined,
                          value: '${value.score.correct} / ${value.score.totalQuiz}',
                          label: 'Quiz questions right',
                          iconColor: AppColors.success,
                          iconBg: AppColors.successTint,
                        ),
                        const SizedBox(height: AppSpace.s16),
                      ],
                      for (final q in value.questions) ...[
                        ReviewQuestionCard(
                          question: q,
                          isFavorite: favIds.contains(q.slideId),
                          onToggleFavorite: () => _toggleFav(context, ref, q, favIds.contains(q.slideId)),
                        ),
                        const SizedBox(height: AppSpace.s12),
                      ],
                    ],
                  AsyncError(:final error) => [
                      InlineBanner(
                        kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                        title: "Couldn't load session review",
                        message: error is ApiException ? error.message : 'Check your connection and try again.',
                        actionLabel: 'Retry',
                        onAction: () => ref.invalidate(_historyReviewProvider(sessionId)),
                      ),
                    ],
                  _ => [const SkeletonLoader(rows: 3, label: 'Loading your answers')],
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

