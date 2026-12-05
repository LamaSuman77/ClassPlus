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
import 'presentations_controller.dart';

/// Lecturer home: greeting, Quick Start, and the presentation list (loading / empty / error).
class LecturerHomeScreen extends ConsumerWidget {
  const LecturerHomeScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final title = await showTextInputDialog(
      context,
      title: 'New presentation',
      label: 'Title',
      hint: 'e.g. POP Lecture 4: Loops',
      confirmLabel: 'Create',
    );
    if (title == null || !context.mounted) return;
    try {
      final p = await ref.read(presentationsProvider.notifier).create(title);
      if (context.mounted) context.push('/lecturer/presentations/${p.id}');
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lecturer = ref.watch(authControllerProvider).lecturer;
    final presentations = ref.watch(presentationsProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(presentationsProvider.notifier).refresh(),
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
              _QuickStart(onTap: () => _create(context, ref)),
              const SizedBox(height: AppSpace.s24),
              ...switch (presentations) {
                AsyncData(:final value) => _list(context, ref, value),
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

  List<Widget> _list(BuildContext context, WidgetRef ref, List<PresentationSummary> items) {
    if (items.isEmpty) {
      return [
        EmptyState(
          icon: Icons.slideshow_outlined,
          title: 'No presentations yet',
          message: 'Create your first interactive lesson and bring your classroom to life.',
          actionLabel: 'Create presentation',
          onAction: () => _create(context, ref),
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
