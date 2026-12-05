import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/providers.dart';
import '../../core/storage/local_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/auth_controller.dart';
import '../lecturer/dialogs.dart';
import 'review_question_card.dart';
import 'student_repository.dart';

final _endedReviewProvider = FutureProvider.autoDispose.family<StudentSessionReview, StudentSession>(
  (ref, session) => ref.watch(studentRepositoryProvider).sessionReview(
        session.sessionId,
        participantToken: session.participantToken,
      ),
);

/// Shown when the teacher ends a live session: lets every joined student see their answers and
/// whether each quiz answer was right or wrong, plus save favorites if signed in as a student.
class SessionEndedScreen extends ConsumerWidget {
  const SessionEndedScreen({super.key});

  Future<void> _toggleFav(
    BuildContext context,
    WidgetRef ref,
    StudentSession session,
    ReviewQuestion q,
    bool currentlyFav,
  ) async {
    if (!ref.read(authControllerProvider).isStudent) {
      showInfo(context, 'Log in or register as a student to save favorite questions.');
      return;
    }
    try {
      final repo = ref.read(studentRepositoryProvider);
      if (currentlyFav) {
        await repo.removeFavorite(q.slideId);
      } else {
        await repo.addFavorite(
          sessionId: session.sessionId,
          slideId: q.slideId,
          participantToken: session.participantToken,
        );
      }
      ref.invalidate(studentFavoritesProvider);
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastSession = ref.watch(localStoreProvider).lastEndedSession;
    final auth = ref.watch(authControllerProvider);

    if (lastSession == null) {
      return _SimpleEndedView(isStudent: auth.isStudent);
    }

    final reviewAsync = ref.watch(_endedReviewProvider(lastSession));
    final favIds = auth.isStudent
        ? ref.watch(studentFavoritesProvider).maybeWhen(
              data: (list) => list.map((f) => f.slideId).toSet(),
              orElse: () => <String>{},
            )
        : <String>{};

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.s16),
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                        child: const Icon(Icons.check_rounded, color: AppColors.brand, size: 28),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: const Text('Thanks for joining', key: ValueKey('thanks'), style: AppText.titleLarge),
                            ),
                            const Text('Your teacher ended the session. Review your answers below.', style: AppText.caption),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s16),
                  ...switch (reviewAsync) {
                    AsyncData(:final value) => [
                        AppCard(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(value.presentationTitle, style: AppText.titleSmall),
                                    const SizedBox(height: AppSpace.s4),
                                    Text(
                                      'Answered ${value.score.answered} of ${value.score.totalSlides} questions',
                                      style: AppText.bodySecondary,
                                    ),
                                  ],
                                ),
                              ),
                              if (value.score.totalQuiz > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s12, vertical: AppSpace.s8),
                                  decoration: BoxDecoration(
                                    color: AppColors.successTint,
                                    borderRadius: BorderRadius.circular(AppRadius.md),
                                  ),
                                  child: Text(
                                    '${value.score.correct}/${value.score.totalQuiz} right',
                                    style: AppText.bodyStrong.copyWith(color: AppColors.success),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpace.s16),
                        SectionLabel('Your answers (${value.questions.length})'),
                        const SizedBox(height: AppSpace.s12),
                        for (final q in value.questions) ...[
                          ReviewQuestionCard(
                            question: q,
                            isFavorite: favIds.contains(q.slideId),
                            onToggleFavorite: () => _toggleFav(context, ref, lastSession, q, favIds.contains(q.slideId)),
                          ),
                          const SizedBox(height: AppSpace.s12),
                        ],
                      ],
                    AsyncError(:final error) => [
                        InlineBanner(
                          kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                          title: "Couldn't load your answers",
                          message: error is ApiException ? error.message : 'Check your connection and try again.',
                          actionLabel: 'Retry',
                          onAction: () => ref.invalidate(_endedReviewProvider(lastSession)),
                        ),
                      ],
                    _ => [const SkeletonLoader(rows: 3, label: 'Loading your answers')],
                  },
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.s16, AppSpace.s8, AppSpace.s16, AppSpace.s12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrimaryButton(
                    key: const ValueKey('join-another'),
                    label: 'Join another session',
                    onPressed: () => context.go('/join'),
                  ),
                  TextButton(
                    onPressed: () => context.go(auth.isStudent ? '/student/home' : '/'),
                    child: Text(auth.isStudent ? 'View my history & favorites' : 'Back to start'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SimpleEndedView extends StatelessWidget {
  const _SimpleEndedView({required this.isStudent});
  final bool isStudent;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                          child: const Icon(Icons.check_rounded, color: AppColors.brand, size: 48),
                        ),
                      ),
                      const SizedBox(height: AppSpace.s20),
                      Semantics(
                        header: true,
                        child: const Text('Thanks for joining', key: ValueKey('thanks'), style: AppText.titleLarge),
                      ),
                      const SizedBox(height: AppSpace.s8),
                      const Text(
                        'Your teacher ended the session. Your answers were anonymous.',
                        textAlign: TextAlign.center,
                        style: AppText.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ),
              PrimaryButton(
                key: const ValueKey('join-another'),
                label: 'Join another session',
                onPressed: () => context.go('/join'),
              ),
              TextButton(
                onPressed: () => context.go(isStudent ? '/student/home' : '/'),
                child: Text(isStudent ? 'View my history & favorites' : 'Back to start'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
