import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';

/// How an option is marked after the lecturer reveals a quiz answer.
enum OptionReveal { none, correct, wrongChoice }

/// Large (≥ 64 pt) single-choice option row. Selection is shown by a filled radio, a check icon,
/// a thicker border and tint, and is announced to screen readers — colour is never the only signal.
class AnswerOptionCard extends StatelessWidget {
  const AnswerOptionCard({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.index,
    this.total,
    this.reveal = OptionReveal.none,
  });

  final String label;
  final bool selected;

  /// Null disables the card (e.g. after the question closed).
  final VoidCallback? onTap;
  final int? index;
  final int? total;

  /// After a reveal: the correct option, or the student's wrong choice (shown with icon + text).
  final OptionReveal reveal;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final position = (index != null && total != null) ? 'Option ${index! + 1} of $total. ' : '';
    final (revealColor, revealTint, revealIcon, revealText) = switch (reveal) {
      OptionReveal.correct => (AppColors.success, AppColors.successTint, Icons.check_circle_rounded, 'Correct answer'),
      OptionReveal.wrongChoice => (AppColors.danger, AppColors.dangerTint, Icons.cancel_rounded, 'Your answer'),
      OptionReveal.none => (null, null, null, null),
    };
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: enabled,
      label: '$position$label${revealText == null ? '' : '. $revealText'}',
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        // Revealed options stay fully visible even though they can't be tapped any more.
        opacity: enabled || revealColor != null ? 1 : 0.6,
        child: Material(
          color: revealTint ?? (selected ? AppColors.brandTint : AppColors.surface),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(
              color: revealColor ?? (selected ? AppColors.brand : AppColors.border),
              width: selected || revealColor != null ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSizes.answerOptionHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16, vertical: AppSpace.s12),
                child: Row(
                  children: [
                    _RadioDot(selected: selected),
                    const SizedBox(width: AppSpace.s12),
                    Expanded(child: Text(label, style: selected ? AppText.bodyStrong : AppText.body)),
                    if (revealColor != null) ...[
                      const SizedBox(width: AppSpace.s8),
                      Icon(revealIcon, color: revealColor, size: 22),
                      const SizedBox(width: AppSpace.s4),
                      Text(revealText!, style: AppText.label.copyWith(color: revealColor)),
                    ] else if (selected)
                      const Icon(Icons.check_rounded, color: AppColors.brand, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 22,
      height: 22,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? AppColors.brand : AppColors.textSecondary, width: 2),
      ),
      child: selected
          ? const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.brand))
          : null,
    );
  }
}
