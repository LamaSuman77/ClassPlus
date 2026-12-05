import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'admin_repository.dart';

/// System Admin tabs: Overview, Teachers, Admins.
class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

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
            key: const ValueKey('admin-tabs'),
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (i) {
              if (i == 0) ref.invalidate(adminOverviewProvider);
              if (i == 1) ref.invalidate(adminTeachersProvider);
              if (i == 2) ref.invalidate(adminAdminsProvider);
              shell.goBranch(i, initialLocation: i == shell.currentIndex);
            },
            destinations: const [
              NavigationDestination(
                key: ValueKey('admin-tab-overview'),
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard_rounded),
                label: 'Overview',
              ),
              NavigationDestination(
                key: ValueKey('admin-tab-teachers'),
                icon: Icon(Icons.school_outlined),
                selectedIcon: Icon(Icons.school_rounded),
                label: 'Teachers',
              ),
              NavigationDestination(
                key: ValueKey('admin-tab-admins'),
                icon: Icon(Icons.admin_panel_settings_outlined),
                selectedIcon: Icon(Icons.admin_panel_settings_rounded),
                label: 'Admins',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

