import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Loading, ready (optionally stale), or failed state for API-29 daily counts.
sealed class DailyCountsState {
  const DailyCountsState();
}

final class DailyCountsLoading extends DailyCountsState {
  const DailyCountsLoading();
}

final class DailyCountsReady extends DailyCountsState {
  const DailyCountsReady({
    required this.served,
    required this.missed,
    required this.canceled,
    this.isStale = false,
  });

  final int served;
  final int missed;
  final int canceled;
  final bool isStale;
}

final class DailyCountsUnavailable extends DailyCountsState {
  const DailyCountsUnavailable();
}

/// Today's desk counters (PRD R-19, API-27 + API-29):
/// Waiting comes from the live Ticket list; Served (completed + auto-closed),
/// Missed and Canceled come from API-29 for today's Cairo date.
///
/// Reflows from a 4-column strip into a 2 × 2 grid at large text or narrow
/// widths (`DESIGN.md` §12). Count updates stay silent (`liveRegion: false`).
class DeskDailyCounts extends StatelessWidget {
  const DeskDailyCounts({
    required this.waitingCount,
    required this.state,
    required this.onRetry,
    super.key,
  });

  final int waitingCount;
  final DailyCountsState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final (
      servedText,
      missedText,
      canceledText,
      isLoading,
      hasWarning,
      noteText,
      placeholderSemanticValue,
    ) = switch (state) {
      DailyCountsLoading() => (
        '—',
        '—',
        '—',
        true,
        false,
        messages.deskDailyCountsLoading,
        messages.deskDailyCountsLoading,
      ),
      DailyCountsReady(
        :final served,
        :final missed,
        :final canceled,
        isStale: false,
      ) =>
        (
          format.count(served),
          format.count(missed),
          format.count(canceled),
          false,
          false,
          null,
          null,
        ),
      DailyCountsReady(
        :final served,
        :final missed,
        :final canceled,
        isStale: true,
      ) =>
        (
          format.count(served),
          format.count(missed),
          format.count(canceled),
          false,
          true,
          messages.deskDailyCountsStale,
          null,
        ),
      DailyCountsUnavailable() => (
        '—',
        '—',
        '—',
        false,
        true,
        messages.deskDailyCountsUnavailable,
        messages.deskDailyCountsUnavailable,
      ),
    };

    final tiles = [
      _CountTile(
        key: const Key('desk_count_waiting'),
        label: messages.deskCountWaiting,
        value: format.count(waitingCount),
      ),
      _CountTile(
        key: const Key('desk_count_served'),
        label: messages.deskCountServed,
        value: servedText,
        semanticValue: placeholderSemanticValue,
        isMuted: isLoading || state is DailyCountsUnavailable,
      ),
      _CountTile(
        key: const Key('desk_count_missed'),
        label: messages.deskCountMissed,
        value: missedText,
        semanticValue: placeholderSemanticValue,
        isMuted: isLoading || state is DailyCountsUnavailable,
      ),
      _CountTile(
        key: const Key('desk_count_canceled'),
        label: messages.deskCountCanceled,
        value: canceledText,
        semanticValue: placeholderSemanticValue,
        isMuted: isLoading || state is DailyCountsUnavailable,
      ),
    ];

    return Semantics(
      container: true,
      label: messages.deskDailyCountsHeading,
      child: DecoratedBox(
        key: const Key('desk_daily_counts'),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.xs,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final twoByTwo =
                      textScale >= 1.5 || constraints.maxWidth < 340;
                  if (twoByTwo) {
                    return Column(
                      spacing: PaperPassMetrics.sm,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: PaperPassMetrics.sm,
                          children: [
                            Expanded(child: tiles[0]),
                            Expanded(child: tiles[1]),
                          ],
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: PaperPassMetrics.sm,
                          children: [
                            Expanded(child: tiles[2]),
                            Expanded(child: tiles[3]),
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.xs,
                    children: [for (final tile in tiles) Expanded(child: tile)],
                  );
                },
              ),
              if (noteText != null)
                Semantics(
                  container: true,
                  liveRegion: false,
                  child: hasWarning
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.warning,
                            borderRadius: BorderRadius.circular(
                              PaperPassMetrics.mediumPlusRadius,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PaperPassMetrics.sm,
                              vertical: PaperPassMetrics.xs,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: PaperPassMetrics.sm,
                              runSpacing: PaperPassMetrics.xs,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: PaperPassMetrics.xs,
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      size: 18,
                                      color: colors.onWarning,
                                    ),
                                    Flexible(
                                      child: Text(
                                        noteText,
                                        key: const Key(
                                          'desk_counts_stale_note',
                                        ),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: colors.onWarning),
                                      ),
                                    ),
                                  ],
                                ),
                                TextButton(
                                  key: const Key('desk_counts_retry'),
                                  onPressed: onRetry,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(
                                      PaperPassMetrics.minimumTarget,
                                      PaperPassMetrics.minimumTarget,
                                    ),
                                    foregroundColor: colors.onWarning,
                                  ),
                                  child: Text(messages.deskDailyCountsRetry),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Text(
                          noteText,
                          key: const Key('desk_counts_loading'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.label,
    required this.value,
    this.semanticValue,
    this.isMuted = false,
    super.key,
  });

  final String label;
  final String value;
  final String? semanticValue;
  final bool isMuted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      label: label,
      value: semanticValue ?? value,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(
            PaperPassMetrics.mediumPlusRadius,
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: isMuted ? scheme.onSurfaceVariant : scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
