import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/leave_views.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks before giving up [ticket]'s place (DESIGN.md §9, C6).
Future<void> showLeaveQueueSheet(
  BuildContext context, {
  required CustomerTicketRepository repo,
  required Ticket ticket,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _LeaveQueueSheet(repo: repo, ticket: ticket),
);

/// Follows the Ticket while it is open, as Staff may act on it meanwhile.
class _LeaveQueueSheet extends ConsumerWidget {
  const _LeaveQueueSheet({required this.repo, required this.ticket});

  final CustomerTicketRepository repo;
  final Ticket ticket;

  /// Another route may be on top, or this one already on its way out.
  void _close(BuildContext context) {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = liveTicketProvider((
      repository: repo,
      ticketId: ticket.ticketId,
    ));
    ref.listen(live, (_, state) {
      if (state is EndedTicket || state is LeavingTicket) _close(context);
    });
    final state = ref.watch(live);
    final current = state is LiveTicketPass ? state.ticket : null;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
        child: current?.status == TicketStatus.serving
            ? ServiceStartedMessage(onReturn: () => _close(context))
            : _Choice(
                ticket: ticket,
                onStay: () => _close(context),
                onLeave:
                    current != null && ref.watch(offlineGuardProvider).canMutate
                    ? () {
                        unawaited(
                          ref
                              .read(ticketSessionProvider(repo).notifier)
                              .leave(current),
                        );
                        _close(context);
                      }
                    : null,
              ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.ticket,
    required this.onStay,
    required this.onLeave,
  });

  final Ticket ticket;
  final VoidCallback onStay;
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Semantics(
          header: true,
          child: Text(
            messages.ticketLeaveTitle,
            style: theme.textTheme.titleLarge,
          ),
        ),
        Text(
          messages.ticketLeaveSubject(
            format.identifier(ticket.ticketNumber),
            ticket.queueName.resolveLocalized(messages),
          ),
          style: theme.textTheme.labelLarge,
        ),
        Text(
          messages.ticketLeaveWarning(
            format.durationMinutes(queueRejoinCooldown.inMinutes),
          ),
        ),
        DawrPrimaryButton(label: messages.ticketStay, onPressed: onStay),
        const Divider(height: PaperPassMetrics.xl),
        DawrDestructiveButton(label: messages.ticketLeave, onPressed: onLeave),
      ],
    );
  }
}
