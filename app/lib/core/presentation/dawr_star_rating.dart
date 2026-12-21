import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shared C7 Star Rating primitive per DESIGN.md §9.
///
/// Renders a radiogroup of five 48×48 dp stars in `star` gold (`#C27803`)
/// paired with localized `N/5` text. Editable until [readOnly] is `true` or
/// [onChanged] is `null`.
class DawrStarRating extends StatelessWidget {
  const DawrStarRating({
    required this.value,
    this.onChanged,
    this.readOnly = false,
    this.semanticLabel,
    super.key,
  });

  /// Selected star count (`1`–`5`), or `null` when nothing is selected yet.
  final int? value;

  /// Called when the user selects a star (`1`–`5`). Ignored when [readOnly].
  final ValueChanged<int>? onChanged;

  /// Locks editing while keeping the visual rating and `N/5` text.
  final bool readOnly;

  /// Optional accessible group label; defaults to localized rating label.
  final String? semanticLabel;

  bool get _interactive => !readOnly && onChanged != null;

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
        (_interactive
            ? messages.starRatingLabel
            : messages.starRatingSubmittedLabel);

    final starControls = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: PaperPassMetrics.xs,
      runSpacing: PaperPassMetrics.xs,
      children: [
        for (var star = 1; star <= 5; star++)
          _StarOption(
            key: Key('star_rating_$star'),
            star: star,
            filled: star <= rating,
            selected: value == star,
            interactive: _interactive,
            starColor: colors.star,
            outlineColor: scheme.outline,
            surfaceColor: scheme.surface,
            label: messages.starRatingOption(
              star,
              format.count(star),
              format.count(5),
            ),
            onPressed: _interactive ? () => onChanged!(star) : null,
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

class _StarOption extends StatefulWidget {
  const _StarOption({
    required this.star,
    required this.filled,
    required this.selected,
    required this.interactive,
    required this.starColor,
    required this.outlineColor,
    required this.surfaceColor,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final int star;
  final bool filled;
  final bool selected;
  final bool interactive;
  final Color starColor;
  final Color outlineColor;
  final Color surfaceColor;
  final String label;
  final VoidCallback? onPressed;

  @override
  State<_StarOption> createState() => _StarOptionState();
}

class _StarOptionState extends State<_StarOption> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      widget.filled ? Icons.star_rounded : Icons.star_outline_rounded,
      color: widget.filled ? widget.starColor : widget.outlineColor,
      size: 32,
    );

    if (!widget.interactive) {
      return ExcludeSemantics(
        child: SizedBox(width: 40, height: 40, child: Center(child: icon)),
      );
    }

    final button = Semantics(
      inMutuallyExclusiveGroup: true,
      checked: widget.selected,
      button: true,
      label: widget.label,
      onTap: widget.onPressed,
      child: ExcludeSemantics(
        child: SizedBox(
          width: PaperPassMetrics.minimumTarget,
          height: PaperPassMetrics.minimumTarget,
          child: IconButton(
            onPressed: widget.onPressed,
            onHover: null,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: PaperPassMetrics.minimumTarget,
              minHeight: PaperPassMetrics.minimumTarget,
            ),
            splashRadius: 24,
            icon: icon,
            focusColor: Colors.transparent,
          ),
        ),
      ),
    );

    return Focus(
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: PaperPassTheme.focusRing(
        widget.surfaceColor,
        button,
        focused: _focused,
      ),
    );
  }
}
