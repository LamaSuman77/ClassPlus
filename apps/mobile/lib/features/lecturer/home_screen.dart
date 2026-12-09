import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/auth_controller.dart';
import 'dialogs.dart';
import 'format.dart';
import 'insights_screen.dart';
import 'presentations_controller.dart';

/// Lecturer home: greeting + profile picture, Quick Start, Weekly/Monthly Overview, and presentations.
class LecturerHomeScreen extends ConsumerStatefulWidget {
  const LecturerHomeScreen({super.key});

  @override
  ConsumerState<LecturerHomeScreen> createState() => _LecturerHomeScreenState();
}

class _LecturerHomeScreenState extends ConsumerState<LecturerHomeScreen> {
  bool _monthly = false;

  Future<void> _create() async {
    final title = await showTextInputDialog(
      context,
      title: 'New presentation',
      label: 'Title',
      hint: 'e.g. POP Lecture 4: Loops',
      confirmLabel: 'Create',
    );
    if (title == null || !mounted) return;
    try {
      final p = await ref.read(presentationsProvider.notifier).create(title);
      if (mounted) context.push('/lecturer/presentations/${p.id}');
    } on ApiException catch (e) {
      if (mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lecturer = ref.watch(authControllerProvider).lecturer;
    final presentations = ref.watch(presentationsProvider);
    final insightsAsync = ref.watch(insightsProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(insightsProvider);
            await ref.read(presentationsProvider.notifier).refresh();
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
                        Semantics(
                          header: true,
                          child: Text('${greeting()}, ${lecturer?.firstName ?? ''}', style: AppText.titleLarge),
                        ),
                        const SizedBox(height: AppSpace.s4),
                        const Text('Ready to engage your class?', style: AppText.bodySecondary),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.s12),
                  Semantics(
                    button: true,
                    label: 'Open profile and change photo',
                    excludeSemantics: true,
                    child: InkWell(
                      key: const ValueKey('home-avatar'),
                      customBorder: const CircleBorder(),
                      onTap: () => context.go('/lecturer/profile'),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: LecturerAvatar(
                          name: lecturer?.name ?? '',
                          url: lecturer?.avatarUrl,
                          size: 44,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s20),
              _QuickStart(onTap: _create),
              const SizedBox(height: AppSpace.s20),
              _PeriodOverview(
                monthly: _monthly,
                onChanged: (v) => setState(() => _monthly = v),
                insights: insightsAsync,
              ),
              const SizedBox(height: AppSpace.s24),
              ...switch (presentations) {
                AsyncData(:final value) => _list(context, value),
                AsyncError(:final error) => [
                    InlineBanner(
                      kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                      title: "Couldn't load your presentations",
                      message: error is ApiException ? error.message : 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(presentationsProvider),
                    ),
                    const SizedBox(height: AppSpace.s16),
                    PrimaryButton(label: 'Try again', onPressed: () => ref.invalidate(presentationsProvider)),
                  ],
                _ => [
                    const SectionLabel('Your presentations'),
                    const SizedBox(height: AppSpace.s12),
                    const SkeletonLoader(rows: 3, label: 'Loading presentations'),
                  ],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _list(BuildContext context, List<PresentationSummary> items) {
    if (items.isEmpty) {
      return [
        EmptyState(
          icon: Icons.slideshow_outlined,
          title: 'No presentations yet',
          message: 'Create your first interactive lesson and bring your classroom to life.',
          actionLabel: 'Create presentation',
          onAction: _create,
        ),
      ];
    }
    return [
      SectionLabel('Your presentations (${items.length})'),
      const SizedBox(height: AppSpace.s12),
      for (final p in items) ...[
        ListRowCard(
          key: ValueKey('presentation-${p.id}'),
          icon: Icons.slideshow_outlined,
          title: p.title,
          subtitle: '${plural(p.slideCount, 'slide')} · Edited ${relativeTime(p.updatedAt)}',
          onTap: () => context.push('/lecturer/presentations/${p.id}'),
        ),
        const SizedBox(height: AppSpace.s12),
      ],
    ];
  }
}

class _PeriodOverview extends StatelessWidget {
  const _PeriodOverview({required this.monthly, required this.onChanged, required this.insights});

  final bool monthly;
  final ValueChanged<bool> onChanged;
  final AsyncValue<Insights> insights;

  @override
  Widget build(BuildContext context) {
    final data = insights.value;
    final window = data == null ? null : (monthly ? data.monthlyOverview : data.weeklyOverview);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(monthly ? 'Monthly Overview' : 'Weekly Overview', style: AppText.titleSmall),
                    Text(monthly ? 'Last 30 days' : 'Last 7 days', style: AppText.caption),
                  ],
                ),
              ),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(value: false, label: Text('Weekly', key: ValueKey('overview-weekly'))),
                  ButtonSegment<bool>(value: true, label: Text('Monthly', key: ValueKey('overview-monthly'))),
                ],
                selected: {monthly},
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStatePropertyAll(AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                ),
                onSelectionChanged: (s) => onChanged(s.first),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s16),
          Row(
            children: [
              _OverviewMetric(label: 'Sessions', value: window == null ? '—' : '${window.sessions}'),
              _OverviewMetric(label: 'Participants', value: window == null ? '—' : '${window.participants}'),
              _OverviewMetric(label: 'Responses', value: window == null ? '—' : '${window.responses}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: AppText.titleLarge.copyWith(color: AppColors.brand)),
          Text(label, style: AppText.caption),
        ],
      ),
    );
  }
}

class _QuickStart extends StatelessWidget {
  const _QuickStart({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Quick start: create a new presentation',
      excludeSemantics: true,
      child: Material(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: InkWell(
          key: const ValueKey('quick-start'),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s20),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: const Icon(Icons.bolt_rounded, color: Colors.white),
                ),
                const SizedBox(width: AppSpace.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quick Start', style: AppText.titleSmall.copyWith(color: Colors.white)),
                      Text('Create a new presentation', style: AppText.body.copyWith(color: Colors.white)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
