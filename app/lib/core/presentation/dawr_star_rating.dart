import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shared C7 Star Rating primitive per DESIGN.md §9.
///
/// Renders a radiogroup of five 48×48 dp stars in `star` gold (`#C27803`)
/// paired with localized `N/5` text. Editable until [readOnly] is `true`.
/// Use [enabled] = `false` while offline or submitting so the 48 dp layout
/// and unsubmitted label stay intact without allowing edits.
class DawrStarRating extends StatelessWidget {
  const DawrStarRating({
    required this.value,
    this.onChanged,
    this.readOnly = false,
    this.enabled = true,
    this.semanticLabel,
    super.key,
  });

  /// Selected star count (`1`–`5`), or `null` when nothing is selected yet.
  final int? value;

  /// Called when the user selects a star (`1`–`5`). Ignored when disabled or [readOnly].
  final ValueChanged<int>? onChanged;

  /// True once submitted: locks editing and switches label/size to compact display.
  final bool readOnly;

  /// False when temporarily locked (for example offline or submitting) before submission.
  final bool enabled;

  /// Optional accessible group label; defaults to localized rating label.
  final String? semanticLabel;

  bool get _canEdit => !readOnly && enabled && onChanged != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final rating = value ?? 0;
    final countText = format.starCount(rating);
    final groupLabel =
        semanticLabel ??
        (readOnly
            ? messages.starRatingSubmittedLabel
            : messages.starRatingLabel);

    final starControls = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: PaperPassMetrics.xs,
      runSpacing: PaperPassMetrics.xs,
      children: [
        for (var star = 1; star <= 5; star++)
          _StarOption(
            key: Key('star_rating_$star'),
            filled: star <= rating,
            selected: value == star,
            readOnly: readOnly,
            enabled: _canEdit,
            starColor: colors.star,
            outlineColor: scheme.outline,
            label: messages.starRatingOption(
              star,
              format.count(star),
              format.count(5),
            ),
            onPressed: _canEdit ? () => onChanged!(star) : null,
          ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: PaperPassMetrics.xs),
          child: Text(
            countText,
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );

    return Semantics(label: groupLabel, value: countText, child: starControls);
  }
}

class _StarOption extends StatelessWidget {
  const _StarOption({
    required this.filled,
    required this.selected,
    required this.readOnly,
    required this.enabled,
    required this.starColor,
    required this.outlineColor,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final bool filled;
  final bool selected;
  final bool readOnly;
  final bool enabled;
  final Color starColor;
  final Color outlineColor;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      filled ? Icons.star_rounded : Icons.star_outline_rounded,
      color: filled ? starColor : outlineColor,
      size: 32,
    );

    if (readOnly) {
      return ExcludeSemantics(
        child: SizedBox(width: 40, height: 40, child: Center(child: icon)),
      );
    }

    // Keep a single focus stop using IconButton's theme focus treatment,
    // and retain 48×48 dp targets even while temporarily disabled (offline).
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: enabled,
      label: label,
      onTap: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: SizedBox(
          width: PaperPassMetrics.minimumTarget,
          height: PaperPassMetrics.minimumTarget,
          child: IconButton(
            onPressed: onPressed,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: PaperPassMetrics.minimumTarget,
              minHeight: PaperPassMetrics.minimumTarget,
            ),
            splashRadius: 24,
            icon: icon,
          ),
        ),
      ),
    );
  }
}
