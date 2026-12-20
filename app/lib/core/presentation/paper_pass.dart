import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/core/presentation/ticket_grace_indicator.dart';
import 'package:dawr/core/presentation/ticket_status_badge.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The Customer's Live Ticket and its separate Queue status ribbon.
class PaperPass extends StatelessWidget {
  const PaperPass({
    required this.ticket,
    required this.projection,
    required this.now,
    super.key,
  });

  final Ticket ticket;
  final PublicQueueProjection projection;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final format = PaperPassFormat(locale);
    final estimate = ticketEstimate(ticket, projection);
    final called = ticket.status == TicketStatus.called;
    final calledAt = ticket.calledAt;
    final expiresAt = ticket.graceExpiresAt;
    final venue = BilingualName(
      arabic: projection.orgNameAr,
      english: projection.orgNameEn,
    ).resolve(locale, unnamed: messages.unnamedPlaceholder);
    final queue = BilingualName(
      arabic: projection.queueNameAr,
      english: projection.queueNameEn,
    ).resolve(locale, unnamed: messages.unnamedPlaceholder);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: QueueStatusRibbon(projection.status),
        ),
        const SizedBox(height: PaperPassMetrics.sm),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.pass,
            borderRadius: BorderRadius.circular(PaperPassMetrics.passRadius),
            border: theme.brightness == Brightness.dark
                ? Border.all(color: colors.passDivider)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.lg),
                child: Column(
                  children: [
                    Text(
                      venue,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.passMuted,
                      ),
                    ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    Text(
                      queue,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineLarge?.copyWith(
                        color: colors.onPass,
                      ),
                    ),
                    const SizedBox(height: PaperPassMetrics.md),
                    TicketStatusBadge(ticket.status),
                    const SizedBox(height: PaperPassMetrics.sm),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        ticket.ticketNumber,
                        textDirection: TextDirection.ltr,
                        maxLines: 1,
                        style: PaperPassTypography.displayTicket.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    if (estimate != null) ...[
                      const SizedBox(height: PaperPassMetrics.xs),
                      Text(
                        messages.ticketPosition(
                          format.count(estimate.position),
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onPass,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (called || estimate != null) ...[
                CustomPaint(
                  painter: _Perforation(
                    backdrop: theme.colorScheme.surface,
                    divider: colors.passDivider,
                  ),
                  size: const Size.fromHeight(16),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PaperPassMetrics.lg,
                    PaperPassMetrics.md,
                    PaperPassMetrics.lg,
                    PaperPassMetrics.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (called) ...[
                        Semantics(
                          key: ValueKey((ticket.ticketId, calledAt)),
                          liveRegion: true,
                          label: messages.ticketCallInstruction,
                          excludeSemantics: true,
                          child: Text(
                            messages.ticketCallInstruction,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.onPass,
                            ),
                          ),
                        ),
                        if (calledAt != null && expiresAt != null) ...[
                          const SizedBox(height: PaperPassMetrics.md),
                          TicketGraceIndicator(
                            remaining: expiresAt.difference(now),
                            window: expiresAt.difference(calledAt),
                          ),
                        ],
                      ],
                      if (estimate != null) ...[
                        if (called) const SizedBox(height: PaperPassMetrics.lg),
                        _WaitMetrics(estimate: estimate, format: format),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _WaitMetrics extends StatelessWidget {
  const _WaitMetrics({required this.estimate, required this.format});

  final TicketEstimate estimate;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final minutes = estimate.minutes;
    final wait = switch ((estimate.paused, minutes)) {
      (true, _) => messages.ticketEstimatePaused,
      (false, null) => messages.ticketNextUp,
      (false, final int minutes) => messages.ticketAboutMinutes(
        format.durationMinutes(minutes),
      ),
    };
    final ahead = _WaitMetric(
      icon: Icons.groups_outlined,
      label: messages.ticketPeopleAhead,
      value: format.count(estimate.ahead),
    );
    final duration = _WaitMetric(
      icon: estimate.paused ? Icons.pause_circle_outline : Icons.schedule,
      label: messages.ticketEstimatedWait,
      value: wait,
    );
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    if (largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ahead,
          const SizedBox(height: PaperPassMetrics.md),
          duration,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: ahead),
        const SizedBox(width: PaperPassMetrics.md),
        Expanded(child: duration),
      ],
    );
  }
}

class _WaitMetric extends StatelessWidget {
  const _WaitMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return Semantics(
      label: label,
      value: value,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.passMuted),
          const SizedBox(width: PaperPassMetrics.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onPass,
                  ),
                ),
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.passMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Perforation extends CustomPainter {
  const _Perforation({required this.backdrop, required this.divider});

  final Color backdrop;
  final Color divider;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final ends = Paint()..color = backdrop;
    canvas.drawCircle(Offset(0, centerY), centerY, ends);
    canvas.drawCircle(Offset(size.width, centerY), centerY, ends);

    final ink = Paint()..color = divider;
    const dash = 5.0;
    const step = dash + 4;
    final available = size.width - 2 * PaperPassMetrics.lg;
    final count = (available / step).floor();
    final start = (size.width - count * step + step - dash) / 2;
    for (var i = 0; i < count; i++) {
      final x = start + i * step;
      canvas.drawLine(Offset(x, centerY), Offset(x + dash, centerY), ink);
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) =>
      backdrop != oldDelegate.backdrop || divider != oldDelegate.divider;
}
