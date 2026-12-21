import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/features/queue_ops/presentation/staff_action_dock.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Staff desk for one Queue (SPEC-3.1.7): live Queue state, the Ticket at
/// the desk, the waiting rows and the fixed action dock.
class StaffQueuePanel extends ConsumerStatefulWidget {
  const StaffQueuePanel({
    required this.orgId,
    required this.queueId,
    required this.notConnected,
    this.footer,
    super.key,
  });

  final String orgId;
  final String queueId;

  /// Shown when the fake data source has no such Organization or Queue yet
  /// (`not_found`), instead of an error: there is nothing to operate.
  final Widget notConnected;

  /// Optional content scrolled after the waiting rows.
  final Widget? footer;

  @override
  ConsumerState<StaffQueuePanel> createState() => _StaffQueuePanelState();
}

class _StaffQueuePanelState extends ConsumerState<StaffQueuePanel> {
  /// `requestId` per pending intent: a retry of the same tap resends the same
  /// id so the backend returns the original result (API-19, API-21).
  final _requestIds = <String, String>{};
  bool _busy = false;

  /// Latest outcome, shown above the dock so nothing covers the dock itself.
  ({String text, bool isError})? _notice;

  String _requestIdFor(String intent) => _requestIds.putIfAbsent(
    intent,
    () => ref.read(requestIdGeneratorProvider).next(),
  );

  Future<void> _perform(String intent, Future<void> Function() command) async {
    if (_busy) return;
    final messages = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await command();
      _requestIds.remove(intent);
    } on ApiFailure catch (failure) {
      // Business failures are final; only transport-style failures reuse the
      // requestId on the next tap.
      if (failure.errorCode != 'internal_error' &&
          failure.errorCode != 'service_unavailable') {
        _requestIds.remove(intent);
      }
      if (mounted) {
        _notice = (
          text: errorPresenterFor(messages).present(failure),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advance(
    String intent,
    AdvanceAction action, {
    String? ticketId,
  }) => _perform(intent, () async {
    final repository = ref.read(queueOpsRepositoryProvider)!;
    await repository.advanceTicket(
      orgId: widget.orgId,
      queueId: widget.queueId,
      action: action,
      requestId: action == AdvanceAction.callNext
          ? _requestIdFor(intent)
          : null,
      ticketId: ticketId,
    );
  });

  Future<void> _transition(QueueTransitionAction action) =>
      _perform('transition:${action.name}', () async {
        await ref
            .read(queueOpsRepositoryProvider)!
            .transitionQueueStatus(
              orgId: widget.orgId,
              queueId: widget.queueId,
              action: action,
            );
      });

  Future<void> _addWalkIn() async {
    final result = await showWalkInSheet(context);
    if (result == null || !mounted) return;
    final label = result.label?.trim();
    final intent = 'walkIn:${label ?? ''}';
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    await _perform(intent, () async {
      final ticket = await ref
          .read(queueOpsRepositoryProvider)!
          .addWalkInTicket(
            requestId: _requestIdFor(intent),
            orgId: widget.orgId,
            queueId: widget.queueId,
            walkInLabel: label == null || label.isEmpty ? null : label,
          );
      if (mounted) {
        _notice = (
          text: messages.staffWalkInAdded(
            format.identifier(ticket.ticketNumber),
          ),
          isError: false,
        );
      }
    });
  }

  Future<void> _markAbsent(Ticket ticket) async {
    final format = PaperPassFormat(AppLocalizations.of(context)!.localeName);
    final confirmed = await showMarkAbsentSheet(
      context,
      ticketLabel: format.identifier(ticket.ticketNumber),
    );
    if (!confirmed || !mounted) return;
    await _advance(
      'skip:${ticket.ticketId}',
      AdvanceAction.skip,
      ticketId: ticket.ticketId,
    );
  }

  Future<void> _closeQueue({required bool servingTicket}) async {
    final action = await showCloseQueueSheet(
      context,
      servingTicket: servingTicket,
    );
    if (action == null || !mounted) return;
    await _transition(action);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final queues = ref.watch(organizationAndQueuesProvider(widget.orgId));
    return queues.when(
      loading: () => _DeskMessage(
        child: Text(
          messages.staffDeskLoading,
          key: const Key('staff_desk_loading'),
        ),
      ),
      error: (error, _) => _isNotFound(error)
          ? widget.notConnected
          : _DeskFailure(
              error: error,
              retry: () => ref.invalidate(organizationAndQueuesProvider),
            ),
      data: (data) {
        final queue = data.queues
            .where((candidate) => candidate.queueId == widget.queueId)
            .firstOrNull;
        if (queue == null) return widget.notConnected;
        return _buildDesk(context, queue);
      },
    );
  }

  Widget _buildDesk(BuildContext context, QueueConfig queue) {
    final sessionId = queue.currentSessionId;
    final AsyncValue<List<Ticket>> tickets = sessionId == null
        ? const AsyncData(<Ticket>[])
        : ref.watch(
            deskTicketsProvider((
              orgId: widget.orgId,
              queueId: widget.queueId,
              sessionId: sessionId,
            )),
          );
    return tickets.when(
      loading: () => _DeskMessage(
        child: Text(
          AppLocalizations.of(context)!.staffDeskLoading,
          key: const Key('staff_desk_loading'),
        ),
      ),
      error: (error, _) => _DeskFailure(
        error: error,
        retry: () => ref.invalidate(deskTicketsProvider),
      ),
      data: (list) => _DeskBody(
        queue: queue,
        tickets: list,
        busy: _busy,
        notice: _notice,
        footer: widget.footer,
        onCallNext: () =>
            _advance('callNext:${queue.queueId}', AdvanceAction.callNext),
        onStartServing: (ticket) => _advance(
          'start:${ticket.ticketId}',
          AdvanceAction.startServing,
          ticketId: ticket.ticketId,
        ),
        onComplete: (ticket) => _advance(
          'complete:${ticket.ticketId}',
          AdvanceAction.complete,
          ticketId: ticket.ticketId,
        ),
        onOpen: () => _transition(QueueTransitionAction.open),
        onPause: () => _transition(QueueTransitionAction.pause),
        onResume: () => _transition(QueueTransitionAction.resume),
        onAddWalkIn: _addWalkIn,
        onMarkAbsent: _markAbsent,
        onClose: (servingTicket) => _closeQueue(servingTicket: servingTicket),
      ),
    );
  }
}

class _DeskBody extends ConsumerWidget {
  const _DeskBody({
    required this.queue,
    required this.tickets,
    required this.busy,
    required this.notice,
    required this.footer,
    required this.onCallNext,
    required this.onStartServing,
    required this.onComplete,
    required this.onOpen,
    required this.onPause,
    required this.onResume,
    required this.onAddWalkIn,
    required this.onMarkAbsent,
    required this.onClose,
  });

  final QueueConfig queue;
  final List<Ticket> tickets;
  final bool busy;
  final ({String text, bool isError})? notice;
  final Widget? footer;
  final VoidCallback onCallNext;
  final void Function(Ticket) onStartServing;
  final void Function(Ticket) onComplete;
  final VoidCallback onOpen;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onAddWalkIn;
  final void Function(Ticket) onMarkAbsent;
  final void Function(bool servingTicket) onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final canMutate = ref.watch(queueOpsCanMutateProvider) && !busy;

    final active = tickets
        .where(
          (t) =>
              t.status == TicketStatus.called ||
              t.status == TicketStatus.serving,
        )
        .firstOrNull;
    final waiting = tickets
        .where((t) => t.status == TicketStatus.waiting)
        .toList();
    final status = queue.status;

    final String? primaryLabel;
    final VoidCallback? onPrimary;
    if (status == QueueStatus.closed) {
      primaryLabel = messages.staffActionOpenQueue;
      onPrimary = onOpen;
    } else if (active?.status == TicketStatus.serving) {
      primaryLabel = messages.staffActionComplete;
      onPrimary = () => onComplete(active!);
    } else if (active?.status == TicketStatus.called) {
      primaryLabel = messages.staffActionStartServing;
      onPrimary = () => onStartServing(active!);
    } else {
      primaryLabel = messages.staffActionCallNext;
      onPrimary = waiting.isEmpty ? null : onCallNext;
    }

    final secondary = <DockAction>[
      if (status == QueueStatus.open)
        (
          key: const Key('staff_action_walkin'),
          label: messages.staffActionAddWalkIn,
          onPressed: onAddWalkIn,
          destructive: false,
        ),
      if (active?.status == TicketStatus.called)
        (
          key: const Key('staff_action_absent'),
          label: messages.staffActionMarkAbsent,
          onPressed: () => onMarkAbsent(active!),
          destructive: false,
        ),
      if (status == QueueStatus.open)
        (
          key: const Key('staff_action_pause'),
          label: messages.staffActionPause,
          onPressed: onPause,
          destructive: false,
        ),
      if (status == QueueStatus.paused)
        (
          key: const Key('staff_action_resume'),
          label: messages.staffActionResume,
          onPressed: onResume,
          destructive: false,
        ),
      if (status != QueueStatus.closed)
        (
          key: const Key('staff_action_close'),
          label: messages.staffActionCloseQueue,
          onPressed: () => onClose(active?.status == TicketStatus.serving),
          destructive: true,
        ),
    ];

    final queueName = BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              key: const Key('staff_desk_list'),
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              children: [
                Semantics(
                  header: true,
                  child: Text(queueName, style: theme.textTheme.titleLarge),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: QueueStatusRibbon(status),
                ),
                const SizedBox(height: PaperPassMetrics.lg),
                Semantics(
                  header: true,
                  child: Text(
                    messages.staffActiveHeading,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                if (active == null)
                  Text(
                    messages.staffNoActiveTicket,
                    key: const Key('staff_no_active'),
                    style: theme.textTheme.bodyMedium,
                  )
                else
                  _TicketRow(
                    key: const Key('staff_active_ticket'),
                    ticket: active,
                    format: format,
                    emphasized: true,
                  ),
                const SizedBox(height: PaperPassMetrics.lg),
                Semantics(
                  header: true,
                  child: Text(
                    messages.staffWaitingHeading(format.count(waiting.length)),
                    key: const Key('staff_waiting_heading'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                if (waiting.isEmpty)
                  Text(
                    messages.staffNoWaiting,
                    style: theme.textTheme.bodyMedium,
                  )
                else
                  for (final ticket in waiting)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: PaperPassMetrics.sm,
                      ),
                      child: _TicketRow(
                        key: Key('staff_waiting_${ticket.ticketId}'),
                        ticket: ticket,
                        format: format,
                      ),
                    ),
                if (footer != null) ...[
                  const SizedBox(height: PaperPassMetrics.lg),
                  footer!,
                ],
              ],
            ),
          ),
          if (notice case final notice?) _NoticeBanner(notice: notice),
          StaffActionDock(
            primaryLabel: primaryLabel,
            onPrimary: onPrimary,
            secondary: secondary,
            enabled: canMutate,
            maxHeight: constraints.maxHeight * 0.45,
          ),
        ],
      ),
    );
  }
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({
    required this.ticket,
    required this.format,
    this.emphasized = false,
    super.key,
  });

  final Ticket ticket;
  final PaperPassFormat format;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = ticket.displayLabel?.trim();
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: emphasized ? scheme.surfaceContainer : null,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(
            color: emphasized ? scheme.outline : scheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: PaperPassMetrics.md,
                runSpacing: PaperPassMetrics.xs,
                children: [
                  Text(
                    format.identifier(ticket.ticketNumber),
                    style: PaperPassTypography.identifier.copyWith(
                      color: scheme.onSurface,
                      fontSize: emphasized ? 28 : 20,
                      height: emphasized ? 36 / 28 : 28 / 20,
                    ),
                  ),
                  if (emphasized) TicketStatusBadge(ticket.status),
                ],
              ),
              if (ticket.isWalkIn)
                Text(
                  messages.staffWalkInBadge,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (label != null && label.isNotEmpty)
                Text(label, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeskMessage extends StatelessWidget {
  const _DeskMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
    child: Semantics(liveRegion: true, child: child),
  );
}

class _DeskFailure extends StatelessWidget {
  const _DeskFailure({required this.error, required this.retry});

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final text = error is ApiFailure
        ? errorPresenterFor(messages).present(error as ApiFailure)
        : messages.errorGeneric;
    return Padding(
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: TicketRetry(message: text, retry: retry),
    );
  }
}

bool _isNotFound(Object error) =>
    error is ApiFailure && error.errorCode == 'not_found';

/// Outcome of the last action, announced politely above the dock.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice});

  final ({String text, bool isError}) notice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = notice.isError ? scheme.error : scheme.onSurface;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.pageMargin,
          vertical: PaperPassMetrics.sm,
        ),
        child: Row(
          children: [
            Icon(
              notice.isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_outline_rounded,
              color: color,
              size: 20,
            ),
            const SizedBox(width: PaperPassMetrics.sm),
            Expanded(
              child: Text(
                notice.text,
                key: const Key('staff_notice'),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
