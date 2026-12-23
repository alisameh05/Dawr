import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/pass_surface.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/core/presentation/ticket_grace_indicator.dart';
import 'package:dawr/core/presentation/ticket_states.dart';
import 'package:dawr/core/presentation/ticket_status_badge.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The Customer's Live Ticket and its separate Queue status ribbon.
class PaperPass extends StatelessWidget {
  const PaperPass({
    required this.ticket,
    required this.projection,
    required this.now,
    this.announceCall = true,
    super.key,
  });

  final Ticket ticket;
  final PublicQueueProjection projection;
  final DateTime now;
  final bool announceCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final format = PaperPassFormat(locale);
    final estimate = ticketEstimate(ticket, projection);
    if (ticket.status == TicketStatus.waiting && estimate == null) {
      return const TicketSkeleton();
    }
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
        QueueStatusRibbon(projection.status, expand: true),
        const SizedBox(height: PaperPassMetrics.md),
        PassSurface(
          stub: !called && estimate == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (called) ...[
                      if (calledAt != null && expiresAt != null)
                        TicketGraceIndicator(
                          key: ValueKey((ticket.ticketId, calledAt)),
                          remaining: expiresAt.difference(now),
                          window: expiresAt.difference(calledAt),
                          announceCall: announceCall,
                        )
                      else
                        TicketCallInstruction(announce: announceCall),
                    ],
                    if (estimate != null) ...[
                      if (called) const SizedBox(height: PaperPassMetrics.lg),
                      _WaitMetrics(estimate: estimate, format: format),
                    ],
                  ],
                ),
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
                  messages.ticketPosition(format.count(estimate.position)),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onPass,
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
      text: messages.ticketPeopleAhead(
        estimate.ahead,
        format.count(estimate.ahead),
      ),
    );
    final duration = _WaitMetric(
      icon: estimate.paused ? Icons.pause_circle_outline : Icons.schedule,
      text: wait,
    );
    final theme = Theme.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (largeText) ...[
          ahead,
          duration,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PaperPassMetrics.md,
            children: [
              Expanded(child: ahead),
              Expanded(child: duration),
            ],
          ),
        if (estimate.paused)
          Text(
            messages.ticketPlaceSaved,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.extension<PaperPassColors>()!.passMuted,
            ),
          ),
      ],
    );
  }
}

class _WaitMetric extends StatelessWidget {
  const _WaitMetric({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return Column(
      children: [
        Icon(icon, color: colors.passMuted),
        const SizedBox(height: PaperPassMetrics.xs),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge?.copyWith(color: colors.onPass),
        ),
      ],
    );
  }
}
