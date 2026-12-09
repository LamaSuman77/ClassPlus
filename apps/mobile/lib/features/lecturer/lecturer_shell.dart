import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'add_sheet.dart';
import 'insights_screen.dart';

/// Lecturer tabs: Home, Insights, Add (action sheet), History, Profile.
class LecturerShell extends ConsumerWidget {
  const LecturerShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _branchToNav = [0, 1, 3, 4];

  void _onSelect(BuildContext context, WidgetRef ref, int i) {
    switch (i) {
      case 0:
        shell.goBranch(0, initialLocation: shell.currentIndex == 0);
      case 1:
        ref.invalidate(insightsProvider);
        shell.goBranch(1, initialLocation: shell.currentIndex == 1);
      case 2:
        showAddActionSheet(context, ref);
      case 3:
        ref.invalidate(insightsProvider);
        shell.goBranch(2, initialLocation: shell.currentIndex == 2);
      case 4:
        shell.goBranch(3, initialLocation: shell.currentIndex == 3);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navIndex = _branchToNav[shell.currentIndex.clamp(0, _branchToNav.length - 1)];
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        key: const ValueKey('lecturer-tabs'),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 74,
            child: Row(
              children: [
                _NavTabItem(
                  itemKey: const ValueKey('tab-home'),
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home_rounded,
                  label: 'Home',
                  selected: navIndex == 0,
                  onTap: () => _onSelect(context, ref, 0),
                ),
                _NavTabItem(
                  itemKey: const ValueKey('tab-insights'),
                  icon: Icons.bar_chart_outlined,
                  selectedIcon: Icons.bar_chart_rounded,
                  label: 'Insights',
                  selected: navIndex == 1,
                  onTap: () => _onSelect(context, ref, 1),
                ),
                _CenterAddButton(
                  onTap: () => _onSelect(context, ref, 2),
                ),
                _NavTabItem(
                  itemKey: const ValueKey('tab-history'),
                  icon: Icons.history_outlined,
                  selectedIcon: Icons.history_rounded,
                  label: 'History',
                  selected: navIndex == 3,
                  onTap: () => _onSelect(context, ref, 3),
                ),
                _NavTabItem(
                  itemKey: const ValueKey('tab-profile'),
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  label: 'Profile',
                  selected: navIndex == 4,
                  onTap: () => _onSelect(context, ref, 4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.itemKey,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key itemKey;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brand : AppColors.textSecondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          key: itemKey,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: selected ? AppColors.brandTint : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Icon(selected ? selectedIcon : icon, color: color, size: 24),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenterAddButton extends StatelessWidget {
  const _CenterAddButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: 'Add',
        child: InkWell(
          key: const ValueKey('tab-add'),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.brand, AppColors.brandPressed],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.brand.withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 2),
              Text(
                'Add',
                maxLines: 1,
                style: AppText.caption.copyWith(
                  color: AppColors.brand,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
