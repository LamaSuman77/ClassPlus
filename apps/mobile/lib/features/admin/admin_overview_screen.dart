import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/live_badge.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/secondary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/auth_controller.dart';
import '../lecturer/dialogs.dart';
import '../lecturer/format.dart';
import 'admin_repository.dart';

/// System admin overview: live running sessions, student counts, teacher login IDs, and session control.
class AdminOverviewScreen extends ConsumerWidget {
  const AdminOverviewScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You can log back in to the admin console any time.',
      confirmLabel: 'Log out',
    );
    if (!ok || !context.mounted) return;
    await ref.read(authControllerProvider.notifier).logout();
    if (context.mounted) context.go('/');
  }

  Future<void> _endSession(BuildContext context, WidgetRef ref, RunningSessionInfo s) async {
    final ok = await confirmDialog(
      context,
      title: 'End live session?',
      message: 'This will disconnect all ${s.participantsCount} students from "${s.presentationTitle}" (code ${s.code}).',
      confirmLabel: 'End session',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(adminRepoProvider).endSession(s.id);
      ref.invalidate(adminOverviewProvider);
      if (context.mounted) showInfo(context, 'Session ${s.code} ended');
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(authControllerProvider).admin;
    final overview = ref.watch(adminOverviewProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(adminOverviewProvider);
            await ref.read(adminOverviewProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Semantics(header: true, child: const Text('System Admin', style: AppText.titleLarge)),
                            const SizedBox(width: AppSpace.s8),
                            StatusPill(
                              label: (admin?.isMainAdmin ?? false) ? 'Main Admin' : 'Admin',
                              tone: StatusPillTone.brand,
                              showDot: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.s4),
                        Text(admin?.email ?? '', style: AppText.bodySecondary),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('admin-logout'),
                    tooltip: 'Log out',
                    onPressed: () => _logout(context, ref),
                    icon: const Icon(Icons.logout_rounded, color: AppColors.danger),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s20),
              ...switch (overview) {
                AsyncData(:final value) => _content(context, ref, value),
                AsyncError(:final error) => [
                    InlineBanner(
                      kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                      title: "Couldn't load system overview",
                      message: error is ApiException ? error.message : 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(adminOverviewProvider),
                    ),
                    const SizedBox(height: AppSpace.s16),
                    PrimaryButton(label: 'Try again', onPressed: () => ref.invalidate(adminOverviewProvider)),
                  ],
                _ => [const SkeletonLoader(rows: 4, label: 'Loading system overview')],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, AdminOverview o) {
    return [
      Row(
        children: [
          Expanded(
            child: StatCard(
              icon: Icons.sensors_rounded,
              value: '${o.runningSessionsCount}',
              label: 'Running sessions\n(${o.liveSessionsCount} live · ${o.waitingSessionsCount} waiting)',
              iconColor: o.runningSessionsCount > 0 ? AppColors.success : AppColors.brand,
              iconBg: o.runningSessionsCount > 0 ? AppColors.successTint : AppColors.brandTint,
            ),
          ),
          const SizedBox(width: AppSpace.s12),
          Expanded(
            child: StatCard(
              icon: Icons.groups_outlined,
              value: '${o.activeStudentsCount}',
              label: 'Active students\n(${o.totalStudentsCount} total joined)',
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.s12),
      Row(
        children: [
          Expanded(
            child: StatCard(
              icon: Icons.school_outlined,
              value: '${o.teachersCount}',
              label: 'Teachers\n(${o.authUsersCount} total login IDs)',
            ),
          ),
          const SizedBox(width: AppSpace.s12),
          Expanded(
            child: StatCard(
              icon: Icons.slideshow_outlined,
              value: '${o.presentationsCount}',
              label: 'Presentations\n(${o.totalSessionsCount} total sessions)',
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.s24),
      SectionLabel(
        'Running sessions (${o.runningSessions.length})',
        trailing: TextButton.icon(
          onPressed: () => ref.invalidate(adminOverviewProvider),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Refresh'),
        ),
      ),
      const SizedBox(height: AppSpace.s12),
      if (o.runningSessions.isEmpty)
        const EmptyState(
          icon: Icons.sensors_off_rounded,
          title: 'No running sessions right now',
          message: 'When a teacher starts a waiting room or live lecture, it will appear here.',
        )
      else
        for (final s in o.runningSessions) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (s.status == 'LIVE')
                      const LiveBadge()
                    else
                      const StatusPill(label: 'Waiting', tone: StatusPillTone.brand, showDot: false),
                    const SizedBox(width: AppSpace.s8),
                    StatusPill(label: 'Code ${s.code}', tone: StatusPillTone.neutral, showDot: false),
                    const Spacer(),
                    Text('${s.participantsCount} students', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: AppSpace.s12),
                Text(s.presentationTitle, style: AppText.bodyStrong),
                const SizedBox(height: AppSpace.s4),
                Text(
                  '${s.lecturerName}${s.lecturerEmail.isNotEmpty ? ' · ${s.lecturerEmail}' : ''}',
                  style: AppText.caption,
                ),
                if (s.startedAt != null) ...[
                  const SizedBox(height: AppSpace.s4),
                  Text(
                    'Started ${relativeTime(s.startedAt!)}${s.currentSlideIndex != null ? ' · Slide ${s.currentSlideIndex! + 1}/${s.totalSlides}' : ''}',
                    style: AppText.caption,
                  ),
                ],
                const SizedBox(height: AppSpace.s12),
                SecondaryButton(
                  label: 'Force end session',
                  icon: Icons.stop_circle_outlined,
                  tone: SecondaryButtonTone.danger,
                  onPressed: () => _endSession(context, ref, s),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),
        ],
    ];
  }
}

