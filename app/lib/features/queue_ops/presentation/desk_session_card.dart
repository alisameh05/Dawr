import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Session controls kept in the scrolling desk content, away from the fixed
/// primary action dock (DESIGN.md §9, SPEC-3.3 #116).
class DeskSessionCard extends StatelessWidget {
  const DeskSessionCard({
    required this.queue,
    required this.enabled,
    required this.onPause,
    required this.onResume,
    required this.onClose,
    this.remainingCount,
    super.key,
  });

  final QueueConfig queue;
  final bool enabled;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onClose;

  /// People still in line (active Ticket + Waiting Tickets), shown while draining.
  final int? remainingCount;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final status = queue.status;
    final remaining = remainingCount;

    return Semantics(
      container: true,
      child: DecoratedBox(
        key: const Key('desk_session_card'),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Semantics(
                header: true,
                child: Text(
                  messages.deskSessionHeading,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (status == QueueStatus.closed)
                Text(
                  messages.deskSessionClosedNote(
                    format.identifier('${queue.prefix}-001'),
                  ),
                  key: const Key('desk_session_closed_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else ...[
                if (status == QueueStatus.draining && remaining != null)
                  StatusBanner(
                    key: const Key('desk_drain_progress'),
                    message: messages.deskDrainingRemaining(
                      remaining,
                      format.count(remaining),
                    ),
                    icon: Icons.hourglass_bottom_rounded,
                    warning: false,
                    liveRegion: false,
                  ),
                Wrap(
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.sm,
                  children: [
                    if (status == QueueStatus.open)
                      DawrSecondaryButton(
                        key: const Key('staff_action_pause'),
                        label: messages.staffActionPause,
                        onPressed: enabled ? onPause : null,
                      ),
                    if (status == QueueStatus.paused)
                      DawrSecondaryButton(
                        key: const Key('staff_action_resume'),
                        label: messages.staffActionResume,
                        onPressed: enabled ? onResume : null,
                      ),
                    DawrDestructiveButton(
                      key: const Key('staff_action_close'),
                      label: status == QueueStatus.draining
                          ? messages.deskSessionCloseAndCancel
                          : messages.staffActionCloseQueue,
                      onPressed: enabled ? onClose : null,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
