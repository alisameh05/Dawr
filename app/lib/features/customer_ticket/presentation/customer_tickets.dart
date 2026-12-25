import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/alerts_notice.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/notification_access.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_card.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Home's cards for the active Tickets and the way to take another.
class CustomerTickets extends ConsumerWidget {
  const CustomerTickets({
    required this.onOpenTicket,
    required this.onScanQr,
    required this.onEnterCode,
    super.key,
  });

  final ValueChanged<String> onOpenTicket;
  final VoidCallback onScanQr;
  final VoidCallback onEnterCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    if (repo == null) return const SizedBox.shrink();
    return _TicketList(
      key: ObjectKey(repo),
      repo: repo,
      onOpenTicket: onOpenTicket,
      onScanQr: onScanQr,
      onEnterCode: onEnterCode,
    );
  }
}

/// The order the repository lists active Tickets in.
int _byJoining(Ticket a, Ticket b) {
  final byDate = a.joinedAt.compareTo(b.joinedAt);
  return byDate != 0 ? byDate : a.ticketId.compareTo(b.ticketId);
}

class _TicketList extends ConsumerStatefulWidget {
  const _TicketList({
    required this.repo,
    required this.onOpenTicket,
    required this.onScanQr,
    required this.onEnterCode,
    super.key,
  });
  final CustomerTicketRepository repo;
  final ValueChanged<String> onOpenTicket;
  final VoidCallback onScanQr;
  final VoidCallback onEnterCode;
  @override
  ConsumerState<_TicketList> createState() => _TicketListState();
}

class _TicketListState extends ConsumerState<_TicketList> {
  /// Set once the server has answered, so its empty list stays believable.
  bool _confirmed = false;

  TicketSessionNotifier get _session =>
      ref.read(ticketSessionProvider(widget.repo).notifier);

  String _unconfirmed(BuildContext context, Ticket ticket) {
    final messages = AppLocalizations.of(context)!;
    return messages.ticketOutcomeUnconfirmed(
      PaperPassFormat(messages.localeName).identifier(ticket.ticketNumber),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = activeTicketsProvider(widget.repo);
    final tickets = ref.watch(active);
    final session = ref.watch(ticketSessionProvider(widget.repo));
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final snapshot = tickets.value;
    // A list from before a Ticket ended may still name it, and one from before
    // a join does not name it yet.
    final listed = [
      if (snapshot != null)
        for (final ticket in {
          ...session.joined,
          for (final ticket in snapshot.data) ticket.ticketId: ticket,
        }.values)
          if (!session.endings.containsKey(ticket.ticketId)) ticket,
    ]..sort(_byJoining);
    final projections = [
      if (!tickets.hasError)
        for (final ticket in listed)
          ref.watch(
            projectionProvider((
              repository: widget.repo,
              queueId: ticket.queueId,
            )),
          ),
    ];
    if (isSessionExpired([tickets, ...projections]) ||
        session.departures.any((left) => isSignedOut(left.error))) {
      return const SessionExpiredState();
    }
    if (snapshot != null && !snapshot.isFromCache) _confirmed = true;
    final nothingSaved =
        offline &&
        (snapshot == null ||
            (!tickets.hasError &&
                !_confirmed &&
                snapshot.isFromCache &&
                listed.isEmpty));
    final loaded = !nothingSaved && !tickets.hasError && snapshot != null;
    final empty = loaded && listed.isEmpty;
    final messages = AppLocalizations.of(context)!;
    // Only navigates, so they stay usable offline. The server still decides the
    // limit, so a join can be refused for it too.
    final join = loaded && listed.length >= activeTicketLimit
        ? InfoNote(icon: Icons.info_outline, text: messages.homeTicketLimit)
        : _JoinActions(
            emphasizeScan: empty,
            onScanQr: widget.onScanQr,
            onEnterCode: widget.onEnterCode,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (nothingSaved)
          const NoSavedTicketsState()
        else if (tickets.hasError)
          TicketRetry(
            message: ticketErrorMessage(context, tickets.error!),
            retry: () => ref.invalidate(active),
          )
        else if (snapshot == null)
          const TicketSkeleton()
        else ...[
          for (final (:ticket, :error, :notFound) in session.departures)
            if (error != null || notFound)
              TicketRetry(
                key: ValueKey(ticket.ticketId),
                message: error != null
                    ? ticketErrorMessage(context, error)
                    : _unconfirmed(context, ticket),
                retry: () => _session.retry(ticket.ticketId),
              )
            else
              TicketSkeleton(key: ValueKey(ticket.ticketId)),
          for (final ending in session.cards)
            OutcomeCard(
              key: ValueKey('outcome_${ending.ticket.ticketId}'),
              ending: ending,
              heard: _session.wasHeard(ending.ticket),
              onTap: () {
                _session
                  ..hear(ending.ticket)
                  ..dismissCard(ending.ticket.ticketId);
                widget.onOpenTicket(ending.ticket.ticketId);
              },
              onDismiss: () => _session.dismissCard(ending.ticket.ticketId),
            ),
          if (empty)
            EmptyTickets(action: join)
          else
            for (final ticket in listed)
              _HomeCard(
                key: ValueKey(ticket.ticketId),
                repo: widget.repo,
                ticket: ticket,
                lastKnown: offline,
                calledAgain: session.calledAgain.contains(ticket.ticketId),
                onTap: () => widget.onOpenTicket(ticket.ticketId),
              ),
          if (offline &&
              listed.any((ticket) => ticket.status == TicketStatus.waiting))
            const MayHaveBeenCalledNote(),
        ],
        if (ref.watch(alertsOffProvider))
          const AlertsNotice(key: ValueKey('alerts_notice')),
        if (!empty) join,
      ],
    );
  }
}

class _HomeCard extends ConsumerWidget {
  const _HomeCard({
    required this.repo,
    required this.ticket,
    required this.lastKnown,
    required this.calledAgain,
    required this.onTap,
    super.key,
  });
  final CustomerTicketRepository repo;
  final Ticket ticket;
  final bool lastKnown;
  final bool calledAgain;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = projectionProvider((
      repository: repo,
      queueId: ticket.queueId,
    ));
    final projection = ref.watch(provider);
    if (projection.hasError) {
      return TicketRetry(
        message: ticketErrorMessage(context, projection.error!),
        retry: () => ref.invalidate(provider),
      );
    }
    return TicketCard(
      ticket: ticket,
      projection: projection.value?.data,
      lastKnown: lastKnown,
      calledAgain: calledAgain,
      onTap: onTap,
    );
  }
}

class _JoinActions extends StatelessWidget {
  const _JoinActions({
    required this.emphasizeScan,
    required this.onScanQr,
    required this.onEnterCode,
  });

  final bool emphasizeScan;
  final VoidCallback onScanQr;
  final VoidCallback onEnterCode;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scanButton = emphasizeScan
        ? DawrPrimaryButton(label: messages.scanQrAction, onPressed: onScanQr)
        : DawrSecondaryButton(
            label: messages.scanQrAction,
            onPressed: onScanQr,
          );
    final codeButton = DawrSecondaryButton(
      label: messages.enterCodeAction,
      onPressed: onEnterCode,
    );
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (largeText || constraints.maxWidth < 300) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [scanButton, codeButton],
          );
        }
        return Row(
          spacing: PaperPassMetrics.sm,
          children: [
            Expanded(child: scanButton),
            Expanded(child: codeButton),
          ],
        );
      },
    );
  }
}
