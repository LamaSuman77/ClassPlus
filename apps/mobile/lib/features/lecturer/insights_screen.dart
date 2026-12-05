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
import 'lecturer_repository.dart';

/// Totals across the lecturer's sessions (Insights tab). Re-fetched each time the tab is opened.
final insightsProvider = FutureProvider<Insights>((ref) => ref.read(lecturerRepositoryProvider).insights());

/// Insights tab: sessions run, participants reached, total and average responses, recent sessions.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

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
              Semantics(header: true, child: const Text('Insights', style: AppText.titleLarge)),
              const SizedBox(height: AppSpace.s4),
              const Text('Overview of your teaching activity', style: AppText.bodySecondary),
              const SizedBox(height: AppSpace.s20),
              ...switch (insights) {
                AsyncData(:final value) => _content(context, value),
                AsyncError(:final error) => [
                  InlineBanner(
                    kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                    title: "Couldn't load your insights",
                    message: error is ApiException ? error.message : 'Check your connection and try again.',
                    actionLabel: 'Retry',
                    onAction: () => ref.invalidate(insightsProvider),
                  ),
                  const SizedBox(height: AppSpace.s16),
                  PrimaryButton(label: 'Try again', onPressed: () => ref.invalidate(insightsProvider)),
                ],
                _ => [const SkeletonLoader(rows: 3, header: true, label: 'Loading insights')],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, Insights i) {
    return [
      Row(
        children: [
          Expanded(
            child: _StatTile(
              key: const ValueKey('insights-sessions'),
              icon: Icons.sensors_rounded,
              iconColor: AppColors.success,
              iconBg: AppColors.successTint,
              value: i.sessions,
              label: i.sessions == 1 ? 'Session' : 'Sessions',
            ),
          ),
          const SizedBox(width: AppSpace.s12),
          Expanded(
            child: _StatTile(
              key: const ValueKey('insights-participants'),
              icon: Icons.person_outline_rounded,
              iconColor: AppColors.warningFill,
              iconBg: const Color(0xFFFFEDD5),
              value: i.participants,
              label: i.participants == 1 ? 'Participant' : 'Participants',
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.s12),
      _MetricRow(
        key: const ValueKey('insights-responses'),
        title: 'Total responses',
        subtitle: 'Across all sessions',
        value: i.responses,
        color: AppColors.brand,
      ),
      const SizedBox(height: AppSpace.s12),
      _MetricRow(
        key: const ValueKey('insights-average'),
        title: 'Avg. responses / session',
        subtitle: 'Student engagement rate',
        value: i.avgResponsesPerSession,
        color: const Color(0xFF0E7490),
      ),
      const SizedBox(height: AppSpace.s24),
      const SectionLabel('Recent sessions'),
      const SizedBox(height: AppSpace.s12),
      if (i.recent.isEmpty)
        const EmptyState(
          icon: Icons.bar_chart_rounded,
          title: 'No sessions yet',
          message: 'Start a live session to see analytics data here.',
        )
      else
        for (final s in i.recent) ...[
          ListRowCard(
            key: ValueKey('insights-session-${s.sessionId}'),
            icon: Icons.sensors_rounded,
            iconColor: AppColors.success,
            iconBg: AppColors.successTint,
            title: s.presentationTitle,
            subtitle: _subtitle(s),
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

  static String _subtitle(SessionActivity s) {
    final when = s.status == SessionStatus.ended ? relativeTime(s.startedAt) : 'Live now';
    return '${s.participants} joined · ${plural(s.responses, 'response')} · $when';
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$value $label',
      excludeSemantics: true,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(height: AppSpace.s12),
            Text('$value', style: AppText.titleLarge),
            Text(label, style: AppText.bodySecondary),
          ],
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({super.key, required this.title, required this.subtitle, required this.value, required this.color});

  final String title;
  final String subtitle;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title: $value',
      excludeSemantics: true,
      child: AppCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.bodyStrong),
                  Text(subtitle, style: AppText.caption),
                ],
              ),
            ),
            Text('$value', style: AppText.titleLarge.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}
