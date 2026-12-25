import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/leave_queue_sheet.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LeaveQueueButton extends ConsumerWidget {
  const LeaveQueueButton({required this.repo, required this.ticket, super.key});

  final CustomerTicketRepository repo;
  final Ticket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final serving = ticket.status == TicketStatus.serving;
    final button = DawrSecondaryButton(
      label: messages.ticketLeave,
      onPressed: !serving && ref.watch(offlineGuardProvider).canMutate
          ? () => showLeaveQueueSheet(context, repo: repo, ticket: ticket)
          : null,
    );
    if (!serving) return button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.sm,
      children: [
        button,
        Text(
          messages.ticketLeaveLocked,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
