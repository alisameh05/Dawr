import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// An ended Ticket as a pass: where it was, its number and how it ended.
class TicketOutcomePass extends StatelessWidget {
  const TicketOutcomePass(
    this.ticket, {
    this.canceledByClosure = false,
    super.key,
  });

  final Ticket ticket;

  /// The closure alert has already said so.
  final bool canceledByClosure;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final missed = ticket.status == TicketStatus.missed;
    return PassSurface(
      key: Key(missed ? 'missed_ticket' : 'ended_ticket'),
      stub: !missed
          ? null
          : Text(
              messages.ticketMissedBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.passMuted,
              ),
            ),
      child: Column(
        children: [
          Text(
            ticket.venueName.resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
          Text(
            ticket.queueName.resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(color: colors.onPass),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          TicketStatusBadge(ticket.status, announce: !canceledByClosure),
          const SizedBox(height: PaperPassMetrics.sm),
          TicketNumber(ticket.ticketNumber, compact: true),
        ],
      ),
    );
  }
}
