import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:flutter/material.dart';

/// A status or failure shown in place, next to the action it is about, and
/// announced once when it appears or its text changes.
class InlineStatus extends StatelessWidget {
  const InlineStatus({
    required this.text,
    required this.isAlert,
    this.isAnnounced = true,
    super.key,
  });

  final String text;
  final bool isAlert;

  /// False for one that was already read out and only stays in place.
  final bool isAnnounced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = isAlert ? scheme.error : scheme.onSurfaceVariant;
    final icon = isAlert
        ? Icons.error_outline_rounded
        : Icons.info_outline_rounded;
    return Semantics(
      role: isAlert ? SemanticsRole.alert : SemanticsRole.status,
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.md,
          vertical: PaperPassMetrics.sm,
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: const BorderRadius.all(
            Radius.circular(PaperPassMetrics.largeRadius),
          ),
          border: Border.all(
            color: isAlert ? scheme.error : scheme.outlineVariant,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: PaperPassMetrics.sm),
            Expanded(
              child: Semantics(
                liveRegion: isAnnounced,
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
