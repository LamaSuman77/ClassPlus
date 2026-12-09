import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/uploads/image_uploader.dart';
import '../../widgets/common.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/labeled_field.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/secondary_button.dart';
import '../auth/auth_controller.dart';
import '../auth/validators.dart';
import 'dialogs.dart';

/// Profile tab: photo, name, email, edit profile, change password, and log out.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _busy = false;

  Future<void> _changePhoto() async {
    final hasPhoto = ref.read(authControllerProvider).lecturer?.avatarUrl != null;
    final action = await showImageSourceSheet(context, canRemove: hasPhoto, removeLabel: 'Remove photo');
    if (action == null || !mounted) return;
    final auth = ref.read(authControllerProvider.notifier);
    try {
      if (action == ImageAction.remove) {
        setState(() => _busy = true);
        await auth.updateAvatar(null);
        return;
      }
      final file = await pickImage(sourceFor(action), maxSide: 512);
      if (file == null || !mounted) return;
      setState(() => _busy = true);
      final url = await ref
          .read(imageUploaderProvider)
          .upload(UploadKind.avatar, bytes: await file.readAsBytes(), filename: file.name);
      await auth.updateAvatar(url);
    } on ApiException catch (e) {
      if (mounted) showError(context, e.message);
    } catch (_) {
      if (mounted) showError(context, "Couldn't load the selected photo. Please try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editProfile() async {
    final currentName = ref.read(authControllerProvider).lecturer?.name ?? '';
    final updated = await showTextInputDialog(
      context,
      title: 'Edit profile',
      label: 'Full name',
      initial: currentName,
      confirmLabel: 'Save',
      maxLength: 100,
    );
    if (updated == null || updated == currentName || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).updateName(updated);
      if (mounted) showInfo(context, 'Profile updated');
    } on ApiException catch (e) {
      if (mounted) showError(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final auth = ref.read(authControllerProvider.notifier);
    if (!auth.canChangePassword) {
      showInfo(context, 'This account signs in with Google, so its password is managed by Google.');
      return;
    }
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ChangePasswordSheet(),
    );
    if (changed == true && mounted) {
      showInfo(context, 'Password updated');
    }
  }

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You can log back in any time.',
      confirmLabel: 'Log out',
    );
    if (!ok || !mounted) return;
    await ref.read(authControllerProvider.notifier).logout();
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final lecturer = ref.watch(authControllerProvider).lecturer;
    final hasPhoto = lecturer?.avatarUrl != null;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.s16),
          children: [
            Semantics(header: true, child: const Text('Profile', style: AppText.titleLarge)),
            const SizedBox(height: AppSpace.s20),
            AppCard(
              padding: const EdgeInsets.all(AppSpace.s20),
              child: Column(
                children: [
                  Semantics(
                    button: true,
                    label: hasPhoto ? 'Change profile photo' : 'Add profile photo',
                    excludeSemantics: true,
                    child: InkWell(
                      key: const ValueKey('profile-avatar'),
                      customBorder: const CircleBorder(),
                      onTap: _busy ? null : _changePhoto,
                      child: LecturerAvatar(
                        name: lecturer?.name ?? '',
                        url: lecturer?.avatarUrl,
                        size: 88,
                        busy: _busy,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.s12),
                  Text(lecturer?.name ?? '', style: AppText.title, textAlign: TextAlign.center),
                  const SizedBox(height: AppSpace.s4),
                  Text(lecturer?.email ?? '', style: AppText.bodySecondary, textAlign: TextAlign.center),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s12),
            ListRowCard(
              key: const ValueKey('profile-photo'),
              icon: Icons.photo_camera_outlined,
              title: hasPhoto ? 'Change profile photo' : 'Add profile photo',
              subtitle: 'Shown on your dashboard and profile',
              onTap: _busy ? null : _changePhoto,
            ),
            const SizedBox(height: AppSpace.s12),
            ListRowCard(
              key: const ValueKey('profile-edit'),
              icon: Icons.edit_outlined,
              title: 'Edit profile',
              subtitle: 'Update your full name',
              onTap: _busy ? null : _editProfile,
            ),
            const SizedBox(height: AppSpace.s12),
            ListRowCard(
              key: const ValueKey('profile-change-password'),
              icon: Icons.lock_outline_rounded,
              title: 'Change password',
              subtitle: 'Update your login password',
              onTap: _busy ? null : _changePassword,
            ),
            const SizedBox(height: AppSpace.s24),
            SecondaryButton(
              key: const ValueKey('logout'),
              label: 'Log out',
              icon: Icons.logout_rounded,
              tone: SecondaryButtonTone.danger,
              onPressed: _busy ? null : _logout,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChangePasswordSheet extends ConsumerStatefulWidget {
  const _ChangePasswordSheet();

  @override
  ConsumerState<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends ConsumerState<_ChangePasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  bool _submitted = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? get _currentError => _submitted && _current.text.isEmpty ? 'Enter your current password' : null;
  String? get _nextError => _submitted ? validateNewPassword(_next.text) : null;
  String? get _confirmError =>
      _submitted && _confirm.text != _next.text ? 'Passwords do not match' : null;

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_currentError != null || _nextError != null || _confirmError != null) return;
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).changePassword(
            currentPassword: _current.text,
            newPassword: _next.text,
          );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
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
            const Text('Change password', style: AppText.title),
            const SizedBox(height: AppSpace.s16),
            if (_error != null) ...[
              InlineBanner(kind: BannerKind.error, title: "Couldn't change password", message: _error!),
              const SizedBox(height: AppSpace.s12),
            ],
            PasswordField(
              label: 'Current password',
              controller: _current,
              errorText: _currentError,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s12),
            PasswordField(
              label: 'New password',
              controller: _next,
              newPassword: true,
              helper: 'At least 8 characters',
              errorText: _nextError,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s12),
            PasswordField(
              label: 'Confirm new password',
              controller: _confirm,
              newPassword: true,
              errorText: _confirmError,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s20),
            PrimaryButton(label: 'Update password', loading: _saving, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
