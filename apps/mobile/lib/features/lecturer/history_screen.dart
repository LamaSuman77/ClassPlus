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
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import 'format.dart';
import 'insights_screen.dart';

/// Teacher History tab: previous sessions, participants & responses, and tap to view details.
class LecturerHistoryScreen extends ConsumerWidget {
  const LecturerHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights = ref.watch(insightsProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(insightsProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Semantics(header: true, child: const Text('History', style: AppText.titleLarge)),
              const SizedBox(height: AppSpace.s4),
              const Text('Previous sessions, participants, and responses', style: AppText.bodySecondary),
              const SizedBox(height: AppSpace.s20),
              ...switch (insights) {
                AsyncData(:final value) => _content(context, value.history),
                AsyncError(:final error) => [
                    InlineBanner(
                      kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                      title: "Couldn't load session history",
                      message: error is ApiException ? error.message : 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(insightsProvider),
                    ),
                    const SizedBox(height: AppSpace.s16),
                    PrimaryButton(label: 'Try again', onPressed: () => ref.invalidate(insightsProvider)),
                  ],
                _ => [const SkeletonLoader(rows: 4, label: 'Loading session history')],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, List<SessionActivity> sessions) {
    if (sessions.isEmpty) {
      return [
        const EmptyState(
          icon: Icons.history_rounded,
          title: 'No previous sessions yet',
          message: 'When you run a lecture session, its participants, responses, and summary will appear here.',
        ),
      ];
    }

    return [
      SectionLabel('Sessions (${sessions.length})'),
      const SizedBox(height: AppSpace.s12),
      for (final s in sessions) ...[
        ListRowCard(
          key: ValueKey('history-session-${s.sessionId}'),
          icon: s.status == SessionStatus.ended ? Icons.assignment_turned_in_outlined : Icons.sensors_rounded,
          iconColor: s.status == SessionStatus.ended ? AppColors.brand : AppColors.success,
          iconBg: s.status == SessionStatus.ended ? AppColors.brandTint : AppColors.successTint,
          title: s.presentationTitle,
          subtitle:
              '${plural(s.participants, 'participant')} · ${plural(s.responses, 'response')} · '
              '${s.status == SessionStatus.ended ? relativeTime(s.startedAt) : 'Live now'}',
          onTap: () => context.push(
            s.status == SessionStatus.ended
                ? '/lecturer/sessions/${s.sessionId}/summary'
                : '/lecturer/sessions/${s.sessionId}',
          ),
        ),
        const SizedBox(height: AppSpace.s12),
      ],
    ];
  }
}
