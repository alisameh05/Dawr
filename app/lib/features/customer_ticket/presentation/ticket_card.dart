import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// One active Ticket on Home. The whole card opens its Live Ticket and reads as
/// a single button.
class TicketCard extends StatefulWidget {
  const TicketCard({
    required this.ticket,
    required this.projection,
    required this.lastKnown,
    required this.onTap,
    super.key,
  });

  final Ticket ticket;

  /// Null while it loads; the card then shows no metrics.
  final PublicQueueProjection? projection;
  final bool lastKnown;
  final VoidCallback onTap;

  @override
  State<TicketCard> createState() => _TicketCardState();
}

class _TicketCardState extends State<TicketCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final ticket = widget.ticket;
    final projection = widget.projection;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          BilingualName(
            arabic: projection?.orgNameAr ?? ticket.orgNameAr,
            english: projection?.orgNameEn ?? ticket.orgNameEn,
          ).resolveLocalized(messages),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
        ),
        Text(
          BilingualName(
            arabic: projection?.queueNameAr ?? ticket.queueNameAr,
            english: projection?.queueNameEn ?? ticket.queueNameEn,
          ).resolveLocalized(messages),
          style: theme.textTheme.titleMedium?.copyWith(color: colors.onPass),
        ),
      ],
    );
    final number = TicketNumber(ticket.ticketNumber, compact: true);

    return PaperPassTheme.focusRing(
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
                stub: _stub(context),
                child: largeText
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
                      ),
              ),
            ),
          ),
        ),
      ),
      focused: _focused,
    );
  }

  Widget _stub(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final ticket = widget.ticket;
    final projection = widget.projection;
    final estimate = projection == null
        ? null
        : ticketEstimate(ticket, projection);
    final style = theme.textTheme.labelLarge?.copyWith(color: colors.onPass);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.sm,
      children: [
        TicketStatusBadge(ticket.status, lastKnown: widget.lastKnown),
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
            ticketWaitText(messages, estimate, lastKnown: widget.lastKnown),
            style: style,
          ),
          if (widget.lastKnown && estimate.minutes != null)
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
