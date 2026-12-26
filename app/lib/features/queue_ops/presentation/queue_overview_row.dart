import 'package:dawr/core/core.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One non-archived Queue row on Admin Overview, driven by its live API-24
/// public projection (status and waiting count).
class QueueOverviewRow extends ConsumerStatefulWidget {
  const QueueOverviewRow({required this.queue, required this.onTap, super.key});

  final QueueConfig queue;
  final VoidCallback onTap;

  @override
  ConsumerState<QueueOverviewRow> createState() => _QueueOverviewRowState();
}

class _QueueOverviewRowState extends ConsumerState<QueueOverviewRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final queue = widget.queue;
    final projection = ref.watch(publicQueueProjectionProvider(queue.queueId));
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final queueName = BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
      side: BorderSide(color: scheme.outline),
    );

    final card = Material(
      key: Key('overview_queue_row_${queue.queueId}'),
      color: scheme.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: widget.onTap,
            onFocusChange: (focused) {
              if (_focused != focused) setState(() => _focused = focused);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: PaperPassMetrics.minimumTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: PaperPassMetrics.sm,
                        children: [
                          Text(queueName, style: theme.textTheme.labelLarge),
                          projection.when(
                            loading: () => Text(
                              messages.adminQueueLoading,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            error: (_, _) => Semantics(
                              liveRegion: true,
                              container: true,
                              child: Text(
                                messages.adminQueueStatusUnavailable,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                            ),
                            data: (live) {
                              final waitingCount = live.waitingTicketIds.length;
                              return Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: PaperPassMetrics.sm,
                                runSpacing: PaperPassMetrics.xs,
                                children: [
                                  QueueStatusRibbon(
                                    live.status,
                                    announce: false,
                                  ),
                                  Text(
                                    messages.adminQueueWaitingCount(
                                      waitingCount,
                                      format.count(waitingCount),
                                    ),
                                    key: Key(
                                      'overview_queue_waiting_${queue.queueId}',
                                    ),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      isRtl
                          ? Icons.chevron_left_rounded
                          : Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (projection.hasError) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.sm,
                vertical: PaperPassMetrics.xs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: Key('overview_queue_retry_${queue.queueId}'),
                  onPressed: () => ref.invalidate(
                    publicQueueProjectionProvider(queue.queueId),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(messages.ticketRetry),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      PaperPassMetrics.minimumTarget,
                      PaperPassMetrics.minimumTarget,
                    ),
                    foregroundColor: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return PaperPassTheme.focusRing(scheme.surface, card, focused: _focused);
  }
}
