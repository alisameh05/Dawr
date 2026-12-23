import 'package:dawr/core/presentation/icon_badge.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:flutter/material.dart';

/// One full-width option of an enclosing [RadioGroup]. The chosen one carries a
/// filled mark and a thicker border as well as the coral.
class DawrRadioTile<T extends Object> extends StatefulWidget {
  const DawrRadioTile({
    required this.value,
    required this.label,
    required this.enabled,
    required this.chosen,
    this.icon,
    this.body,
    super.key,
  });

  final T value;
  final String label;
  final bool enabled;
  final bool chosen;
  final IconData? icon;

  /// What choosing this option means, when the label alone does not say.
  final String? body;

  @override
  State<DawrRadioTile<T>> createState() => _DawrRadioTileState<T>();
}

class _DawrRadioTileState<T extends Object> extends State<DawrRadioTile<T>> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tile = RadioListTile<T>(
      value: widget.value,
      title: Text(widget.label, style: theme.textTheme.labelLarge),
      subtitle: switch (widget.body) {
        final body? => Text(
          body,
          style: theme.textTheme.bodySmall?.copyWith(
            color: widget.enabled ? scheme.onSurfaceVariant : null,
          ),
        ),
        null => null,
      },
      secondary: switch (widget.icon) {
        final icon? => IconBadge(
          icon,
          fill: scheme.surfaceContainer,
          foreground: scheme.onSurface,
        ),
        null => null,
      },
      enabled: widget.enabled,
      minTileHeight: PaperPassMetrics.minimumTarget,
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsetsDirectional.only(
        start: PaperPassMetrics.md,
        end: PaperPassMetrics.xs,
      ),
      onFocusChange: (focused) => setState(() => _focused = focused),
      shape: RoundedRectangleBorder(
        side: widget.chosen
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide(color: scheme.outline),
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
      ),
    );
    return PaperPassTheme.focusRing(scheme.surface, tile, focused: _focused);
  }
}
