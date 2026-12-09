import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/live_badge.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/auth_controller.dart';
import '../lecturer/dialogs.dart';
import '../lecturer/format.dart';
import 'review_question_card.dart';
import 'student_repository.dart';

/// Logged-in student portal: Classes & Tests history + Saved Favorite Questions.
class StudentHomeScreen extends ConsumerStatefulWidget {
  const StudentHomeScreen({super.key});

  @override
  ConsumerState<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends ConsumerState<StudentHomeScreen> {
  int _tab = 0;

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'Your saved class history and favorite questions stay on your account.',
      confirmLabel: 'Log out',
    );
    if (!ok || !mounted) return;
    await ref.read(authControllerProvider.notifier).logout();
    if (mounted) context.go('/');
  }

  Future<void> _removeFavorite(FavoriteQuestionItem f) async {
    try {
      await ref.read(studentRepositoryProvider).removeFavorite(f.slideId);
      ref.invalidate(studentFavoritesProvider);
      if (mounted) showInfo(context, 'Removed from favorites');
    } on ApiException catch (e) {
      if (mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final student = ref.watch(authControllerProvider).student;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.s16, AppSpace.s12, AppSpace.s16, AppSpace.s8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text('Hi, ${student?.firstName ?? 'Student'}', style: AppText.titleLarge),
                        ),
                        const SizedBox(height: AppSpace.s4),
                        Text(student?.email ?? '', style: AppText.caption),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('student-home-join'),
                    onPressed: () => context.push('/join'),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('Join'),
                  ),
                  IconButton(
                    key: const ValueKey('student-logout'),
                    tooltip: 'Log out',
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded, color: AppColors.danger),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _tab == 0 ? _HistoryTab(ref: ref) : _FavoritesTab(ref: ref, onRemove: _removeFavorite),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        key: const ValueKey('student-home-tabs'),
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          if (i == 0) ref.invalidate(studentHistoryProvider);
          if (i == 1) ref.invalidate(studentFavoritesProvider);
          setState(() => _tab = i);
        },
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.brandTint,
        destinations: const [
          NavigationDestination(
            key: ValueKey('student-tab-history'),
            icon: Icon(Icons.history_rounded),
            selectedIcon: Icon(Icons.history_rounded, color: AppColors.brand),
            label: 'Classes & Tests',
          ),
          NavigationDestination(
            key: ValueKey('student-tab-favorites'),
            icon: Icon(Icons.favorite_outline_rounded),
            selectedIcon: Icon(Icons.favorite_rounded, color: AppColors.brand),
            label: 'Favorites',
          ),
        ],
      ),
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.ref});
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(studentHistoryProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(studentHistoryProvider);
        await ref.read(studentHistoryProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(AppSpace.s16),
        children: switch (historyAsync) {
          AsyncData(:final value) => value.isEmpty
              ? [
                  EmptyState(
                    icon: Icons.school_outlined,
                    title: 'No classes recorded yet',
                    message: 'Join a live session while logged in and your class & test answers will be saved here.',
                    actionLabel: 'Join a session',
                    onAction: () => context.push('/join'),
                  ),
                ]
              : [
                  SectionLabel('Recorded sessions (${value.length})'),
                  const SizedBox(height: AppSpace.s12),
                  for (final item in value) ...[
                    AppCard(
                      onTap: item.status == SessionStatus.ended
                          ? () => context.push('/student/history/${item.sessionId}')
                          : () => showInfo(context, 'You can review answers once the teacher ends this session.'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (item.status == SessionStatus.ended)
                                const StatusPill(label: 'Ended', tone: StatusPillTone.neutral, showDot: false)
                              else
                                const LiveBadge(compact: true),
                              const SizedBox(width: AppSpace.s8),
                              StatusPill(label: 'Code ${item.code}', tone: StatusPillTone.brand, showDot: false),
                              const Spacer(),
                              if (item.score.totalQuiz > 0 && item.status == SessionStatus.ended)
                                StatusPill(
                                  label: '${item.score.correct}/${item.score.totalQuiz} right',
                                  tone: StatusPillTone.success,
                                  showDot: false,
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpace.s12),
                          Text(item.presentationTitle, style: AppText.bodyStrong),
                          const SizedBox(height: AppSpace.s4),
                          Text(
                            '${item.score.answered}/${item.score.totalSlides} answered'
                            '${item.joinedAt != null ? ' · Joined ${relativeTime(item.joinedAt!)}' : ''}',
                            style: AppText.caption,
                          ),
                          if (item.status == SessionStatus.ended) ...[
                            const SizedBox(height: AppSpace.s8),
                            Text('Tap to view your answers & right/wrong results', style: AppText.caption.copyWith(color: AppColors.brand)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpace.s12),
                  ],
                ],
          AsyncError(:final error) => [
              InlineBanner(
                kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                title: "Couldn't load your history",
                message: error is ApiException ? error.message : 'Check your connection and try again.',
                actionLabel: 'Retry',
                onAction: () => ref.invalidate(studentHistoryProvider),
              ),
              const SizedBox(height: AppSpace.s16),
              PrimaryButton(label: 'Try again', onPressed: () => ref.invalidate(studentHistoryProvider)),
            ],
          _ => [const SkeletonLoader(rows: 3, label: 'Loading class history')],
        },
      ),
    );
  }
}

class _FavoritesTab extends StatelessWidget {
  const _FavoritesTab({required this.ref, required this.onRemove});
  final WidgetRef ref;
  final Future<void> Function(FavoriteQuestionItem) onRemove;

  @override
  Widget build(BuildContext context) {
    final favsAsync = ref.watch(studentFavoritesProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(studentFavoritesProvider);
        await ref.read(studentFavoritesProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(AppSpace.s16),
        children: switch (favsAsync) {
          AsyncData(:final value) => value.isEmpty
              ? [
                  const EmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'No favorite questions yet',
                    message: 'Tap the heart icon on any class question during a session or review to save it here.',
                  ),
                ]
              : [
                  SectionLabel('Favorite questions (${value.length})'),
                  const SizedBox(height: AppSpace.s12),
                  for (final f in value) ...[
                    ReviewQuestionCard(
                      question: f.toReviewQuestion(),
                      subtitle: f.presentationTitle,
                      isFavorite: true,
                      showAnswers: f.answerAvailable,
                      onToggleFavorite: () => onRemove(f),
                    ),
                    const SizedBox(height: AppSpace.s12),
                  ],
                ],
          AsyncError(:final error) => [
              InlineBanner(
                kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                title: "Couldn't load favorite questions",
                message: error is ApiException ? error.message : 'Check your connection and try again.',
                actionLabel: 'Retry',
                onAction: () => ref.invalidate(studentFavoritesProvider),
              ),
            ],
          _ => [const SkeletonLoader(rows: 3, label: 'Loading favorites')],
        },
      ),
    );
  }
}

