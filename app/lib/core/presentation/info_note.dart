import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// A quiet grouped note with an icon, such as who can read private content.
class InfoNote extends StatelessWidget {
  const InfoNote({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.mediumPlusRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.sm,
          children: [
            Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
