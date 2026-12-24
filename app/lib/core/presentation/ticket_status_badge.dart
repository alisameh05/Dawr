import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A Ticket's status. Waiting only ever shows on the pass, so its neutral
/// outline uses the pass colors. A [lastKnown] status is marked as stale.
class TicketStatusBadge extends StatelessWidget {
  const TicketStatusBadge(
    this.status, {
    this.lastKnown = false,
    this.announce = true,
    this.calledAgain = false,
    super.key,
  });

  final TicketStatus status;
  final bool lastKnown;

  /// This session saw the Ticket missed before this call.
  final bool calledAgain;

  /// False when an alert already speaks this change.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final (label, icon, fill, foreground) = switch (status) {
      TicketStatus.waiting => (
        messages.ticketStatusWaiting,
        Icons.hourglass_top_rounded,
        colors.pass,
        colors.passMuted,
      ),
      TicketStatus.called => (
        calledAgain
            ? messages.ticketStatusCalledAgain
            : messages.ticketStatusCalled,
        Icons.notifications_active_outlined,
        scheme.primary,
        scheme.onPrimary,
      ),
      TicketStatus.serving => (
        messages.ticketStatusServing,
        Icons.person_outline,
        colors.success,
        colors.onSuccess,
      ),
      TicketStatus.completed || TicketStatus.completedAutoClosed => (
        messages.ticketStatusCompleted,
        Icons.check_circle_outline,
        colors.success,
        colors.onSuccess,
      ),
      TicketStatus.missed => (
        messages.ticketStatusMissed,
        Icons.schedule,
        colors.warning,
        colors.onWarning,
      ),
      TicketStatus.canceled => (
        messages.ticketStatusCanceled,
        Icons.cancel_outlined,
        scheme.error,
        scheme.onError,
      ),
    };
    // Coral still marks a call; every other stale status turns into a warning.
    final warns = lastKnown && status != TicketStatus.called;
    return _StatusLabel(
      label: lastKnown ? messages.ticketLastKnownStatus(label) : label,
      icon: lastKnown ? Icons.history : icon,
      fill: warns ? colors.warning : fill,
      foreground: warns ? colors.onWarning : foreground,
      outline: status == TicketStatus.waiting && !lastKnown
          ? colors.passDivider
          : null,
      radius: PaperPassMetrics.fullRadius,
      // One announcement per change: the alert banner speaks Called and Missed,
      // nothing changes into Waiting and the offline banner speaks staleness.
      liveRegion:
          announce &&
          !lastKnown &&
          switch (status) {
            TicketStatus.serving ||
            TicketStatus.completed ||
            TicketStatus.completedAutoClosed ||
            TicketStatus.canceled => true,
            _ => false,
          },
    );
  }
}

class QueueStatusRibbon extends StatelessWidget {
  const QueueStatusRibbon(
    this.status, {
    this.expand = false,
    this.announce = true,
    super.key,
  });

  final QueueStatus status;

  /// False when an alert already speaks this change.
  final bool announce;

  /// Fills the available width, as above the Paper Pass.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final (label, icon, fill, foreground) = switch (status) {
      QueueStatus.open => (
        messages.queueStatusOpen,
        Icons.check_circle_outline,
        colors.success,
        colors.onSuccess,
      ),
      QueueStatus.paused => (
        messages.queueStatusPaused,
        Icons.pause_circle_outline,
        colors.warning,
        colors.onWarning,
      ),
      QueueStatus.draining => (
        messages.queueStatusDraining,
        Icons.hourglass_bottom,
        colors.warning,
        colors.onWarning,
      ),
      QueueStatus.closed => (
        messages.queueStatusClosed,
        Icons.lock_outline,
        scheme.error,
        scheme.onError,
      ),
    };
    return _StatusLabel(
      label: label,
      icon: icon,
      fill: fill,
      foreground: foreground,
      radius: PaperPassMetrics.largeRadius,
      liveRegion: announce,
      expand: expand,
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({
    required this.label,
    required this.icon,
    required this.fill,
    required this.foreground,
    required this.radius,
    required this.liveRegion,
    this.outline,
    this.expand = false,
  });

  final String label;
  final IconData icon;
  final Color fill;
  final Color foreground;
  final double radius;
  final bool liveRegion;
  final Color? outline;
  final bool expand;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    liveRegion: liveRegion,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: outline == null ? null : Border.all(color: outline!),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.md,
          vertical: PaperPassMetrics.sm,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: foreground, size: 18),
            const SizedBox(width: PaperPassMetrics.xs),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
