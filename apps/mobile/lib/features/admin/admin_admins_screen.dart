import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/labeled_field.dart';
import '../../widgets/live_badge.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/auth_controller.dart';
import '../auth/validators.dart';
import '../lecturer/dialogs.dart';
import 'admin_repository.dart';

/// System admins list. Only the Main Admin can add or remove another admin.
class AdminAdminsScreen extends ConsumerWidget {
  const AdminAdminsScreen({super.key});

  Future<void> _addAdmin(BuildContext context, WidgetRef ref) async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddAdminSheet(),
    );
    if (added == true) {
      ref.invalidate(adminAdminsProvider);
      ref.invalidate(adminOverviewProvider);
      if (context.mounted) showInfo(context, 'Admin added');
    }
  }

  Future<void> _removeAdmin(BuildContext context, WidgetRef ref, AdminAccountItem a) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove admin?',
      message: 'Remove system admin access for ${a.name} (${a.email})?',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(adminRepoProvider).removeAdmin(a.id);
      ref.invalidate(adminAdminsProvider);
      ref.invalidate(adminOverviewProvider);
      if (context.mounted) showInfo(context, '${a.name} removed from admins');
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authControllerProvider).admin;
    final isMainAdmin = me?.isMainAdmin ?? false;
    final adminsAsync = ref.watch(adminAdminsProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(adminAdminsProvider);
            await ref.read(adminAdminsProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(header: true, child: const Text('System Admins', style: AppText.titleLarge)),
                  ),
                  if (isMainAdmin)
                    FilledButton.icon(
                      key: const ValueKey('admin-add-admin'),
                      onPressed: () => _addAdmin(context, ref),
                      icon: const Icon(Icons.add_moderator_rounded, size: 18),
                      label: const Text('Add admin'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              if (!isMainAdmin) ...[
                const InlineBanner(
                  kind: BannerKind.info,
                  title: 'Main admin permission required',
                  message: 'Only the Main Admin can add or remove system admins.',
                ),
                const SizedBox(height: AppSpace.s16),
              ],
              ...switch (adminsAsync) {
                AsyncData(:final value) => [
                    SectionLabel('Admins (${value.length})'),
                    const SizedBox(height: AppSpace.s12),
                    for (final a in value) ...[
                      AppCard(
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: a.isMainAdmin ? AppColors.brandTint : AppColors.bgApp,
                                borderRadius: BorderRadius.circular(AppRadius.md),
                              ),
                              child: Icon(
                                a.isMainAdmin ? Icons.verified_user_rounded : Icons.admin_panel_settings_outlined,
                                color: a.isMainAdmin ? AppColors.brand : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: AppSpace.s12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: Text(a.name, style: AppText.bodyStrong)),
                                      StatusPill(
                                        label: a.isMainAdmin ? 'Main Admin' : 'Admin',
                                        tone: a.isMainAdmin ? StatusPillTone.brand : StatusPillTone.neutral,
                                        showDot: false,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpace.s4),
                                  Text(a.email, style: AppText.caption),
                                ],
                              ),
                            ),
                            if (isMainAdmin && !a.isMainAdmin && a.id != me?.id)
                              IconButton(
                                tooltip: 'Remove admin',
                                onPressed: () => _removeAdmin(context, ref, a),
                                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpace.s12),
                    ],
                  ],
                AsyncError(:final error) => [
                    InlineBanner(
                      kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                      title: "Couldn't load admins",
                      message: error is ApiException ? error.message : 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(adminAdminsProvider),
                    ),
                  ],
                _ => [const SkeletonLoader(rows: 3, label: 'Loading admins')],
              },
            ],
          ),
        ),
      ),
    );
  }
}

class _AddAdminSheet extends ConsumerStatefulWidget {
  const _AddAdminSheet();

  @override
  ConsumerState<_AddAdminSheet> createState() => _AddAdminSheetState();
}

class _AddAdminSheetState extends ConsumerState<_AddAdminSheet> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _saving = false;
  bool _submitted = false;
  ApiException? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? get _passwordError {
    if (!_submitted || _password.text.isEmpty) return null;
    return validateNewPassword(_password.text);
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (validateName(_name.text) != null || validateEmail(_email.text) != null || _passwordError != null) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(adminRepoProvider).addAdmin(name: _name.text, email: _email.text, password: _password.text);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, bottom + AppSpace.s24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Add another admin', style: AppText.title),
            const SizedBox(height: AppSpace.s4),
            const Text(
              'Only the Main Admin can add admins. Existing users keep their current password.',
              style: AppText.caption,
            ),
            const SizedBox(height: AppSpace.s16),
            if (_error != null) ...[
              InlineBanner(kind: BannerKind.error, title: "Couldn't add admin", message: _error!.message),
              const SizedBox(height: AppSpace.s12),
            ],
            LabeledField(
              label: 'Full name',
              controller: _name,
              errorText: _submitted ? (validateName(_name.text) ?? _error?.fieldErrors['name']) : null,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s12),
            LabeledField(
              label: 'Email',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              errorText: _submitted ? (validateEmail(_email.text) ?? _error?.fieldErrors['email']) : null,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s12),
            PasswordField(
              label: 'Password (for new accounts)',
              controller: _password,
              newPassword: true,
              helper: 'Required only if this email has no Firebase account yet',
              errorText: _passwordError ?? _error?.fieldErrors['password'],
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s20),
            PrimaryButton(label: 'Add admin', loading: _saving, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

