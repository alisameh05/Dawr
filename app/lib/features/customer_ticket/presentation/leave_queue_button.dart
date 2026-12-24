import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LeaveQueueButton extends ConsumerStatefulWidget {
  const LeaveQueueButton({required this.repo, required this.ticket, super.key});

  final CustomerTicketRepository repo;
  final Ticket ticket;

  @override
  ConsumerState<LeaveQueueButton> createState() => _LeaveQueueButtonState();
}

class _LeaveQueueButtonState extends ConsumerState<LeaveQueueButton> {
  bool _leaving = false;

  bool get _canLeave =>
      widget.ticket.status == TicketStatus.waiting ||
      widget.ticket.status == TicketStatus.called;

  Future<void> _leave() async {
    if (_leaving || !_canLeave || !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final messages = AppLocalizations.of(context)!;
    final duration = PaperPassFormat(
      Localizations.localeOf(context).languageCode,
    ).durationMinutes(queueRejoinCooldown.inMinutes);
    try {
      final confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (context) => Consumer(
          builder: (context, ref, _) => SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.md,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      messages.ticketLeaveTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text(messages.ticketLeaveWarning(duration)),
                  DawrPrimaryButton(
                    label: messages.ticketStay,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                  DawrDestructiveButton(
                    label: messages.ticketLeave,
                    onPressed: ref.watch(offlineGuardProvider).canMutate
                        ? () => Navigator.of(context).pop(true)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (confirmed == true &&
          mounted &&
          _canLeave &&
          ref.read(offlineGuardProvider).canMutate) {
        setState(() => _leaving = true);
        // Read first: the ending can remove this button before the answer.
        final session = ref.read(ticketSessionProvider(widget.repo).notifier);
        final ticketId = widget.ticket.ticketId;
        await widget.repo.cancelTicket(ticketId);
        session.recordLeave(ticketId);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ticketErrorMessage(context, error))),
      );
    } finally {
      if (mounted && _leaving) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    final messages = AppLocalizations.of(context)!;
    final button = DawrSecondaryButton(
      label: _leaving ? messages.ticketLeaving : messages.ticketLeave,
      onPressed: !_leaving && canMutate && _canLeave ? _leave : null,
    );
    if (widget.ticket.status != TicketStatus.serving) return button;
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
