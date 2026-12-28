import 'package:dawr/core/core.dart';
import 'package:dawr/features/queue_ops/domain/desk_recall.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Waiting and Missed tab switcher shown above the desk Ticket lists (#135).
///
/// Uses `labelSm` (`DESIGN.md` §4), the coral bottom marker reserved for
/// selected state (`DESIGN.md` §1), the shared focus ring (`DESIGN.md` §12),
/// and guarantees 48 dp touch targets on both tabs.
class DeskListTabs extends StatelessWidget {
  const DeskListTabs({
    required this.selected,
    required this.waitingCount,
    required this.missedCount,
    required this.onSelected,
    super.key,
  });

  final DeskListTab selected;
  final int waitingCount;
  final int missedCount;
  final ValueChanged<DeskListTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final format = PaperPassFormat(messages.localeName);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: messages.deskListTabsLabel,
      child: DecoratedBox(
        key: const Key('desk_list_tabs'),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DeskTab(
                  key: const Key('desk_tab_waiting'),
                  textKey: const Key('staff_waiting_heading'),
                  label: messages.staffWaitingHeading(
                    format.count(waitingCount),
                  ),
                  selected: selected == DeskListTab.waiting,
                  onTap: () => onSelected(DeskListTab.waiting),
                ),
              ),
              Expanded(
                child: _DeskTab(
                  key: const Key('desk_tab_missed'),
                  label: messages.deskMissedHeading(format.count(missedCount)),
                  selected: selected == DeskListTab.missed,
                  onTap: () => onSelected(DeskListTab.missed),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeskTab extends StatefulWidget {
  const _DeskTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.textKey,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Key? textKey;

  @override
  State<_DeskTab> createState() => _DeskTabState();
}

class _DeskTabState extends State<_DeskTab> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.selected;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
    );

    final tab = InkWell(
      onTap: widget.onTap,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: PaperPassMetrics.minimumTarget,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? scheme.primary : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PaperPassMetrics.sm,
              vertical: PaperPassMetrics.sm,
            ),
            child: Center(
              child: ExcludeSemantics(
                child: Text(
                  widget.label,
                  key: widget.textKey,
                  textAlign: TextAlign.center,
                  style: labelStyle,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      selected: selected,
      button: true,
      label: widget.label,
      child: PaperPassTheme.focusRing(scheme.surface, tab, focused: _focused),
    );
  }
}

/// Current-session Missed Tickets list with direct Recall controls (#135).
///
/// Shows at most one disabled-reason banner above the list when Recall is
/// unavailable (offline, Closed, Paused, or desk busy).
class DeskMissedList extends StatelessWidget {
  const DeskMissedList({
    required this.tickets,
    required this.blockReason,
    required this.canMutate,
    required this.onRecall,
    super.key,
  });

  final List<Ticket> tickets;
  final RecallBlockReason? blockReason;
  final bool canMutate;
  final ValueChanged<Ticket> onRecall;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final canRecall = canMutate && blockReason == null;

    if (tickets.isEmpty) {
      return const _EmptyMissed();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        if (blockReason case final reason?)
          _RecallDisabledNote(reason: reason, format: format),
        DecoratedBox(
          key: const Key('desk_missed_list'),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            children: [
              for (final (index, ticket) in tickets.indexed) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                _MissedRow(
                  key: Key('desk_missed_${ticket.ticketId}'),
                  ticket: ticket,
                  format: format,
                  enabled: canRecall,
                  onRecall: () => onRecall(ticket),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RecallDisabledNote extends StatelessWidget {
  const _RecallDisabledNote({required this.reason, required this.format});

  final RecallBlockReason reason;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final (icon, text, warning) = switch (reason) {
      RecallOffline() => (
        Icons.cloud_off_outlined,
        messages.deskRecallDisabledOffline,
        true,
      ),
      RecallClosed() => (
        Icons.lock_outline,
        messages.deskRecallDisabledClosed,
        false,
      ),
      RecallPaused() => (
        Icons.pause_circle_outline,
        messages.deskRecallDisabledPaused,
        true,
      ),
      RecallBusy(:final ticketNumber) => (
        Icons.person_outline_rounded,
        messages.deskRecallDisabledBusy(format.identifier(ticketNumber)),
        false,
      ),
    };
    return InfoNote(
      key: const Key('desk_recall_disabled_reason'),
      icon: icon,
      text: text,
      warning: warning,
    );
  }
}

class _MissedRow extends StatelessWidget {
  const _MissedRow({
    required this.ticket,
    required this.format,
    required this.enabled,
    required this.onRecall,
    super.key,
  });

  final Ticket ticket;
  final PaperPassFormat format;
  final bool enabled;
  final VoidCallback onRecall;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final number = format.identifier(ticket.ticketNumber);
    final rawLabel = ticket.displayLabel?.trim();
    final label = rawLabel == null || rawLabel.isEmpty ? null : rawLabel;
    final missedAt = ticket.finalizedAt == null
        ? null
        : messages.deskMissedAt(
            format.wallTime(
              CairoTime.toWallClock(ticket.finalizedAt!),
              use24HourFormat: use24Hour,
            ),
          );
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final icon = Icon(
      ticket.isWalkIn
          ? Icons.directions_walk_rounded
          : Icons.person_off_outlined,
      size: 20,
      color: scheme.onSurfaceVariant,
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.xs,
          children: [
            Text(
              number,
              style: PaperPassTypography.identifier.copyWith(
                color: scheme.onSurface,
              ),
            ),
            if (ticket.isWalkIn)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(
                    PaperPassMetrics.fullRadius,
                  ),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: PaperPassMetrics.sm,
                    vertical: 2,
                  ),
                  child: Text(
                    messages.staffWalkInBadge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            if (label != null) Text(label, style: theme.textTheme.bodyMedium),
          ],
        ),
        if (missedAt != null)
          Text(
            missedAt,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );

    final recallButton = DawrSecondaryButton(
      key: Key('desk_recall_${ticket.ticketId}'),
      label: messages.deskActionRecall,
      semanticsLabel: messages.deskRecallSemanticLabel(number),
      onPressed: enabled ? onRecall : null,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: PaperPassMetrics.minimumTarget,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.md,
          vertical: PaperPassMetrics.sm,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stack = textScale >= 1.5 || constraints.maxWidth < 300;
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.sm,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.sm,
                    children: [
                      icon,
                      Expanded(child: details),
                    ],
                  ),
                  recallButton,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: PaperPassMetrics.sm,
              children: [
                icon,
                Expanded(child: details),
                recallButton,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyMissed extends StatelessWidget {
  const _EmptyMissed();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const Key('desk_missed_empty'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: IconBadge(
                Icons.history_rounded,
                fill: scheme.surface,
                foreground: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            Text(
              messages.deskNoMissed,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge,
            ),
            Text(
              messages.deskNoMissedBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
