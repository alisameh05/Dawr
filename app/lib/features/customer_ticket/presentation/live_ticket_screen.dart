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
    required this.onOpenReview,
    super.key,
  });

  final String ticketId;
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onHistory;
  final ValueChanged<String> onOpenReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    final messages = AppLocalizations.of(context)!;
    if (repo != null) {
      // Not once it is on the way out, but still under the sheet.
      ref.read(ticketSessionProvider(repo).notifier).isShowing = (id) =>
          id == ticketId &&
          context.mounted &&
          (ModalRoute.of(context)?.isActive ?? true);
    }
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
            Leaving() ||
            LeaveUnconfirmed() ||
            ServiceStartedFirst() => messages.ticketLeave,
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
                    onOpenReview: onOpenReview,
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
    required this.onOpenReview,
    super.key,
  });

  final CustomerTicketRepository repo;
  final String ticketId;
  final VoidCallback onHome;
  final VoidCallback onHistory;
  final ValueChanged<String> onOpenReview;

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
      final LiveTicketPass pass => _LivePass(repo: repo, pass: pass),
      final EndedTicket ended => _Ended(
        // A new ending of the same Ticket is announced afresh.
        key: ValueKey(ended.ending.ticket.finalizedAt),
        repo: repo,
        ended: ended,
        onHistory: onHistory,
        onOpenReview: onOpenReview,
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
}

class _LivePass extends ConsumerStatefulWidget {
  const _LivePass({required this.repo, required this.pass});

  final CustomerTicketRepository repo;
  final LiveTicketPass pass;

  @override
  ConsumerState<_LivePass> createState() => _LivePassState();
}

class _LivePassState extends ConsumerState<_LivePass> {
  /// The setback this visit is the first to show, kept through its rebuilds.
  LeaveSetback? _setback;

  /// False from a setback until the Queue itself has news.
  bool _announceQueue = true;

  @override
  void initState() {
    super.initState();
    _takeSetback();
  }

  @override
  void didUpdateWidget(_LivePass oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.pass.projection?.status;
    if (before != null && before != widget.pass.projection?.status) {
      _announceQueue = true;
    }
    if (!identical(oldWidget.pass.setback, widget.pass.setback)) _takeSetback();
  }

  void _takeSetback() {
    final setback = widget.pass.setback;
    final session = ref.read(ticketSessionProvider(widget.repo).notifier);
    _setback = setback != null && session.takeSetback(setback) ? setback : null;
    if (_setback != null) _announceQueue = false;
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo;
    final LiveTicketPass(:ticket, :projection) = widget.pass;
    if (ticket.status == TicketStatus.called) ref.watch(ticketClockProvider);
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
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
          announceQueue: _announceQueue,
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
        if (_setback case final setback?)
          LeaveNotice(setback, key: ObjectKey(setback)),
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
    required this.onOpenReview,
    super.key,
  });

  final CustomerTicketRepository repo;
  final EndedTicket ended;
  final VoidCallback onHistory;
  final ValueChanged<String> onOpenReview;

  @override
  ConsumerState<_Ended> createState() => _EndedState();
}

class _EndedState extends ConsumerState<_Ended> {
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
    final reviewedInSession = ref.watch(
      ticketSessionProvider(widget.repo)
          .select((state) => state.reviewedIds.contains(ticket.ticketId)),
    );
    final effectiveTicket =
        reviewedInSession &&
            ticket.status == TicketStatus.completed &&
            !ticket.reviewed
        ? ticket.copyWith(status: ticket.status, reviewed: true)
        : ticket;
    final initialNow = ref.read(clockProvider).now();
    final now =
        visitReviewStatus(effectiveTicket, initialNow) ==
            VisitReviewStatus.eligible
        ? (ref.watch(ticketClockProvider).value ?? initialNow)
        : initialNow;
    final reviewStatus = visitReviewStatus(effectiveTicket, now);
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;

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
          ticket: effectiveTicket,
          projection: projection,
          now: now,
          canceledByClosure: canceledByClosure,
          announceOutcome: _announce,
          takeCompletion: () => session.takeCompletion(ticket.ticketId),
        ),
        if (reviewStatus == VisitReviewStatus.eligible)
          DawrPrimaryButton(
            key: const Key('leave_private_review_button'),
            label: messages.reviewLeaveAction,
            onPressed: () => widget.onOpenReview(ticket.ticketId),
          )
        else if (reviewStatus == VisitReviewStatus.reviewed)
          InfoNote(
            key: const Key('completion_reviewed_status'),
            icon: Icons.check_circle_outline,
            text: messages.historyReviewReviewed,
          )
        else if (reviewStatus == VisitReviewStatus.windowClosed)
          Row(
            key: const Key('completion_review_expired_status'),
            spacing: PaperPassMetrics.xs,
            children: [
              Icon(Icons.schedule, size: 18, color: colors.onWarning),
              Expanded(
                child: Text(
                  messages.historyReviewWindowClosed,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        DawrSecondaryButton(
          label: messages.navCustomerHistory,
          onPressed: widget.onHistory,
        ),
      ],
    );
  }
}
