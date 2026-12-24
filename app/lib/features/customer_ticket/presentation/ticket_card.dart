import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// One active Ticket on Home. The whole card opens its Live Ticket and reads as
/// a single button.
class TicketCard extends StatelessWidget {
  const TicketCard({
    required this.ticket,
    required this.projection,
    required this.lastKnown,
    required this.onTap,
    this.calledAgain = false,
    super.key,
  });

  final Ticket ticket;

  /// Null while it loads; the card then shows no metrics.
  final PublicQueueProjection? projection;
  final bool lastKnown;
  final bool calledAgain;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return _CardFrame(
      venue: (projection?.venueName ?? ticket.venueName).resolveLocalized(
        messages,
      ),
      queue: (projection?.queueName ?? ticket.queueName).resolveLocalized(
        messages,
      ),
      number: ticket.ticketNumber,
      stub: _stub(context),
      onTap: onTap,
    );
  }

  Widget _stub(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final projection = this.projection;
    final estimate = projection == null
        ? null
        : ticketEstimate(ticket, projection);
    final style = theme.textTheme.labelLarge?.copyWith(color: colors.onPass);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.sm,
      children: [
        TicketStatusBadge(
          ticket.status,
          lastKnown: lastKnown,
          calledAgain: calledAgain,
        ),
        if (ticket.status == TicketStatus.called)
          Text(messages.ticketCallInstruction, style: style),
        if (ticket.status == TicketStatus.waiting && estimate != null) ...[
          Text(
            messages.ticketPeopleAhead(
              estimate.ahead,
              format.count(estimate.ahead),
            ),
            style: style,
          ),
          Text(
            ticketWaitText(messages, estimate, lastKnown: lastKnown),
            style: style,
          ),
          if (lastKnown && estimate.minutes != null)
            Text(
              messages.ticketEstimateFrozen,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.passMuted,
              ),
            ),
        ],
      ],
    );
  }
}

/// How a Ticket that ended during this session turned out, until the Customer
/// opens or dismisses it.
class OutcomeCard extends StatelessWidget {
  const OutcomeCard({
    required this.ending,
    required this.heard,
    required this.onTap,
    required this.onDismiss,
    super.key,
  });

  final TicketFinalization ending;

  /// This ending has already been announced elsewhere.
  final bool heard;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final (:ticket, :canceledByClosure) = ending;
    final copy = ticketOutcomeCopy(
      messages,
      ticket.status,
      canceledByClosure: canceledByClosure,
    )!;
    return _CardFrame(
      venue: ticket.venueName.resolveLocalized(messages),
      queue: ticket.queueName.resolveLocalized(messages),
      number: ticket.ticketNumber,
      stub: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: PaperPassMetrics.sm,
        children: [
          // The closure has its own alert.
          TicketStatusBadge(
            ticket.status,
            announce: !heard && !canceledByClosure,
          ),
          Text(
            copy.body,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
        ],
      ),
      onTap: onTap,
      dismiss: (
        tooltip: messages.ticketDismiss(
          PaperPassFormat(messages.localeName).identifier(ticket.ticketNumber),
        ),
        onPressed: onDismiss,
      ),
    );
  }
}

/// The look the Home cards share: names beside the number, over a stub.
class _CardFrame extends StatefulWidget {
  const _CardFrame({
    required this.venue,
    required this.queue,
    required this.number,
    required this.stub,
    required this.onTap,
    this.dismiss,
  });

  final String venue;
  final String queue;
  final String number;
  final Widget stub;
  final VoidCallback onTap;

  /// A control of its own in the card's top corner.
  final ({String tooltip, VoidCallback onPressed})? dismiss;

  @override
  State<_CardFrame> createState() => _CardFrameState();
}

class _CardFrameState extends State<_CardFrame> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    final dismiss = widget.dismiss;

    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.venue,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
        ),
        Text(
          widget.queue,
          style: theme.textTheme.titleMedium?.copyWith(color: colors.onPass),
        ),
      ],
    );
    final number = TicketNumber(widget.number, compact: true);
    final header = largeText
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PaperPassMetrics.sm,
            children: [names, number],
          )
        : Row(
            spacing: PaperPassMetrics.md,
            children: [
              Expanded(child: names),
              number,
            ],
          );

    final body = PaperPassTheme.focusRing(
      theme.colorScheme.surface,
      MergeSemantics(
        child: Semantics(
          button: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (focused) => setState(() => _focused = focused),
              borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
              child: PassSurface(
                compact: true,
                stub: widget.stub,
                child: dismiss == null
                    ? header
                    : Padding(
                        // Leaves the corner to the dismiss button, whose
                        // target reaches further in than the card's padding.
                        padding: const EdgeInsetsDirectional.only(
                          end:
                              PaperPassMetrics.minimumTarget +
                              PaperPassMetrics.xs -
                              PaperPassMetrics.md,
                        ),
                        child: header,
                      ),
              ),
            ),
          ),
        ),
      ),
      focused: _focused,
    );
    if (dismiss == null) return body;
    return Stack(
      children: [
        body,
        PositionedDirectional(
          top: PaperPassMetrics.xs,
          end: PaperPassMetrics.xs,
          // Gives the button's focus ring the charcoal it sits on.
          child: Material(
            color: colors.pass,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            child: IconButton(
              tooltip: dismiss.tooltip,
              color: colors.onPass,
              onPressed: dismiss.onPressed,
              icon: const Icon(Icons.close),
            ),
          ),
        ),
      ],
    );
  }
}
