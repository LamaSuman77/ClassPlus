import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'insights_screen.dart';

/// Lecturer tabs: Home, Insights, Profile. Each tab keeps its own scroll position; screens
/// opened from a tab (builder, live session, summary) cover the bar.
class LecturerShell extends ConsumerWidget {
  const LecturerShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const insightsIndex = 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (i) {
              // Insights is cheap to fetch and should reflect the session that just ended.
              if (i == insightsIndex) ref.invalidate(insightsProvider);
              shell.goBranch(i, initialLocation: i == shell.currentIndex);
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
