import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CustomerTickets extends ConsumerWidget {
  const CustomerTickets({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    if (repo == null) return const SizedBox.shrink();
    return _TicketList(key: ObjectKey(repo), repo: repo);
  }
}

String _message(BuildContext context, Object error) {
  final m = AppLocalizations.of(context)!;
  return error is ApiFailure
      ? errorPresenterFor(m).present(error)
      : m.errorGeneric;
}

class _TicketList extends ConsumerStatefulWidget {
  const _TicketList({required this.repo, super.key});
  final CustomerTicketRepository repo;
  @override
  ConsumerState<_TicketList> createState() => _TicketListState();
}

class _TicketListState extends ConsumerState<_TicketList> {
  final _departed = <String, Ticket>{};
  final _joinKey = GlobalKey();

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
        }
      }
    });
    final tickets = ref.watch(active);
    final join = _JoinForm(key: _joinKey, repo: widget.repo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (tickets.hasError)
          TicketRetry(
            message: _message(context, tickets.error!),
            retry: () => ref.invalidate(active),
          )
        else if (!tickets.hasValue)
          const TicketSkeleton()
        else ...[
          for (final old in _departed.values)
            _FinalStatus(
              key: ValueKey(old.ticketId),
              ticket: old,
              repo: widget.repo,
            ),
          if (tickets.requireValue.data.isEmpty)
            EmptyTickets(action: join)
          else
            for (final ticket in tickets.requireValue.data)
              _LivePass(
                key: ValueKey(ticket.ticketId),
                repo: widget.repo,
                ticket: ticket,
              ),
        ],
        if (tickets.value?.data.isEmpty != true || tickets.hasError) join,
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
        message: _message(context, result.error!),
        retry: () => ref.invalidate(provider),
      );
    }
    if (result.isLoading) return const TicketSkeleton();
    final finalTicket = result.value;
    if (finalTicket == null) {
      return const SizedBox.shrink();
    }
    final completedAt = finalTicket.completedAt;
    if (finalTicket.status == TicketStatus.completed &&
        !finalTicket.reviewed &&
        completedAt != null &&
        !ref
            .read(clockProvider)
            .now()
            .isAfter(completedAt.add(ReviewContractLimits.eligibilityWindow))) {
      return ReviewSubmissionCard(
        key: ValueKey('review_${finalTicket.ticketId}'),
        ticket: finalTicket,
      );
    }
    if (finalTicket.status != TicketStatus.missed) {
      return const SizedBox.shrink();
    }
    return _MissedTicket(finalTicket);
  }
}

class _MissedTicket extends StatelessWidget {
  const _MissedTicket(this.ticket);

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return PassSurface(
      key: const Key('missed_ticket'),
      stub: Text(
        messages.ticketMissedBody,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
      ),
      child: Column(
        children: [
          Text(
            BilingualName(
              arabic: ticket.orgNameAr,
              english: ticket.orgNameEn,
            ).resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
          Text(
            BilingualName(
              arabic: ticket.queueNameAr,
              english: ticket.queueNameEn,
            ).resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(color: colors.onPass),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          TicketStatusBadge(ticket.status),
          const SizedBox(height: PaperPassMetrics.sm),
          TicketNumber(ticket.ticketNumber, compact: true),
        ],
      ),
    );
  }
}

class _LivePass extends ConsumerWidget {
  const _LivePass({required this.repo, required this.ticket, super.key});
  final CustomerTicketRepository repo;
  final Ticket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = projectionProvider((
      repository: repo,
      queueId: ticket.queueId,
    ));
    final projection = ref.watch(provider);
    if (projection.hasError) {
      return TicketRetry(
        message: _message(context, projection.error!),
        retry: () => ref.invalidate(provider),
      );
    }
    if (!projection.hasValue) return const TicketSkeleton();
    final data = projection.requireValue.data;
    if (ticket.status == TicketStatus.called) ref.watch(ticketClockProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        PaperPass(
          ticket: ticket,
          projection: data,
          now: ref.read(clockProvider).now(),
          announceCall: false,
        ),
        _LeaveQueue(repo: repo, ticket: ticket),
      ],
    );
  }
}

class _LeaveQueue extends ConsumerStatefulWidget {
  const _LeaveQueue({required this.repo, required this.ticket});

  final CustomerTicketRepository repo;
  final Ticket ticket;

  @override
  ConsumerState<_LeaveQueue> createState() => _LeaveQueueState();
}

class _LeaveQueueState extends ConsumerState<_LeaveQueue> {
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
        await widget.repo.cancelTicket(widget.ticket.ticketId);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_message(context, error))));
    } finally {
      if (mounted && _leaving) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canMutate = ref.watch(offlineGuardProvider).canMutate;
    final messages = AppLocalizations.of(context)!;
    return DawrSecondaryButton(
      label: _leaving ? messages.ticketLeaving : messages.ticketLeave,
      onPressed: !_leaving && canMutate && _canLeave ? _leave : null,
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
                _message(context, error),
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
