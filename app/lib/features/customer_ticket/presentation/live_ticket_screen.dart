import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:dawr/features/customer_ticket/presentation/alerts_notice.dart';
import 'package:dawr/features/customer_ticket/presentation/leave_queue_button.dart';
import 'package:dawr/features/customer_ticket/presentation/leave_views.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/notification_access.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Customer's Live Ticket, addressed by Ticket ID.
class LiveTicketScreen extends ConsumerWidget {
  const LiveTicketScreen({
    required this.ticketId,
    required this.onBack,
    required this.onHome,
    required this.onHistory,
    super.key,
  });

  final String ticketId;
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    final messages = AppLocalizations.of(context)!;
    final state = repo == null
        ? null
        : ref.watch(liveTicketProvider((repository: repo, ticketId: ticketId)));
    final leave = state is LeavingTicket ? state.leave : null;
    // An outage gives the way back, as the reply may never come.
    final locked =
        leave is Leaving &&
        !ref.watch(offlineGuardProvider.select((status) => status.isOffline));
    return PopScope(
      canPop: !locked,
      child: Scaffold(
        key: const Key('live_ticket_screen'),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: locked ? null : BackButton(onPressed: onBack),
          title: Text(switch (leave) {
            null => messages.liveTicketTitle,
            LeftQueue() => messages.ticketLeaveReceiptTitle,
            _ => messages.ticketLeave,
          }),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            // Each new state is read from its top.
            key: ValueKey(leave.runtimeType),
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: repo == null
                ? const SizedBox.shrink()
                : _LiveTicketBody(
                    key: ValueKey((repo, ticketId)),
                    repo: repo,
                    ticketId: ticketId,
                    onHome: onHome,
                    onHistory: onHistory,
                  ),
          ),
        ),
      ),
    );
  }
}

class _LiveTicketBody extends ConsumerWidget {
  const _LiveTicketBody({
    required this.repo,
    required this.ticketId,
    required this.onHome,
    required this.onHistory,
    super.key,
  });

  final CustomerTicketRepository repo;
  final String ticketId;
  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      liveTicketProvider((repository: repo, ticketId: ticketId)),
    );
    final messages = AppLocalizations.of(context)!;
    return switch (state) {
      CheckingTicket() => TicketSkeleton(
        label: AppLocalizations.of(context)!.ticketChecking,
      ),
      LiveTicketPass(:final ticket, :final projection) => _pass(
        ref,
        ticket,
        projection,
      ),
      final EndedTicket ended => _Ended(
        // A new ending of the same Ticket is announced afresh.
        key: ValueKey(ended.ending.ticket.finalizedAt),
        repo: repo,
        ended: ended,
        onHistory: onHistory,
      ),
      LeavingTicket(:final leave) => LeaveView(
        repo: repo,
        leave: leave,
        onHome: onHome,
        onHistory: onHistory,
      ),
      NoSavedTicket() => const NoSavedTicketsState(),
      ExpiredSession() => const SessionExpiredState(),
      FailedTicketRead(:final error, :final read) => TicketRetry(
        message: ticketErrorMessage(context, error),
        retry: () => ref.invalidate(read),
      ),
      UnavailableTicket() => TicketMessageState(
        icon: Icons.link_off,
        title: messages.ticketUnavailableTitle,
        body: messages.ticketUnavailableBody,
        actions: [
          DawrPrimaryButton(label: messages.navCustomerHome, onPressed: onHome),
          DawrSecondaryButton(
            label: messages.navCustomerHistory,
            onPressed: onHistory,
          ),
        ],
      ),
    };
  }

  Widget _pass(
    WidgetRef ref,
    Ticket ticket,
    PublicQueueProjection? projection,
  ) {
    if (ticket.status == TicketStatus.called) ref.watch(ticketClockProvider);
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final leave = ref.watch(
      ticketSessionProvider(repo)
          .select((session) => session.leaves[ticket.ticketId]),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        PaperPass(
          ticket: ticket,
          projection: projection,
          now: ref.read(clockProvider).now(),
          announceCall: false,
          lastKnown: offline,
          takeReveal: () => ref
              .read(ticketSessionProvider(repo).notifier)
              .takeReveal(ticket.ticketId),
          onRefresh: offline
              ? ref.read(offlineGuardProvider.notifier).refresh
              : null,
          calledAgain: ref.watch(
            ticketSessionProvider(repo).select(
              (session) => session.calledAgain.contains(ticket.ticketId),
            ),
          ),
        ),
        if (offline && ticket.status == TicketStatus.waiting)
          const MayHaveBeenCalledNote(),
        if (ref.watch(alertsOffProvider))
          const AlertsNotice(key: ValueKey('alerts_notice')),
        if (leave != null) LeaveNotice(leave),
        LeaveQueueButton(repo: repo, ticket: ticket),
      ],
    );
  }
}

/// The same pass once the Ticket is over, with what is left to do.
class _Ended extends ConsumerStatefulWidget {
  const _Ended({
    required this.repo,
    required this.ended,
    required this.onHistory,
    super.key,
  });

  final CustomerTicketRepository repo;
  final EndedTicket ended;
  final VoidCallback onHistory;

  @override
  ConsumerState<_Ended> createState() => _EndedState();
}

class _EndedState extends ConsumerState<_Ended> {
  /// Keeps the confirmation on screen once the review is no longer awaited.
  bool _reviewedHere = false;

  /// Decided once, so that a rebuild does not take the announcement back.
  late final bool _announce;

  @override
  void initState() {
    super.initState();
    final session = ref.read(ticketSessionProvider(widget.repo).notifier);
    final ticket = widget.ended.ending.ticket;
    _announce = !session.wasHeard(ticket);
    session.hear(ticket);
  }

  @override
  Widget build(BuildContext context) {
    final EndedTicket(:ending, :projection) = widget.ended;
    final (:ticket, :canceledByClosure) = ending;
    final session = ref.read(ticketSessionProvider(widget.repo).notifier);
    final now = ref.read(clockProvider).now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        PaperPass(
          key: Key(
            ticket.status == TicketStatus.missed
                ? 'missed_ticket'
                : 'ended_ticket',
          ),
          ticket: ticket,
          projection: projection,
          now: now,
          canceledByClosure: canceledByClosure,
          announceOutcome: _announce,
          takeCompletion: () => session.takeCompletion(ticket.ticketId),
        ),
        if (_reviewedHere || isAwaitingReview(ticket, now))
          ReviewSubmissionCard(
            key: ValueKey('review_${ticket.ticketId}'),
            ticket: ticket,
            onSubmitted: (_) {
              // The notifier outlives this screen, which may be gone by now.
              session.markReviewed(ticket.ticketId);
              if (mounted) setState(() => _reviewedHere = true);
            },
          ),
        DawrSecondaryButton(
          label: AppLocalizations.of(context)!.navCustomerHistory,
          onPressed: widget.onHistory,
        ),
      ],
    );
  }
}
