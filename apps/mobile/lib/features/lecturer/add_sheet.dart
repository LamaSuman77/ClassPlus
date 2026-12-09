import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'dialogs.dart';
import 'lecturer_repository.dart';
import 'presentations_controller.dart';

enum _AddAction { createPresentation, addSlides, uploadImages }

/// Opens the teacher "Add" action sheet: Create presentation, Add slides, Upload presentation images.
Future<void> showAddActionSheet(BuildContext context, WidgetRef ref) async {
  final action = await showModalBottomSheet<_AddAction>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, AppSpace.s8),
            child: Align(alignment: Alignment.centerLeft, child: Text('Create & add', style: AppText.title)),
          ),
          ListTile(
            key: const ValueKey('add-create-presentation'),
            leading: const Icon(Icons.slideshow_outlined, color: AppColors.brand),
            title: const Text('Create presentation', style: AppText.bodyStrong),
            subtitle: const Text('Start a new deck of poll or quiz slides', style: AppText.caption),
            onTap: () => Navigator.pop(ctx, _AddAction.createPresentation),
          ),
          ListTile(
            key: const ValueKey('add-slides'),
            leading: const Icon(Icons.add_box_outlined, color: AppColors.brand),
            title: const Text('Add slides', style: AppText.bodyStrong),
            subtitle: const Text('Add a poll or quiz slide to a presentation', style: AppText.caption),
            onTap: () => Navigator.pop(ctx, _AddAction.addSlides),
          ),
          ListTile(
            key: const ValueKey('add-upload-images'),
            leading: const Icon(Icons.add_photo_alternate_outlined, color: AppColors.brand),
            title: const Text('Upload presentation images', style: AppText.bodyStrong),
            subtitle: const Text('Open a slide editor to attach or update an image', style: AppText.caption),
            onTap: () => Navigator.pop(ctx, _AddAction.uploadImages),
          ),
          const SizedBox(height: AppSpace.s8),
        ],
      ),
    ),
  );

  if (action == null || !context.mounted) return;
  switch (action) {
    case _AddAction.createPresentation:
      await _createPresentation(context, ref);
    case _AddAction.addSlides:
      await _addSlides(context, ref);
    case _AddAction.uploadImages:
      await _uploadImages(context, ref);
  }
}

Future<String?> _createPresentation(BuildContext context, WidgetRef ref) async {
  final title = await showTextInputDialog(
    context,
    title: 'New presentation',
    label: 'Title',
    hint: 'e.g. POP Lecture 4: Loops',
    confirmLabel: 'Create',
  );
  if (title == null || !context.mounted) return null;
  try {
    final p = await ref.read(presentationsProvider.notifier).create(title);
    if (context.mounted) context.push('/lecturer/presentations/${p.id}');
    return p.id;
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return null;
  }
}

Future<PresentationSummary?> _pickPresentation(BuildContext context, WidgetRef ref, {required String emptyHint}) async {
  List<PresentationSummary> list;
  try {
    list = await ref.read(presentationsProvider.future);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return null;
  }
  if (!context.mounted) return null;
  if (list.isEmpty) {
    showInfo(context, emptyHint);
    await _createPresentation(context, ref);
    return null;
  }
  if (list.length == 1) return list.first;

  return showModalBottomSheet<PresentationSummary>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.55),
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, AppSpace.s8),
              child: Text('Choose presentation', style: AppText.title),
            ),
            for (final p in list)
              ListTile(
                leading: const Icon(Icons.slideshow_outlined, color: AppColors.brand),
                title: Text(p.title, style: AppText.bodyStrong),
                subtitle: Text('${p.slideCount} slides', style: AppText.caption),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _addSlides(BuildContext context, WidgetRef ref) async {
  final pres = await _pickPresentation(
    context,
    ref,
    emptyHint: 'Create a presentation first to add slides.',
  );
  if (pres == null || !context.mounted) return;
  context.push('/lecturer/presentations/${pres.id}/slides/new?type=POLL');
}

Future<void> _uploadImages(BuildContext context, WidgetRef ref) async {
  final pres = await _pickPresentation(
    context,
    ref,
    emptyHint: 'Create a presentation first to upload slide images.',
  );
  if (pres == null || !context.mounted) return;

  Presentation detail;
  try {
    detail = await ref.read(lecturerRepositoryProvider).getPresentation(pres.id);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return;
  }
  if (!context.mounted) return;

  if (detail.slides.isEmpty) {
    context.push('/lecturer/presentations/${pres.id}/slides/new?type=POLL');
    return;
  }
  if (detail.slides.length == 1) {
    context.push('/lecturer/presentations/${pres.id}/slides/${detail.slides.first.id}');
    return;
  }

  final slide = await showModalBottomSheet<Slide>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.55),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, AppSpace.s8),
              child: Text('Choose slide in ${detail.title}', style: AppText.title),
            ),
            for (final (i, s) in detail.slides.indexed)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppColors.brandTint,
                  foregroundColor: AppColors.brand,
                  child: Text('${i + 1}'),
                ),
                title: Text(s.question, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyStrong),
                subtitle: Text(s.imageUrl == null ? 'No image attached' : 'Has image', style: AppText.caption),
                onTap: () => Navigator.pop(ctx, s),
              ),
          ],
        ),
      ),
    ),
  );

  if (slide != null && context.mounted) {
    context.push('/lecturer/presentations/${pres.id}/slides/${slide.id}');
  }
}
