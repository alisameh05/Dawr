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

/// Home's cards for the active Tickets and the code entry to take another.
class CustomerTickets extends ConsumerWidget {
  const CustomerTickets({required this.onOpenTicket, super.key});

  final ValueChanged<String> onOpenTicket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    if (repo == null) return const SizedBox.shrink();
    return _TicketList(
      key: ObjectKey(repo),
      repo: repo,
      onOpenTicket: onOpenTicket,
    );
  }
}

class _TicketList extends ConsumerStatefulWidget {
  const _TicketList({
    required this.repo,
    required this.onOpenTicket,
    super.key,
  });
  final CustomerTicketRepository repo;
  final ValueChanged<String> onOpenTicket;
  @override
  ConsumerState<_TicketList> createState() => _TicketListState();
}

class _TicketListState extends ConsumerState<_TicketList> {
  final _joinKey = GlobalKey();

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
    // A list from before a Ticket ended may still name it.
    final listed = [
      for (final ticket in snapshot?.data ?? const <Ticket>[])
        if (!session.endings.containsKey(ticket.ticketId)) ticket,
    ];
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
    final join = _JoinForm(key: _joinKey, repo: widget.repo);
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

class _JoinForm extends ConsumerStatefulWidget {
  const _JoinForm({required this.repo, super.key});
  final CustomerTicketRepository repo;
  @override
  ConsumerState<_JoinForm> createState() => _JoinFormState();
}

class _JoinFormState extends ConsumerState<_JoinForm> {
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  Object? _error;
  DateTime? _retryAt;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_busy ||
        !ref.read(offlineGuardProvider).canMutate ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _retryAt = null;
      _error = null;
    });
    try {
      await widget.repo.joinQueue(_code.text.trim().toUpperCase());
      if (mounted) _form.currentState?.reset();
    } catch (error) {
      if (!mounted) return;
      _error = error;
      if (error case ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': final int seconds},
      )) {
        _retryAt = ref
            .read(clockProvider)
            .now()
            .add(Duration(seconds: seconds));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = AppLocalizations.of(context)!;
    if (_retryAt != null) ref.watch(ticketClockProvider);
    final remaining =
        _retryAt?.difference(ref.read(clockProvider).now()).inMilliseconds ?? 0;
    final locked = remaining > 0;
    final error = locked
        ? ApiFailure(
            errorCode: 'rate_limited',
            params: {'retryAfterSeconds': (remaining / 1000).ceil()},
          )
        : _error;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          QueueCodeField(
            controller: _code,
            enabled: !_busy,
            onChanged: () => setState(() => _error = null),
          ),
          if (error != null && (locked || _retryAt == null))
            Semantics(
              liveRegion: true,
              child: Text(
                ticketErrorMessage(context, error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          DawrPrimaryButton(
            label: m.ticketJoin,
            onPressed:
                _busy || locked || !ref.watch(offlineGuardProvider).canMutate
                ? null
                : _join,
          ),
        ],
      ),
    );
  }
}
