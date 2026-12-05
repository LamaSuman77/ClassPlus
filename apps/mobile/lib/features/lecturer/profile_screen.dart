import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/uploads/image_uploader.dart';
import '../../widgets/common.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/secondary_button.dart';
import '../auth/auth_controller.dart';
import 'dialogs.dart';

/// Profile tab: photo, name, email and log out.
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
              subtitle: 'Shown to you in the app',
              onTap: _busy ? null : _changePhoto,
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
