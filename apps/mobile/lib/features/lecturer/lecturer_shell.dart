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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navIndex = _branchToNav[shell.currentIndex.clamp(0, _branchToNav.length - 1)];
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 64,
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: AppColors.brandTint,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            labelTextStyle: WidgetStateProperty.resolveWith(
              (s) => AppText.caption.copyWith(
                color: s.contains(WidgetState.selected) ? AppColors.brand : AppColors.textSecondary,
                fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            iconTheme: WidgetStateProperty.resolveWith(
              (s) => IconThemeData(color: s.contains(WidgetState.selected) ? AppColors.brand : AppColors.textSecondary),
            ),
          ),
          child: NavigationBar(
            key: const ValueKey('lecturer-tabs'),
            selectedIndex: navIndex,
            onDestinationSelected: (i) {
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
            },
            destinations: const [
              NavigationDestination(
                key: ValueKey('tab-home'),
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              NavigationDestination(
                key: ValueKey('tab-insights'),
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart_rounded),
                label: 'Insights',
              ),
              NavigationDestination(
                key: ValueKey('tab-add'),
                icon: Icon(Icons.add_circle_outline_rounded),
                selectedIcon: Icon(Icons.add_circle_rounded),
                label: 'Add',
              ),
              NavigationDestination(
                key: ValueKey('tab-history'),
                icon: Icon(Icons.history_outlined),
                selectedIcon: Icon(Icons.history_rounded),
                label: 'History',
              ),
              NavigationDestination(
                key: ValueKey('tab-profile'),
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
