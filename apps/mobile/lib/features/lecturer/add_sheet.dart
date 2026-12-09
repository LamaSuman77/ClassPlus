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

enum _AddAction { createPresentation, addSlidesAndImages }

enum _SlideImageChoice { newPoll, newQuiz, newWithImage, openDeck }

/// Opens the teacher "Add" action sheet: Create presentation, Add slides & presentation images.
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
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: const Icon(Icons.slideshow_outlined, color: AppColors.brand),
            ),
            title: const Text('Create presentation', style: AppText.bodyStrong),
            subtitle: const Text('Start a new deck of poll or quiz slides', style: AppText.caption),
            onTap: () => Navigator.pop(ctx, _AddAction.createPresentation),
          ),
          ListTile(
            key: const ValueKey('add-slides-images'),
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: const Icon(Icons.add_photo_alternate_outlined, color: AppColors.brand),
            ),
            title: const Text('Add slides & presentation images', style: AppText.bodyStrong),
            subtitle: const Text('Add poll or quiz slides, or upload slide images', style: AppText.caption),
            onTap: () => Navigator.pop(ctx, _AddAction.addSlidesAndImages),
          ),
          const SizedBox(height: AppSpace.s8),
        ],
      ),
    ),
  );

  if (action == null || !context.mounted) return;
  switch (action) {
    case _AddAction.createPresentation:
      final p = await _createPresentation(context, ref);
      if (p != null && context.mounted) {
        context.push('/lecturer/presentations/${p.id}');
      }
    case _AddAction.addSlidesAndImages:
      await _addSlidesAndImages(context, ref);
  }
}

Future<PresentationSummary?> _createPresentation(BuildContext context, WidgetRef ref) async {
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
    return PresentationSummary(id: p.id, title: p.title, slideCount: p.slides.length);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return null;
  }
}

Future<PresentationSummary?> _pickPresentation(BuildContext context, WidgetRef ref) async {
  List<PresentationSummary> list;
  try {
    list = await ref.read(presentationsProvider.future);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return null;
  }
  if (!context.mounted) return null;
  if (list.isEmpty) {
    showInfo(context, 'Create a presentation first to add slides or images.');
    return _createPresentation(context, ref);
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

Future<void> _addSlidesAndImages(BuildContext context, WidgetRef ref) async {
  final pres = await _pickPresentation(context, ref);
  if (pres == null || !context.mounted) return;

  Presentation detail;
  try {
    detail = await ref.read(lecturerRepositoryProvider).getPresentation(pres.id);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e.message);
    return;
  }
  if (!context.mounted) return;

  final atLimit = detail.slides.length >= maxSlidesPerPresentation;
  Slide? selectedSlide;
  final choice = await showModalBottomSheet<_SlideImageChoice>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, AppSpace.s8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(detail.title, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          '${detail.slides.length}/$maxSlidesPerPresentation slides · Add slides or upload images',
                          style: AppText.caption,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, _SlideImageChoice.openDeck),
                    child: const Text('Open deck'),
                  ),
                ],
              ),
            ),
            ListTile(
              key: const ValueKey('add-new-poll-slide'),
              enabled: !atLimit,
              leading: const Icon(Icons.poll_outlined, color: AppColors.brand),
              title: const Text('Add Poll slides', style: AppText.bodyStrong),
              subtitle: Text(
                atLimit
                    ? 'Limit of $maxSlidesPerPresentation slides reached'
                    : 'Add one or more polls with optional slide images',
                style: AppText.caption,
              ),
              onTap: atLimit ? null : () => Navigator.pop(ctx, _SlideImageChoice.newPoll),
            ),
            ListTile(
              key: const ValueKey('add-new-quiz-slide'),
              enabled: !atLimit,
              leading: const Icon(Icons.quiz_outlined, color: AppColors.brand),
              title: const Text('Add Quiz slides', style: AppText.bodyStrong),
              subtitle: Text(
                atLimit
                    ? 'Limit of $maxSlidesPerPresentation slides reached'
                    : 'Add one or more quiz questions & optional images',
                style: AppText.caption,
              ),
              onTap: atLimit ? null : () => Navigator.pop(ctx, _SlideImageChoice.newQuiz),
            ),
            ListTile(
              key: const ValueKey('add-new-image-slide'),
              enabled: !atLimit,
              leading: const Icon(Icons.add_photo_alternate_outlined, color: AppColors.brand),
              title: const Text('New slide with image', style: AppText.bodyStrong),
              subtitle: Text(
                atLimit
                    ? 'Limit of $maxSlidesPerPresentation slides reached'
                    : 'Pick & upload an image for a new slide',
                style: AppText.caption,
              ),
              onTap: atLimit ? null : () => Navigator.pop(ctx, _SlideImageChoice.newWithImage),
            ),
            if (detail.slides.isNotEmpty) ...[
              const Divider(height: AppSpace.s24),
              const Padding(
                padding: EdgeInsets.fromLTRB(AppSpace.s16, 0, AppSpace.s16, AppSpace.s4),
                child: Text('Upload image to existing slide', style: AppText.overline),
              ),
              for (final (i, s) in detail.slides.indexed)
                ListTile(
                  key: ValueKey('add-existing-slide-${s.id}'),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.brandTint,
                    foregroundColor: AppColors.brand,
                    child: Text('${i + 1}'),
                  ),
                  title: Text(s.question, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyStrong),
                  subtitle: Text(
                    s.imageUrl == null ? 'No image attached — tap to upload' : 'Has image — tap to replace or edit',
                    style: AppText.caption,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
                  onTap: () {
                    selectedSlide = s;
                    Navigator.pop(ctx);
                  },
                ),
            ],
            const SizedBox(height: AppSpace.s8),
          ],
        ),
      ),
    ),
  );

  if (!context.mounted) return;
  bool? saved;
  if (selectedSlide != null) {
    final s = selectedSlide!;
    final pickQuery = s.imageUrl == null ? '?pickImage=1' : '';
    saved = await context.push<bool>('/lecturer/presentations/${pres.id}/slides/${s.id}$pickQuery');
  } else if (choice == _SlideImageChoice.newPoll) {
    saved = await context.push<bool>('/lecturer/presentations/${pres.id}/slides/new?type=POLL');
  } else if (choice == _SlideImageChoice.newQuiz) {
    saved = await context.push<bool>('/lecturer/presentations/${pres.id}/slides/new?type=QUIZ');
  } else if (choice == _SlideImageChoice.newWithImage) {
    saved = await context.push<bool>('/lecturer/presentations/${pres.id}/slides/new?type=POLL&pickImage=1');
  } else if (choice == _SlideImageChoice.openDeck) {
    await context.push('/lecturer/presentations/${pres.id}');
    ref.invalidate(presentationsProvider);
    ref.invalidate(presentationProvider(pres.id));
    return;
  }

  if (saved == true) {
    ref.invalidate(presentationProvider(pres.id));
    ref.invalidate(presentationsProvider);
    if (context.mounted) showInfo(context, 'Slide saved to ${detail.title}');
  }
}
