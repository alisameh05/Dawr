import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/features/queue_ops/presentation/staff_action_dock.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Closes any modal sheet or dialog pushed above the active page route,
/// leaving the page itself mounted so it can render its new state.
void dismissOpenOverlays(BuildContext context) {
  final navigator = Navigator.maybeOf(context);
  if (navigator == null || !navigator.mounted) return;
  navigator.popUntil((route) => route.isFirst || route.settings is Page);
}

/// The shared live desk for one Queue (SPEC-3.1.7, SPEC-3.3.3): live Queue
/// state, the Ticket at the desk, the waiting rows and the fixed action dock.
/// Used identically by both Staff and Admins.
class StaffQueuePanel extends ConsumerStatefulWidget {
  const StaffQueuePanel({
    required this.orgId,
    required this.queueId,
    required this.notConnected,
    this.footer,
    this.onAccessChanged,
    super.key,
  });

  final String orgId;
  final String queueId;

  /// Shown when the fake data source has no such Organization or Queue yet
  /// (`not_found`), instead of an error: there is nothing to operate.
  final Widget notConnected;

  /// Optional content scrolled after the waiting rows.
  final Widget? footer;

  /// Notifies the host screen when live Queue access is lost (`true`) or
  /// confirmed (`false`) on either the Organization or Ticket stream, so a
  /// detail header can hide the Queue name immediately.
  final ValueChanged<bool>? onAccessChanged;

  @override
  ConsumerState<StaffQueuePanel> createState() => _StaffQueuePanelState();
}

class _StaffQueuePanelState extends ConsumerState<StaffQueuePanel> {
  /// `requestId` of a Call Next that may need a retry. It is kept only after a
  /// failure whose outcome is unknown, so the retry returns the original
  /// result (API-21); a fresh tap after any other outcome gets a new id.
  String? _callNextRequestId;

  /// A Walk-in submission that failed with an unknown outcome, retried from
  /// the same sheet with the same label (API-19). Closing the sheet or
  /// editing the label starts a new submission with a new id.
  ({String requestId, String label})? _walkInRetry;

  bool _busy = false;
  bool _ticketAccessLost = false;

  @override
  void didUpdateWidget(StaffQueuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _ticketAccessLost = false;
    }
  }

  /// Latest outcome, shown above the dock so nothing covers the dock itself.
  ({String text, bool isError})? _notice;

  /// Runs [command] with one action in flight, announcing a failure.
  ///
  /// Returns the failure, or `null` on success.
  Future<Object?> _perform(Future<void> Function() command) async {
    if (_busy || !ref.read(queueOpsCanMutateProvider)) return null;
    final messages = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _notice = null;
    });
    Object? failed;
    try {
      await command();
    } on Object catch (failure) {
      failed = failure;
      if (mounted) {
        _notice = (text: _failureText(messages, failure), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return failed;
  }

  Future<void> _advance(AdvanceAction action, {String? ticketId}) async {
    if (_busy || !ref.read(queueOpsCanMutateProvider)) return;
    if (action != AdvanceAction.callNext) {
      await _perform(() async {
        final repo = ref.read(queueOpsRepositoryProvider);
        if (repo == null) return;
        await repo.advanceTicket(
          orgId: widget.orgId,
          queueId: widget.queueId,
          action: action,
          ticketId: ticketId,
        );
      });
      return;
    }
    final requestId = _callNextRequestId ??= ref
        .read(requestIdGeneratorProvider)
        .next();
    final failure = await _perform(() async {
      final repo = ref.read(queueOpsRepositoryProvider);
      if (repo == null) return;
      await repo.advanceTicket(
        orgId: widget.orgId,
        queueId: widget.queueId,
        action: action,
        requestId: requestId,
      );
    });
    if (failure == null || !_outcomeUnknown(failure)) _callNextRequestId = null;
  }

  Future<void> _transition(QueueTransitionAction action) => _perform(() async {
    final repo = ref.read(queueOpsRepositoryProvider);
    if (repo == null) return;
    await repo.transitionQueueStatus(
      orgId: widget.orgId,
      queueId: widget.queueId,
      action: action,
    );
  });

  Future<void> _addWalkIn() async {
    await showWalkInSheet(context, submit: _submitWalkIn);
    _walkInRetry = null;
  }

  /// Sends one Walk-in; returns the failure text for the sheet, or `null`.
  Future<String?> _submitWalkIn(String rawLabel) async {
    final messages = AppLocalizations.of(context)!;
    if (!ref.read(queueOpsCanMutateProvider)) return messages.offlineUnknown;
    final repo = ref.read(queueOpsRepositoryProvider);
    if (repo == null) {
      return _failureText(
        messages,
        const ApiFailure(errorCode: 'unauthenticated'),
      );
    }
    final format = PaperPassFormat(messages.localeName);
    final label = rawLabel.trim();
    final retry = _walkInRetry;
    final requestId = retry != null && retry.label == label
        ? retry.requestId
        : ref.read(requestIdGeneratorProvider).next();
    try {
      final ticket = await repo.addWalkInTicket(
        requestId: requestId,
        orgId: widget.orgId,
        queueId: widget.queueId,
        walkInLabel: label.isEmpty ? null : label,
      );
      _walkInRetry = null;
      if (mounted) {
        setState(() {
          _notice = (
            text: messages.staffWalkInAdded(
              format.identifier(ticket.ticketNumber),
            ),
            isError: false,
          );
        });
      }
      return null;
    } on Object catch (failure) {
      _walkInRetry = _outcomeUnknown(failure)
          ? (requestId: requestId, label: label)
          : null;
      return _failureText(messages, failure);
    }
  }

  Future<void> _markAbsent(Ticket ticket) async {
    final format = PaperPassFormat(AppLocalizations.of(context)!.localeName);
    final confirmed = await showMarkAbsentSheet(
      context,
      ticketLabel: format.identifier(ticket.ticketNumber),
    );
    if (!confirmed || !mounted) return;
    await _advance(AdvanceAction.skip, ticketId: ticket.ticketId);
  }

  Future<void> _closeQueue({
    required bool servingTicket,
    required bool draining,
  }) async {
    final action = await showCloseQueueSheet(
      context,
      servingTicket: servingTicket,
      draining: draining,
    );
    if (action == null || !mounted) return;
    await _transition(action);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        final lost = switch (next) {
          AsyncData(:final value) => !value.queues.any(
            (candidate) =>
                candidate.queueId == widget.queueId && !candidate.archived,
          ),
          AsyncError(:final error) => _isAccessLost(error),
          _ => false,
        };
        if (lost && mounted) {
          dismissOpenOverlays(context);
          widget.onAccessChanged?.call(true);
        } else if (!lost &&
            next is AsyncData &&
            !_ticketAccessLost &&
            mounted) {
          widget.onAccessChanged?.call(false);
        }
      },
    );
    final queues = ref.watch(organizationAndQueuesProvider(widget.orgId));
    return queues.when(
      loading: () => _DeskMessage(
        child: Text(
          messages.staffDeskLoading,
          key: const Key('staff_desk_loading'),
        ),
      ),
      error: (error, _) => _isAccessLost(error)
          ? widget.notConnected
          : _DeskFailure(
              error: error,
              retry: () =>
                  ref.invalidate(organizationAndQueuesProvider(widget.orgId)),
            ),
      data: (data) {
        final queue = data.queues
            .where(
              (candidate) =>
                  candidate.queueId == widget.queueId && !candidate.archived,
            )
            .firstOrNull;
        if (queue == null) return widget.notConnected;
        return _buildDesk(context, data.organization, queue);
      },
    );
  }

  Widget _buildDesk(
    BuildContext context,
    Organization organization,
    QueueConfig queue,
  ) {
    final sessionId = queue.currentSessionId;
    final ticketsKey = sessionId == null
        ? null
        : (orgId: widget.orgId, queueId: widget.queueId, sessionId: sessionId);
    if (ticketsKey != null) {
      ref.listen<AsyncValue<List<Ticket>>>(deskTicketsProvider(ticketsKey), (
        _,
        next,
      ) {
        if (next case AsyncError(:final error) when _isAccessLost(error)) {
          _ticketAccessLost = true;
          if (mounted) {
            dismissOpenOverlays(context);
            widget.onAccessChanged?.call(true);
          }
        } else if (next is AsyncData) {
          _ticketAccessLost = false;
          if (mounted) widget.onAccessChanged?.call(false);
        }
      });
    }
    final AsyncValue<List<Ticket>> tickets = ticketsKey == null
        ? const AsyncData(<Ticket>[])
        : ref.watch(deskTicketsProvider(ticketsKey));
    return tickets.when(
      loading: () => _DeskMessage(
        child: Text(
          AppLocalizations.of(context)!.staffDeskLoading,
          key: const Key('staff_desk_loading'),
        ),
      ),
      error: (error, _) => _isAccessLost(error)
          ? widget.notConnected
          : _DeskFailure(
              error: error,
              retry: () {
                if (ticketsKey != null) {
                  ref.invalidate(deskTicketsProvider(ticketsKey));
                }
              },
            ),
      data: (list) => _DeskBody(
        organization: organization,
        queue: queue,
        tickets: list,
        busy: _busy,
        notice: _notice,
        footer: widget.footer,
        onCallNext: () => _advance(AdvanceAction.callNext),
        onStartServing: (ticket) =>
            _advance(AdvanceAction.startServing, ticketId: ticket.ticketId),
        onComplete: (ticket) =>
            _advance(AdvanceAction.complete, ticketId: ticket.ticketId),
        onOpen: () => _transition(QueueTransitionAction.open),
        onPause: () => _transition(QueueTransitionAction.pause),
        onResume: () => _transition(QueueTransitionAction.resume),
        onAddWalkIn: _addWalkIn,
        onMarkAbsent: _markAbsent,
        onClose: (servingTicket) => _closeQueue(
          servingTicket: servingTicket,
          draining: queue.status == QueueStatus.draining,
        ),
      ),
    );
  }
}

class _DeskBody extends ConsumerWidget {
  const _DeskBody({
    required this.organization,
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

  final Organization organization;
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

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              key: const Key('staff_desk_list'),
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              children: [
                Text(
                  BilingualName(
                    arabic: organization.nameAr,
                    english: organization.nameEn,
                  ).resolveLocalized(messages),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: QueueStatusRibbon(status),
                ),
                const SizedBox(height: PaperPassMetrics.md),
                if (active == null)
                  _FreeDesk(next: waiting.firstOrNull, format: format)
                else
                  _ActiveTicket(
                    key: const Key('staff_active_ticket'),
                    ticket: active,
                    format: format,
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
                  const _EmptyLine()
                else
                  _WaitingLine(tickets: waiting, format: format),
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

/// Shown while nobody is at the desk, naming who Call next will bring.
class _FreeDesk extends StatelessWidget {
  const _FreeDesk({required this.next, required this.format});

  final Ticket? next;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final next = this.next;
    return _DeskCard(
      filled: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: PaperPassMetrics.md,
        children: [
          IconBadge(
            Icons.desk_outlined,
            fill: scheme.surface,
            foreground: scheme.onSurface,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    messages.staffNoActiveTicket,
                    key: const Key('staff_no_active'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  next == null
                      ? messages.staffDeskFreeBody
                      : messages.staffNextInLine(
                          [
                            format.identifier(next.ticketNumber),
                            ?_labelOf(next),
                          ].join(' · '),
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveTicket extends StatelessWidget {
  const _ActiveTicket({required this.ticket, required this.format, super.key});

  final Ticket ticket;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      child: _DeskCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: [
            TicketStatusBadge(ticket.status),
            Semantics(
              header: true,
              child: TicketNumber(
                format.identifier(ticket.ticketNumber),
                compact: true,
              ),
            ),
            Wrap(
              spacing: PaperPassMetrics.sm,
              children: [
                if (_labelOf(ticket) case final label?)
                  Text(label, style: theme.textTheme.labelLarge),
                Text(
                  ticket.isWalkIn
                      ? messages.staffWalkInBadge
                      : messages.staffAppTicket,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The waiting Tickets in call order, one compact row each.
class _WaitingLine extends StatelessWidget {
  const _WaitingLine({required this.tickets, required this.format});

  final List<Ticket> tickets;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) => _DeskCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (index, ticket) in tickets.indexed) ...[
          if (index > 0)
            Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          _WaitingRow(
            key: Key('staff_waiting_${ticket.ticketId}'),
            ticket: ticket,
            position: index + 1,
            format: format,
          ),
        ],
      ],
    ),
  );
}

class _WaitingRow extends StatelessWidget {
  const _WaitingRow({
    required this.ticket,
    required this.position,
    required this.format,
    super.key,
  });

  final Ticket ticket;
  final int position;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: PaperPassMetrics.minimumTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PaperPassMetrics.md,
            vertical: PaperPassMetrics.sm,
          ),
          child: Row(
            spacing: PaperPassMetrics.sm,
            children: [
              Icon(
                ticket.isWalkIn
                    ? Icons.directions_walk_rounded
                    : Icons.person_outline_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Text(
                      format.identifier(ticket.ticketNumber),
                      style: PaperPassTypography.identifier.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    if (ticket.isWalkIn)
                      _Pill(text: messages.staffWalkInBadge, outlined: true),
                    if (_labelOf(ticket) case final label?)
                      Text(label, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              _Pill(text: '#${format.count(position)}'),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.outlined = false});

  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.fullRadius),
        border: outlined ? Border.all(color: scheme.outlineVariant) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.sm,
          vertical: 2,
        ),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _DeskCard(
      filled: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: IconBadge(
              Icons.hourglass_empty_rounded,
              fill: scheme.surface,
              foreground: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Text(
            messages.staffNoWaiting,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge,
          ),
          Text(
            messages.staffNoWaitingBody,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeskCard extends StatelessWidget {
  const _DeskCard({
    required this.child,
    this.filled = false,
    this.padding = const EdgeInsets.all(PaperPassMetrics.md),
  });

  final Widget child;
  final bool filled;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? scheme.surfaceContainer : scheme.surface,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

String? _labelOf(Ticket ticket) {
  final label = ticket.displayLabel?.trim();
  return label == null || label.isEmpty ? null : label;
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

bool _isAccessLost(Object error) =>
    error is ApiFailure &&
    (error.errorCode == 'not_found' ||
        error.errorCode == 'forbidden_org_access');

/// Outcome of the last action, announced politely above the dock.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice});

  final ({String text, bool isError}) notice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = notice.isError ? scheme.error : scheme.onSurface;
    return Semantics(
      // Errors use alert semantics; successes are a polite live region.
      role: notice.isError ? SemanticsRole.alert : null,
      liveRegion: !notice.isError,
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

/// Whether the command may have been applied although no answer arrived, so a
/// retry must reuse its `requestId` (API.md: `internal_error`,
/// `service_unavailable` and `conflict_retry` are retryable).
bool _outcomeUnknown(Object failure) => switch (failure) {
  ApiFailure(:final errorCode) =>
    errorCode == 'internal_error' ||
        errorCode == 'service_unavailable' ||
        errorCode == 'conflict_retry',
  _ => true,
};

String _failureText(AppLocalizations messages, Object failure) =>
    failure is ApiFailure
    ? errorPresenterFor(messages).present(failure)
    : messages.errorGeneric;
