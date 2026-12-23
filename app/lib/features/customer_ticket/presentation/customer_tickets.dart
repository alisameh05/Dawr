import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_card.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_outcome.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/reviews/reviews.dart';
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
  final _departed = <String, Ticket>{};
  final _joinKey = GlobalKey();

  /// Set once the server has answered, so its empty list stays believable.
  bool _confirmed = false;

  FutureProvider<Ticket?> _ending(Ticket old) =>
      finalTicketProvider((repository: widget.repo, ticketId: old.ticketId));

  @override
  Widget build(BuildContext context) {
    final active = activeTicketsProvider(widget.repo);
    ref.listen(active, (before, after) {
      if (after is! AsyncData<LiveSnapshot<List<Ticket>>>) return;
      for (final current in after.value.data) {
        _departed.remove(current.queueId);
      }
      for (final old in before?.value?.data ?? const <Ticket>[]) {
        if ((old.status == TicketStatus.called ||
                old.status == TicketStatus.serving) &&
            !after.value.data.any((t) => t.queueId == old.queueId)) {
          _departed[old.queueId] = old;
          // A covered Home may still hold this Ticket's previous ending.
          ref.invalidate(_ending(old));
        }
      }
    });
    // Listened to here because a covered Home's watches are paused.
    ref.listen(offlineGuardProvider.select((status) => status.isOffline), (
      before,
      offline,
    ) {
      if (before != true || offline) return;
      for (final old in _departed.values) {
        final provider = _ending(old);
        // Only a recall reverses an ending, and only a Missed one.
        final status = ref.read(provider).value?.status;
        if (status == null || status == TicketStatus.missed) {
          ref.invalidate(provider);
        }
      }
    });
    final tickets = ref.watch(active);
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final snapshot = tickets.value;
    final projections = [
      if (!tickets.hasError)
        for (final ticket in snapshot?.data ?? const <Ticket>[])
          ref.watch(
            projectionProvider((
              repository: widget.repo,
              queueId: ticket.queueId,
            )),
          ),
    ];
    final endings = [
      for (final old in _departed.values) ref.watch(_ending(old)),
    ];
    if (isSessionExpired([tickets, ...projections, ...endings])) {
      return const SessionExpiredState();
    }
    if (snapshot != null && !snapshot.isFromCache) _confirmed = true;
    final nothingSaved =
        offline &&
        (snapshot == null ||
            (!tickets.hasError &&
                !_confirmed &&
                snapshot.isFromCache &&
                snapshot.data.isEmpty));
    final loaded = !nothingSaved && !tickets.hasError && snapshot != null;
    final empty = loaded && snapshot.data.isEmpty;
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
          for (final old in _departed.values)
            _FinalStatus(
              key: ValueKey(old.ticketId),
              ticket: old,
              repo: widget.repo,
            ),
          if (empty)
            EmptyTickets(action: join)
          else
            for (final ticket in snapshot.data)
              _HomeCard(
                key: ValueKey(ticket.ticketId),
                repo: widget.repo,
                ticket: ticket,
                lastKnown: offline,
                onTap: () => widget.onOpenTicket(ticket.ticketId),
              ),
          if (offline &&
              snapshot.data.any(
                (ticket) => ticket.status == TicketStatus.waiting,
              ))
            const MayHaveBeenCalledNote(),
        ],
        if (!empty) join,
      ],
    );
  }
}

// API-23 removes terminal Tickets. Only API-28 can confirm why they left.
class _FinalStatus extends ConsumerWidget {
  const _FinalStatus({required this.ticket, required this.repo, super.key});
  final CustomerTicketRepository repo;
  final Ticket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = finalTicketProvider((
      repository: repo,
      ticketId: ticket.ticketId,
    ));
    final result = ref.watch(provider);
    if (result.hasError) {
      return TicketRetry(
        message: ticketErrorMessage(context, result.error!),
        retry: () => ref.invalidate(provider),
      );
    }
    // A re-read keeps the previous answer on screen until the new one is in.
    if (result.isLoading && !result.hasValue) return const TicketSkeleton();
    final finalTicket = result.value;
    if (finalTicket == null) {
      return const SizedBox.shrink();
    }
    if (isAwaitingReview(finalTicket, ref.read(clockProvider).now())) {
      return ReviewSubmissionCard(
        key: ValueKey('review_${finalTicket.ticketId}'),
        ticket: finalTicket,
      );
    }
    if (finalTicket.status != TicketStatus.missed) {
      return const SizedBox.shrink();
    }
    return TicketOutcomePass(finalTicket);
  }
}

class _HomeCard extends ConsumerWidget {
  const _HomeCard({
    required this.repo,
    required this.ticket,
    required this.lastKnown,
    required this.onTap,
    super.key,
  });
  final CustomerTicketRepository repo;
  final Ticket ticket;
  final bool lastKnown;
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
