import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/outcome_motion.dart';
import 'package:dawr/core/presentation/pass_surface.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/ticket_grace_indicator.dart';
import 'package:dawr/core/presentation/ticket_number.dart';
import 'package:dawr/core/presentation/ticket_status_badge.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The wait as the pass and the Home card word it.
String ticketWaitText(
  AppLocalizations messages,
  TicketEstimate estimate, {
  required bool lastKnown,
}) {
  final minutes = estimate.minutes;
  if (estimate.paused) return messages.ticketEstimatePaused;
  if (minutes == null) return messages.ticketNextUp;
  final duration = PaperPassFormat(messages.localeName)
      .durationMinutes(minutes);
  return lastKnown
      ? messages.ticketLastEstimate(duration)
      : messages.ticketAboutMinutes(duration);
}

/// What the pass and the Home card say once a Ticket is past its call, or null
/// before that.
({String title, String body})? ticketOutcomeCopy(
  AppLocalizations messages,
  TicketStatus status, {
  required bool canceledByClosure,
}) => switch (status) {
  TicketStatus.waiting || TicketStatus.called => null,
  TicketStatus.serving => (
    title: messages.ticketServingTitle,
    body: messages.ticketServingBody,
  ),
  TicketStatus.completed || TicketStatus.completedAutoClosed => (
    title: messages.ticketCompletedTitle,
    body: messages.ticketCompletedBody,
  ),
  TicketStatus.missed => (
    title: messages.ticketMissedTitle,
    body: messages.ticketMissedBody,
  ),
  TicketStatus.canceled => (
    title: messages.ticketCanceledTitle,
    // Only a known closure is the venue's doing.
    body: canceledByClosure
        ? messages.ticketCanceledByVenueBody
        : messages.ticketCanceledBody,
  ),
};

/// The Customer's Live Ticket and its separate Queue status ribbon.
class PaperPass extends StatelessWidget {
  const PaperPass({
    required this.ticket,
    required this.projection,
    required this.now,
    this.announceCall = true,
    this.lastKnown = false,
    this.calledAgain = false,
    this.canceledByClosure = false,
    this.announceOutcome = true,
    this.onRefresh,
    this.takeCompletion,
    this.takeReveal,
    super.key,
  });

  final Ticket ticket;

  /// Null while the Queue is unread; the pass still names the Ticket.
  final PublicQueueProjection? projection;
  final DateTime now;
  final bool announceCall;

  /// The app is offline, so this is the last state it heard of.
  final bool lastKnown;

  /// This session saw the Ticket missed before this call.
  final bool calledAgain;

  /// The venue canceled it by closing the Queue, which the closure alert has
  /// already said.
  final bool canceledByClosure;

  /// False when another screen has already announced how the Ticket ended.
  final bool announceOutcome;

  /// Offered when the grace period runs out while the app is offline.
  final VoidCallback? onRefresh;

  /// Says whether the completion is still to be drawn; asked once.
  final bool Function()? takeCompletion;

  /// Says whether the pass was just issued and is still to lift; asked once.
  final bool Function()? takeReveal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final format = PaperPassFormat(locale);
    final projection = this.projection;
    final estimate = projection == null
        ? null
        : ticketEstimate(ticket, projection);
    final called = ticket.status == TicketStatus.called;
    final calledAt = ticket.calledAt;
    final expiresAt = ticket.graceExpiresAt;
    final venue = (projection?.venueName ?? ticket.venueName).resolve(
      locale,
      unnamed: messages.unnamedPlaceholder,
    );
    final queue = (projection?.queueName ?? ticket.queueName).resolve(
      locale,
      unnamed: messages.unnamedPlaceholder,
    );
    final outcome = ticketOutcomeCopy(
      messages,
      ticket.status,
      canceledByClosure: canceledByClosure,
    );
    // Waiting with no estimate means the two reads have not met yet.
    final checking =
        ticket.status == TicketStatus.waiting && estimate == null && !lastKnown;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (projection != null) ...[
          QueueStatusRibbon(
            projection.status,
            expand: true,
            // An ended Ticket has nothing to hear about its Queue, and the
            // paused alert speaks to a Waiting Customer.
            announce:
                ticket.status.isActive &&
                (projection.status != QueueStatus.paused ||
                    ticket.status != TicketStatus.waiting),
          ),
          const SizedBox(height: PaperPassMetrics.md),
        ],
        PassReveal(
          // Keyed, as the ribbon above arrives later and would restart it.
          key: ValueKey(ticket.ticketId),
          shouldLift: takeReveal ?? () => false,
          child: PassSurface(
            stub: !called && !checking && estimate == null && outcome == null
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
                            onRefresh: onRefresh,
                          )
                        else
                          TicketCallInstruction(announce: announceCall),
                      ],
                      if (checking) _PassNote(messages.ticketChecking),
                      if (outcome != null) ...[
                        if (ticket.status.isCompleted) ...[
                          CompletionCheck(
                            shouldDraw: takeCompletion ?? () => false,
                          ),
                          const SizedBox(height: PaperPassMetrics.md),
                        ],
                        Text(
                          outcome.title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPass,
                          ),
                        ),
                        const SizedBox(height: PaperPassMetrics.xs),
                        _PassNote(outcome.body),
                      ],
                      if (estimate != null && projection != null) ...[
                        if (called) const SizedBox(height: PaperPassMetrics.lg),
                        _WaitMetrics(
                          estimate: estimate,
                          format: format,
                          lastKnown: lastKnown,
                        ),
                        if (ticket.status == TicketStatus.waiting) ...[
                          if (estimate.nextUp) ...[
                            const SizedBox(height: PaperPassMetrics.md),
                            _PassNote(messages.ticketWaitForCall),
                          ],
                          if (projection.status == QueueStatus.draining) ...[
                            const SizedBox(height: PaperPassMetrics.md),
                            _PassNote(messages.ticketDraining),
                          ],
                          if (estimate.minutes != null) ...[
                            const SizedBox(height: PaperPassMetrics.sm),
                            _EstimateExplanation(
                              estimate: estimate,
                              averageMinutes:
                                  projection.effectiveAvgServiceMinutes,
                              format: format,
                              lastKnown: lastKnown,
                            ),
                          ],
                        ],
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
                TicketStatusBadge(
                  ticket.status,
                  lastKnown: lastKnown,
                  calledAgain: calledAgain,
                  announce: announceOutcome && !canceledByClosure,
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                TicketNumber(ticket.ticketNumber),
                if (estimate != null) ...[
                  const SizedBox(height: PaperPassMetrics.xs),
                  Text(
                    lastKnown
                        ? messages.ticketLastKnownPosition(
                            format.count(estimate.position),
                          )
                        : messages.ticketPosition(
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
        ),
      ],
    );
  }
}

class _WaitMetrics extends StatelessWidget {
  const _WaitMetrics({
    required this.estimate,
    required this.format,
    required this.lastKnown,
  });

  final TicketEstimate estimate;
  final PaperPassFormat format;
  final bool lastKnown;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final wait = ticketWaitText(messages, estimate, lastKnown: lastKnown);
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
        if (lastKnown && estimate.minutes != null)
          _PassNote(messages.ticketEstimateFrozen),
        if (estimate.paused) _PassNote(messages.ticketPlaceSaved),
      ],
    );
  }
}

/// The inputs of the current estimate (PRD R-16), shown on request.
class _EstimateExplanation extends StatefulWidget {
  const _EstimateExplanation({
    required this.estimate,
    required this.averageMinutes,
    required this.format,
    required this.lastKnown,
  });

  final TicketEstimate estimate;
  final double averageMinutes;
  final PaperPassFormat format;

  /// Offline, the inputs are those of the last sync and not of now.
  final bool lastKnown;

  @override
  State<_EstimateExplanation> createState() => _EstimateExplanationState();
}

class _EstimateExplanationState extends State<_EstimateExplanation> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final colors = Theme.of(context).extension<PaperPassColors>()!;
    final estimate = widget.estimate;
    final format = widget.format;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            expanded: _open,
            child: TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              style: TextButton.styleFrom(foregroundColor: colors.onPass),
              icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
              label: Text(messages.estimateHow, textAlign: TextAlign.center),
            ),
          ),
        ),
        if (_open)
          for (final line in [
            if (widget.lastKnown) messages.estimateAsOfSync,
            messages.estimateWaitingAhead(
              estimate.waitingAhead,
              format.count(estimate.waitingAhead),
            ),
            estimate.deskBusy
                ? messages.estimateDeskBusy
                : messages.estimateDeskFree,
            (widget.lastKnown
                ? messages.estimateAverageLastKnown
                : messages.estimateAverage)(
              format.averageMinutes(widget.averageMinutes),
            ),
          ]) ...[const SizedBox(height: PaperPassMetrics.xs), _PassNote(line)],
      ],
    );
  }
}

/// A quiet line under the wait metrics.
class _PassNote extends StatelessWidget {
  const _PassNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: TextAlign.center,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.extension<PaperPassColors>()!.passMuted,
      ),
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
