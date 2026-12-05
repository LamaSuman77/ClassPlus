import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/labeled_field.dart';
import '../../widgets/live_badge.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/validators.dart';
import '../lecturer/dialogs.dart';
import 'admin_repository.dart';

/// Admin teacher management: search, create, edit/save/update, enable/disable, and delete teachers.
class AdminTeachersScreen extends ConsumerStatefulWidget {
  const AdminTeachersScreen({super.key});

  @override
  ConsumerState<AdminTeachersScreen> createState() => _AdminTeachersScreenState();
}

class _AdminTeachersScreenState extends ConsumerState<AdminTeachersScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openEditor({AdminTeacherItem? existing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TeacherEditorSheet(existing: existing),
    );
    if (saved == true) {
      ref.invalidate(adminTeachersProvider);
      ref.invalidate(adminOverviewProvider);
      if (mounted) showInfo(context, existing == null ? 'Teacher created' : 'Teacher updated');
    }
  }

  Future<void> _delete(AdminTeacherItem t) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete teacher?',
      message:
          'Delete ${t.name} (${t.email}) and all ${t.presentationsCount} presentations, sessions, and their login ID? This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(adminRepoProvider).deleteTeacher(t.id);
      ref.invalidate(adminTeachersProvider);
      ref.invalidate(adminOverviewProvider);
      if (mounted) showInfo(context, '${t.name} deleted');
    } on ApiException catch (e) {
      if (mounted) showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teachersAsync = ref.watch(adminTeachersProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(adminTeachersProvider);
            await ref.read(adminTeachersProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(header: true, child: const Text('Teachers', style: AppText.titleLarge)),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('admin-add-teacher'),
                    onPressed: () => _openEditor(),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Add teacher'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search teachers by name or email',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: AppSpace.s16),
              ...switch (teachersAsync) {
                AsyncData(:final value) => _list(value),
                AsyncError(:final error) => [
                    InlineBanner(
                      kind: error is ApiException && error.isNetwork ? BannerKind.offline : BannerKind.error,
                      title: "Couldn't load teachers",
                      message: error is ApiException ? error.message : 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      onAction: () => ref.invalidate(adminTeachersProvider),
                    ),
                  ],
                _ => [const SkeletonLoader(rows: 4, label: 'Loading teachers')],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _list(List<AdminTeacherItem> all) {
    final filtered = _query.isEmpty
        ? all
        : all.where((t) => t.name.toLowerCase().contains(_query) || t.email.toLowerCase().contains(_query)).toList();

    if (filtered.isEmpty) {
      return [
        EmptyState(
          icon: Icons.school_outlined,
          title: all.isEmpty ? 'No teachers yet' : 'No matching teachers',
          message: all.isEmpty ? 'Tap "Add teacher" to create a teacher login ID.' : 'Try a different name or email.',
        ),
      ];
    }

    return [
      SectionLabel('Teacher accounts (${filtered.length})'),
      const SizedBox(height: AppSpace.s12),
      for (final t in filtered) ...[
        AppCard(
          onTap: () => _openEditor(existing: t),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LecturerAvatar(name: t.name, url: t.avatarUrl, size: 44),
              const SizedBox(width: AppSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(t.name, style: AppText.bodyStrong)),
                        if (t.disabled)
                          const StatusPill(label: 'Disabled', tone: StatusPillTone.danger, showDot: false)
                        else if (t.activeSessionsCount > 0)
                          const StatusPill(label: 'In session', tone: StatusPillTone.success, showDot: false)
                        else
                          const StatusPill(label: 'Active', tone: StatusPillTone.brand, showDot: false),
                      ],
                    ),
                    const SizedBox(height: AppSpace.s4),
                    Text(t.email, style: AppText.caption),
                    const SizedBox(height: AppSpace.s4),
                    Text(
                      '${t.presentationsCount} presentations · ${t.hasLoginId ? 'Login ID active' : 'No login ID'}',
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Teacher actions',
                onSelected: (action) {
                  if (action == 'edit') _openEditor(existing: t);
                  if (action == 'delete') _delete(t);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit / Update')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete teacher', style: TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s12),
      ],
    ];
  }
}

class _TeacherEditorSheet extends ConsumerStatefulWidget {
  const _TeacherEditorSheet({this.existing});
  final AdminTeacherItem? existing;

  @override
  ConsumerState<_TeacherEditorSheet> createState() => _TeacherEditorSheetState();
}

class _TeacherEditorSheetState extends ConsumerState<_TeacherEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  final _password = TextEditingController();
  late bool _disabled;
  bool _saving = false;
  bool _submitted = false;
  ApiException? _error;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _email = TextEditingController(text: widget.existing?.email ?? '');
    _disabled = widget.existing?.disabled ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? get _passwordError {
    if (!_submitted) return null;
    if (_isEdit && _password.text.isEmpty) return null;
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
      final repo = ref.read(adminRepoProvider);
      if (_isEdit) {
        await repo.updateTeacher(
          widget.existing!.id,
          name: _name.text,
          email: _email.text,
          password: _password.text.isEmpty ? null : _password.text,
          disabled: _disabled,
        );
      } else {
        await repo.createTeacher(name: _name.text, email: _email.text, password: _password.text);
      }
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
            Text(_isEdit ? 'Edit teacher' : 'Add teacher', style: AppText.title),
            const SizedBox(height: AppSpace.s16),
            if (_error != null) ...[
              InlineBanner(kind: BannerKind.error, title: "Couldn't save teacher", message: _error!.message),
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
              label: 'Email (login ID)',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              errorText: _submitted ? (validateEmail(_email.text) ?? _error?.fieldErrors['email']) : null,
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            const SizedBox(height: AppSpace.s12),
            PasswordField(
              label: _isEdit ? 'New password (optional)' : 'Password',
              controller: _password,
              newPassword: true,
              helper: _isEdit ? 'Leave blank to keep the current password' : 'At least 8 characters',
              errorText: _passwordError ?? _error?.fieldErrors['password'],
              enabled: !_saving,
              onChanged: (_) => _submitted ? setState(() {}) : null,
            ),
            if (_isEdit) ...[
              const SizedBox(height: AppSpace.s12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow sign-in', style: AppText.bodyStrong),
                subtitle: Text(_disabled ? 'Login is disabled' : 'Teacher can log in', style: AppText.caption),
                value: !_disabled,
                onChanged: _saving ? null : (v) => setState(() => _disabled = !v),
              ),
            ],
            const SizedBox(height: AppSpace.s20),
            PrimaryButton(
              label: _isEdit ? 'Save changes' : 'Create teacher',
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

