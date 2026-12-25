import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// A quiet grouped note with an icon, such as who can read private content. A
/// [warning] note uses the warning colors.
class InfoNote extends StatelessWidget {
  const InfoNote({
    required this.icon,
    required this.text,
    this.warning = false,
    this.action,
    super.key,
  });

  final IconData icon;
  final String text;
  final bool warning;

  /// What can be done about it, under the text.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final foreground = warning ? colors.onWarning : scheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warning ? colors.warning : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.mediumPlusRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.sm,
          children: [
            Icon(icon, size: 20, color: foreground),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                  ?action,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
