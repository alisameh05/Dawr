import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

class TicketStatusBadge extends StatelessWidget {
  const TicketStatusBadge(this.status, {super.key});

  final TicketStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final (label, icon, fill, foreground) = switch (status) {
      TicketStatus.waiting => (
        messages.ticketStatusWaiting,
        Icons.schedule,
        theme.brightness == Brightness.dark
            ? colors.passDivider
            : scheme.surfaceContainer,
        scheme.onSurface,
      ),
      TicketStatus.called => (
        messages.ticketStatusCalled,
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
        Icons.error_outline,
        scheme.error,
        scheme.onError,
      ),
      TicketStatus.canceled => (
        messages.ticketStatusCanceled,
        Icons.cancel_outlined,
        scheme.error,
        scheme.onError,
      ),
    };
    return _StatusLabel(
      label: label,
      icon: icon,
      fill: fill,
      foreground: foreground,
      radius: PaperPassMetrics.fullRadius,
      liveRegion: status != TicketStatus.called,
    );
  }
}

class QueueStatusRibbon extends StatelessWidget {
  const QueueStatusRibbon(this.status, {super.key});

  final QueueStatus status;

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
      liveRegion: true,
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
  });

  final String label;
  final IconData icon;
  final Color fill;
  final Color foreground;
  final double radius;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    liveRegion: liveRegion,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.md,
          vertical: PaperPassMetrics.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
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
