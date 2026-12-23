import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/leave_queue_button.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_outcome.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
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
    return Scaffold(
      key: const Key('live_ticket_screen'),
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: Text(AppLocalizations.of(context)!.liveTicketTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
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
      EndedTicket(:final ticket, :final canceledByClosure) => _ended(
        ref,
        ticket,
        canceledByClosure,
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

  Widget _ended(WidgetRef ref, Ticket ticket, bool canceledByClosure) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: PaperPassMetrics.md,
    children: [
      TicketOutcomePass(ticket, canceledByClosure: canceledByClosure),
      if (isAwaitingReview(ticket, ref.read(clockProvider).now()))
        ReviewSubmissionCard(
          key: ValueKey('review_${ticket.ticketId}'),
          ticket: ticket,
          // Home may hold this outcome from before the review was sent.
          onSubmitted: (_) => ref.invalidate(
            finalTicketProvider((repository: repo, ticketId: ticket.ticketId)),
          ),
        ),
    ],
  );

  Widget _pass(
    WidgetRef ref,
    Ticket ticket,
    PublicQueueProjection? projection,
  ) {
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
          lastKnown: offline,
        ),
        if (offline && ticket.status == TicketStatus.waiting)
          const MayHaveBeenCalledNote(),
        LeaveQueueButton(repo: repo, ticket: ticket),
      ],
    );
  }
}
