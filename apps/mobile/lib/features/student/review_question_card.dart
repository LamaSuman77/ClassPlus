import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/image_widgets.dart';
import '../../widgets/live_badge.dart';
import 'student_repository.dart';

/// Shared question review card used on End-of-Session Review, Class History, and Favorites.
class ReviewQuestionCard extends StatelessWidget {
  const ReviewQuestionCard({
    super.key,
    required this.question,
    required this.isFavorite,
    this.onToggleFavorite,
    this.subtitle,
    this.showAnswers = true,
  });

  final ReviewQuestion question;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final String? subtitle;
  final bool showAnswers;

  @override
  Widget build(BuildContext context) {
    final isQuiz = question.type == SlideType.quiz;
    final answered = question.selectedOptionId != null;

    final StatusPillTone tone;
    final String statusLabel;
    if (!answered) {
      tone = StatusPillTone.neutral;
      statusLabel = 'Not answered';
    } else if (!isQuiz || !showAnswers) {
      tone = StatusPillTone.brand;
      statusLabel = isQuiz ? 'Answered' : 'Poll · Recorded';
    } else if (question.isCorrect == true) {
      tone = StatusPillTone.success;
      statusLabel = 'Right';
    } else {
      tone = StatusPillTone.danger;
      statusLabel = 'Wrong';
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusPill(label: isQuiz ? 'Quiz' : 'Poll', tone: StatusPillTone.neutral, showDot: false),
              const SizedBox(width: AppSpace.s8),
              StatusPill(label: statusLabel, tone: tone, showDot: false),
              const Spacer(),
              if (onToggleFavorite != null)
                IconButton(
                  key: ValueKey('fav-toggle-${question.slideId}'),
                  tooltip: isFavorite ? 'Remove from favorites' : 'Save to favorites',
                  onPressed: onToggleFavorite,
                  icon: Icon(
                    isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isFavorite ? AppColors.danger : AppColors.textSecondary,
                  ),
                ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpace.s4),
            Text(subtitle!, style: AppText.caption),
          ],
          const SizedBox(height: AppSpace.s8),
          if (question.imageUrl != null) ...[
            SlideImage(question.imageUrl!, maxHeight: 180),
            const SizedBox(height: AppSpace.s12),
          ],
          Text(question.question, style: AppText.titleSmall),
          const SizedBox(height: AppSpace.s12),
          for (final o in question.options) ...[
            _OptionReviewRow(
              option: o,
              isSelected: question.selectedOptionId == o.id,
              isCorrect: showAnswers && isQuiz && (o.isCorrect || question.correctOptionId == o.id),
              showCorrectness: showAnswers && isQuiz,
            ),
            const SizedBox(height: AppSpace.s8),
          ],
        ],
      ),
    );
  }
}

class _OptionReviewRow extends StatelessWidget {
  const _OptionReviewRow({
    required this.option,
    required this.isSelected,
    required this.isCorrect,
    required this.showCorrectness,
  });

  final ReviewOption option;
  final bool isSelected;
  final bool isCorrect;
  final bool showCorrectness;

  @override
  Widget build(BuildContext context) {
    final bool isWrongSelection = showCorrectness && isSelected && !isCorrect;
    final Color bg;
    final Color border;
    final Color textColor;
    final IconData? icon;

    if (showCorrectness && isCorrect) {
      bg = AppColors.successTint;
      border = AppColors.success;
      textColor = AppColors.success;
      icon = Icons.check_circle_rounded;
    } else if (isWrongSelection) {
      bg = AppColors.dangerTint;
      border = AppColors.danger;
      textColor = AppColors.danger;
      icon = Icons.cancel_rounded;
    } else if (isSelected) {
      bg = AppColors.brandTint;
      border = AppColors.brand;
      textColor = AppColors.brand;
      icon = Icons.check_circle_outline_rounded;
    } else {
      bg = AppColors.bgApp;
      border = AppColors.border;
      textColor = AppColors.textPrimary;
      icon = null;
    }

    final tags = <String>[
      if (isSelected) 'Your answer',
      if (showCorrectness && isCorrect) 'Correct',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.s12, vertical: AppSpace.s12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: textColor, size: 20),
            const SizedBox(width: AppSpace.s8),
          ],
          Expanded(
            child: Text(option.label, style: AppText.body.copyWith(color: textColor, fontWeight: isSelected || isCorrect ? FontWeight.w600 : FontWeight.w400)),
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(width: AppSpace.s8),
            Text(tags.join(' · '), style: AppText.caption.copyWith(color: textColor, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

