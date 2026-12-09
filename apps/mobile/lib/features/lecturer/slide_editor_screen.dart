import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/uploads/image_uploader.dart';
import '../../widgets/common.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/skeleton_loader.dart';
import 'dialogs.dart';
import 'lecturer_repository.dart';
import 'presentations_controller.dart';

const _minOptions = 2;
const _maxOptions = 6;

class _OptionField {
  _OptionField({this.id, String label = '', this.isCorrect = false}) : controller = TextEditingController(text: label);
  final String? id;
  final TextEditingController controller;
  bool isCorrect;
}

class _SlideDraftForm {
  _SlideDraftForm({
    required this.type,
    String question = '',
    this.imageUrl,
    List<_OptionField>? options,
  })  : question = TextEditingController(text: question),
        options = options ?? [_OptionField(), _OptionField()];

  SlideType type;
  final TextEditingController question;
  final List<_OptionField> options;
  String? imageUrl;
  bool uploading = false;
  double? uploadProgress;
  String? imageError;

  String? get questionError => question.text.trim().isEmpty ? 'Enter a question' : null;

  String? optionError(int i) {
    final label = options[i].controller.text.trim();
    if (label.isEmpty) return 'Enter option ${i + 1}';
    final dup = options.take(i).any((o) => o.controller.text.trim().toLowerCase() == label.toLowerCase());
    return dup ? 'Options must be different' : null;
  }

  String? get correctError =>
      type == SlideType.quiz && options.where((o) => o.isCorrect).length != 1 ? 'Mark the correct answer' : null;

  bool get valid =>
      questionError == null && correctError == null && List.generate(options.length, optionError).every((e) => e == null);

  SlideDraft toDraft() => SlideDraft(
        type: type,
        question: question.text,
        imageUrl: imageUrl,
        options: [for (final o in options) (id: o.id, label: o.controller.text, isCorrect: o.isCorrect)],
      );

  void dispose() {
    question.dispose();
    for (final o in options) {
      o.controller.dispose();
    }
  }
}

/// Create one or more poll/quiz slides (up to 50 total per presentation), or edit an existing slide.
class SlideEditorScreen extends ConsumerStatefulWidget {
  const SlideEditorScreen({
    super.key,
    required this.presentationId,
    this.slideId,
    this.initialType = SlideType.poll,
    this.autoPickImage = false,
  });

  final String presentationId;
  final String? slideId;
  final SlideType initialType;
  final bool autoPickImage;

  @override
  ConsumerState<SlideEditorScreen> createState() => _SlideEditorScreenState();
}

class _SlideEditorScreenState extends ConsumerState<SlideEditorScreen> {
  final List<_SlideDraftForm> _drafts = [];
  int _activeIndex = 0;
  bool _loaded = false;
  bool _autoPicked = false;
  bool _saving = false;
  bool _submitted = false;
  String? _serverError;
  int _existingCount = 0;
  int _slideNumber = 0;
  int _slideTotal = 0;

  bool get _isNew => widget.slideId == null;
  _SlideDraftForm get _current => _drafts[_activeIndex];
  bool get _canAddMore => _isNew && (_existingCount + _drafts.length) < maxSlidesPerPresentation;
  bool get _anyUploading => _drafts.any((d) => d.uploading);

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      _drafts.add(_SlideDraftForm(type: widget.initialType));
      _loaded = true;
      if (widget.autoPickImage) {
        _autoPicked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _changeImage();
        });
      }
    }
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  void _hydrate(Presentation p) {
    _existingCount = p.slides.length;
    if (_loaded) return;
    final index = p.slides.indexWhere((s) => s.id == widget.slideId);
    _slideTotal = p.slides.length;
    _slideNumber = index + 1;
    if (index < 0) return;
    final s = p.slides[index];
    _drafts.add(
      _SlideDraftForm(
        type: s.type,
        question: s.question,
        imageUrl: s.imageUrl,
        options: [for (final o in s.options) _OptionField(id: o.id, label: o.label, isCorrect: o.isCorrect)],
      ),
    );
    _loaded = true;
    if (widget.autoPickImage && !_autoPicked) {
      _autoPicked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _changeImage();
      });
    }
  }

  void _addAnotherSlide() {
    if (!_canAddMore) {
      showInfo(context, 'A presentation can have at most $maxSlidesPerPresentation slides.');
      return;
    }
    setState(() {
      _serverError = null;
      _drafts.add(_SlideDraftForm(type: _current.type));
      _activeIndex = _drafts.length - 1;
    });
  }

  void _removeDraft(int index) {
    if (_drafts.length <= 1) return;
    setState(() {
      final removed = _drafts.removeAt(index);
      removed.dispose();
      if (_activeIndex >= _drafts.length) _activeIndex = _drafts.length - 1;
    });
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _serverError = null;
    });
    final invalidIndex = _drafts.indexWhere((d) => !d.valid);
    if (invalidIndex >= 0) {
      setState(() => _activeIndex = invalidIndex);
      return;
    }
    if (_isNew && _existingCount + _drafts.length > maxSlidesPerPresentation) {
      setState(() {
        _serverError = 'A presentation can have at most $maxSlidesPerPresentation slides.';
      });
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(lecturerRepositoryProvider);
    try {
      if (_isNew) {
        await repo.createSlidesBatch(
          widget.presentationId,
          [for (final d in _drafts) d.toDraft()],
        );
      } else {
        await repo.updateSlide(widget.slideId!, _current.toDraft());
      }
      if (mounted) {
        if (context.canPop()) {
          context.pop(true);
        } else {
          context.go('/lecturer/presentations/${widget.presentationId}');
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _serverError = e.code == 'SESSION_ACTIVE'
              ? 'This presentation is live. End the session before editing.'
              : (e.fieldErrors.values.isNotEmpty ? e.fieldErrors.values.first : e.message);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeImage() async {
    final draft = _current;
    final action = await showImageSourceSheet(context, canRemove: draft.imageUrl != null);
    if (action == null || !mounted) return;
    if (action == ImageAction.remove) {
      setState(() {
        draft.imageUrl = null;
        draft.imageError = null;
      });
      return;
    }
    final file = await pickImage(sourceFor(action));
    if (file == null || !mounted) return;
    setState(() {
      draft.uploading = true;
      draft.uploadProgress = null;
      draft.imageError = null;
    });
    try {
      final url = await ref.read(imageUploaderProvider).upload(
            UploadKind.slide,
            bytes: await file.readAsBytes(),
            filename: file.name,
            onProgress: (p) => mounted ? setState(() => draft.uploadProgress = p) : null,
          );
      if (mounted) setState(() => draft.imageUrl = url);
    } on ApiException catch (e) {
      if (mounted) setState(() => draft.imageError = e.message);
    } finally {
      if (mounted) setState(() => draft.uploading = false);
    }
  }

  Widget _imageSection() {
    final draft = _current;
    final Widget body;
    if (draft.uploading) {
      body = Semantics(
        liveRegion: true,
        label: 'Uploading image',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: draft.uploadProgress, minHeight: 6, borderRadius: BorderRadius.circular(3)),
            const SizedBox(height: AppSpace.s8),
            Text(
              draft.uploadProgress == null ? 'Uploading…' : 'Uploading… ${(draft.uploadProgress! * 100).round()}%',
              style: AppText.caption,
            ),
          ],
        ),
      );
    } else if (draft.imageUrl != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SlideImage(draft.imageUrl!, maxHeight: 180),
          const SizedBox(height: AppSpace.s4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                key: const ValueKey('image-change'),
                onPressed: _changeImage,
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Replace'),
                style: TextButton.styleFrom(minimumSize: const Size(44, 48), textStyle: AppText.label),
              ),
              TextButton.icon(
                key: const ValueKey('image-remove'),
                onPressed: () => setState(() => draft.imageUrl = null),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 48),
                  textStyle: AppText.label,
                  foregroundColor: AppColors.danger,
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      body = OutlinedButton.icon(
        key: const ValueKey('image-add'),
        onPressed: _changeImage,
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: const Text('Add image'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), textStyle: AppText.label),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Image (optional)'),
        const SizedBox(height: AppSpace.s8),
        body,
        if (draft.imageError != null) ...[
          const SizedBox(height: AppSpace.s8),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                const SizedBox(width: AppSpace.s8),
                Expanded(child: Text(draft.imageError!, style: AppText.label.copyWith(color: AppColors.danger))),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _setType(SlideType t) {
    setState(() {
      _current.type = t;
      if (t == SlideType.poll) {
        for (final o in _current.options) {
          o.isCorrect = false;
        }
      }
    });
  }

  void _addOption() {
    if (_current.options.length >= _maxOptions) return;
    setState(() => _current.options.add(_OptionField()));
  }

  void _removeOption(int i) {
    if (_current.options.length <= _minOptions) return;
    setState(() => _current.options.removeAt(i).controller.dispose());
  }

  void _markCorrect(int i) => setState(() {
        for (var j = 0; j < _current.options.length; j++) {
          _current.options[j].isCorrect = j == i;
        }
      });

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(presentationProvider(widget.presentationId));
    final p = async.value;
    if (p != null) _hydrate(p);

    final totalPlanned = _existingCount + _drafts.length;
    final title = _isNew ? 'Add ${_drafts.length > 1 ? '${_drafts.length} slides' : _current.type.label.toLowerCase()}' : 'Edit ${_current.type.label.toLowerCase()}';
    final subtitle = _isNew
        ? 'Slide ${_activeIndex + 1} of ${_drafts.length} · $totalPlanned/$maxSlidesPerPresentation slides'
        : (_slideTotal > 0 ? 'Slide $_slideNumber of $_slideTotal' : null);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: title,
              subtitle: subtitle,
              leadingIcon: Icons.close_rounded,
              leadingLabel: 'Close without saving',
              onLeading: () => context.pop(false),
              trailing: _isNew
                  ? IconButton.filledTonal(
                      key: const ValueKey('add-slide-plus'),
                      tooltip: 'Add another slide',
                      onPressed: _canAddMore ? _addAnotherSlide : null,
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.brandTint,
                        foregroundColor: AppColors.brand,
                      ),
                      icon: const Icon(Icons.add_rounded),
                    )
                  : null,
            ),
            Expanded(
              child: !_loaded
                  ? (async.hasError
                      ? Padding(
                          padding: const EdgeInsets.all(AppSpace.s16),
                          child: InlineBanner(
                            title: "Couldn't load this slide",
                            actionLabel: 'Retry',
                            onAction: () => ref.invalidate(presentationProvider(widget.presentationId)),
                          ),
                        )
                      : const Padding(padding: EdgeInsets.all(AppSpace.s16), child: SkeletonLoader(rows: 4)))
                  : _form(),
            ),
            if (_loaded)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpace.s16, AppSpace.s8, AppSpace.s16, AppSpace.s16),
                child: PrimaryButton(
                  key: const ValueKey('save-slide'),
                  label: _isNew && _drafts.length > 1 ? 'Save ${_drafts.length} slides' : 'Save slide',
                  loading: _saving,
                  loadingLabel: 'Saving…',
                  onPressed: _anyUploading ? null : _save,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _slideQueueBar() {
    final totalPlanned = _existingCount + _drafts.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Slides to add ($totalPlanned/$maxSlidesPerPresentation total in deck)',
                style: AppText.caption,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s8),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < _drafts.length; i++) ...[
                _SlidePill(
                  index: i,
                  selected: i == _activeIndex,
                  hasError: _submitted && !_drafts[i].valid,
                  canRemove: _drafts.length > 1,
                  onTap: () => setState(() => _activeIndex = i),
                  onRemove: () => _removeDraft(i),
                ),
                const SizedBox(width: AppSpace.s8),
              ],
              ActionChip(
                key: const ValueKey('add-another-slide'),
                avatar: Icon(Icons.add_rounded, size: 18, color: _canAddMore ? AppColors.brand : AppColors.textSecondary),
                label: Text(
                  _canAddMore ? 'Add slide' : 'Max $maxSlidesPerPresentation',
                  style: AppText.label.copyWith(color: _canAddMore ? AppColors.brand : AppColors.textSecondary),
                ),
                backgroundColor: AppColors.brandTint,
                side: BorderSide.none,
                onPressed: _canAddMore ? _addAnotherSlide : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s16),
      ],
    );
  }

  Widget _form() {
    final draft = _current;
    return ListView(
      key: ValueKey('slide-form-$_activeIndex'),
      padding: const EdgeInsets.fromLTRB(AppSpace.s16, AppSpace.s8, AppSpace.s16, AppSpace.s16),
      children: [
        if (_serverError != null) ...[
          InlineBanner(
            title: "Couldn't save changes",
            message: _serverError,
            actionLabel: 'Retry',
            onAction: _saving ? null : _save,
          ),
          const SizedBox(height: AppSpace.s16),
        ],
        if (_isNew) _slideQueueBar(),
        const SectionLabel('Slide type'),
        const SizedBox(height: AppSpace.s8),
        SegmentedButton<SlideType>(
          segments: const [
            ButtonSegment(value: SlideType.poll, label: Text('Poll'), icon: Icon(Icons.bar_chart_rounded)),
            ButtonSegment(value: SlideType.quiz, label: Text('Quiz'), icon: Icon(Icons.emoji_events_outlined)),
          ],
          selected: {draft.type},
          onSelectionChanged: (s) => _setType(s.first),
          style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48), textStyle: AppText.label),
        ),
        const SizedBox(height: AppSpace.s20),
        const SectionLabel('Question'),
        const SizedBox(height: AppSpace.s8),
        Semantics(
          label: 'Question',
          child: TextField(
            key: const ValueKey('slide-question'),
            controller: draft.question,
            maxLength: 300,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.next,
            style: AppText.body,
            onChanged: (_) => _submitted ? setState(() {}) : null,
            decoration: InputDecoration(
              hintText: 'e.g. Which loop always runs at least once?',
              helperText: 'Students see this on their phone',
              errorText: _submitted ? draft.questionError : null,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s8),
        _imageSection(),
        const SizedBox(height: AppSpace.s20),
        SectionLabel(draft.type == SlideType.quiz ? 'Answer options · tap the circle to mark the correct one' : 'Answer options'),
        const SizedBox(height: AppSpace.s8),
        for (var i = 0; i < draft.options.length; i++) ...[
          _optionRow(i),
          const SizedBox(height: AppSpace.s12),
        ],
        if (_submitted && draft.correctError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s8),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                const SizedBox(width: AppSpace.s8),
                Text(draft.correctError!, style: AppText.label.copyWith(color: AppColors.danger)),
              ],
            ),
          ),
        if (draft.options.length < _maxOptions)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              key: const ValueKey('add-option'),
              onPressed: _addOption,
              icon: const Icon(Icons.add_rounded),
              label: Text('Add option (${draft.options.length}/$_maxOptions)'),
              style: TextButton.styleFrom(minimumSize: const Size(44, 48), textStyle: AppText.label),
            ),
          )
        else
          const Center(child: Text('Maximum of $_maxOptions options', style: AppText.caption)),
        if (_isNew) ...[
          const SizedBox(height: AppSpace.s12),
          OutlinedButton.icon(
            key: const ValueKey('add-another-slide-bottom'),
            onPressed: _canAddMore ? _addAnotherSlide : null,
            icon: const Icon(Icons.add_rounded),
            label: Text(
              _canAddMore
                  ? 'Add another slide (+)'
                  : 'Limit of $maxSlidesPerPresentation slides reached',
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: AppColors.brand,
              side: const BorderSide(color: AppColors.brand),
              textStyle: AppText.label,
            ),
          ),
        ],
      ],
    );
  }

  Widget _optionRow(int i) {
    final draft = _current;
    final o = draft.options[i];
    final quiz = draft.type == SlideType.quiz;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quiz)
          Padding(
            padding: const EdgeInsets.only(right: AppSpace.s4),
            child: IconButton(
              key: ValueKey('option-correct-$i'),
              tooltip: o.isCorrect ? 'Correct answer' : 'Mark option ${i + 1} as correct',
              isSelected: o.isCorrect,
              onPressed: () => _markCorrect(i),
              icon: const Icon(Icons.radio_button_unchecked_rounded, color: AppColors.textSecondary),
              selectedIcon: const Icon(Icons.check_circle_rounded, color: AppColors.success),
            ),
          ),
        Expanded(
          child: Semantics(
            label: 'Option ${i + 1}${quiz && o.isCorrect ? ', correct answer' : ''}',
            child: TextField(
              key: ValueKey('option-field-$i'),
              controller: o.controller,
              maxLength: 120,
              textInputAction: TextInputAction.next,
              style: AppText.body,
              onChanged: (_) => _submitted ? setState(() {}) : null,
              decoration: InputDecoration(
                hintText: 'Option ${i + 1}',
                counterText: '',
                errorText: _submitted ? draft.optionError(i) : null,
              ),
            ),
          ),
        ),
        if (draft.options.length > _minOptions)
          IconButton(
            tooltip: 'Remove option ${i + 1}',
            onPressed: () => _removeOption(i),
            icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
          ),
      ],
    );
  }
}

class _SlidePill extends StatelessWidget {
  const _SlidePill({
    required this.index,
    required this.selected,
    required this.hasError,
    required this.canRemove,
    required this.onTap,
    required this.onRemove,
  });

  final int index;
  final bool selected;
  final bool hasError;
  final bool canRemove;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppColors.brand : (hasError ? AppColors.dangerTint : AppColors.surface);
    final fg = selected ? Colors.white : (hasError ? AppColors.danger : AppColors.textPrimary);
    final borderColor = selected ? AppColors.brand : (hasError ? AppColors.dangerBorder : AppColors.border);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: InkWell(
        key: ValueKey('slide-tab-$index'),
        borderRadius: BorderRadius.circular(AppRadius.full),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.fromLTRB(AppSpace.s12, 0, canRemove ? AppSpace.s4 : AppSpace.s12, 0),
          decoration: BoxDecoration(
            border: Border.all(color: borderColor),
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Slide ${index + 1}', style: AppText.label.copyWith(color: fg)),
              if (canRemove) ...[
                const SizedBox(width: 2),
                IconButton(
                  key: ValueKey('remove-draft-$index'),
                  tooltip: 'Remove slide ${index + 1}',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  iconSize: 16,
                  onPressed: onRemove,
                  icon: Icon(Icons.close_rounded, color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
