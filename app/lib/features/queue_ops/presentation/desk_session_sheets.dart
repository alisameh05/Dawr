import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/domain/desk_daily_state.dart';
import 'package:dawr/features/queue_ops/domain/desk_session_state.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Outcome chosen in the Close queue sheet.
sealed class CloseQueueSheetResult {
  const CloseQueueSheetResult();
}

/// Close via `closeDrain` (immediately closes when empty, else drains).
final class CloseQueueDrain extends CloseQueueSheetResult {
  const CloseQueueDrain();
}

/// Close via `closeCancel`, carrying the affected Ticket IDs and the walk-ins
/// visible on screen when confirmed.
final class CloseQueueCancel extends CloseQueueSheetResult {
  const CloseQueueCancel({
    required this.confirmedWalkIns,
    this.affectedTicketIds = const {},
  });

  final List<Ticket> confirmedWalkIns;
  final Set<String> affectedTicketIds;
}

/// Localized status label for a [QueueStatus] value.
String localizedQueueStatus(AppLocalizations messages, QueueStatus status) =>
    switch (status) {
      QueueStatus.open => messages.queueStatusOpen,
      QueueStatus.paused => messages.queueStatusPaused,
      QueueStatus.draining => messages.queueStatusDraining,
      QueueStatus.closed => messages.queueStatusClosed,
    };

QueueConfig? _findLiveQueue(
  AsyncValue<OrganizationAndQueues> orgAsync,
  String queueId,
) => switch (orgAsync) {
  AsyncData(:final value) =>
    value.queues.where((q) => q.queueId == queueId && !q.archived).firstOrNull,
  _ => null,
};

/// Confirms starting a new session (`open`), stating that numbering restarts.
///
/// Resolves to `true` when the user confirms while online and the Queue is Closed.
Future<bool> showStartSessionSheet(
  BuildContext context, {
  required String orgId,
  required String queueId,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _StartSessionSheet(orgId: orgId, queueId: queueId),
  );
  return confirmed ?? false;
}

class _StartSessionSheet extends ConsumerStatefulWidget {
  const _StartSessionSheet({required this.orgId, required this.queueId});

  final String orgId;
  final String queueId;

  @override
  ConsumerState<_StartSessionSheet> createState() => _StartSessionSheetState();
}

class _StartSessionSheetState extends ConsumerState<_StartSessionSheet> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final canMutate = ref.watch(queueOpsCanMutateProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final queue = _findLiveQueue(orgAsync, widget.queueId);
    final isLoading = orgAsync.isLoading && queue == null;
    final unavailable =
        !_confirmed && queue != null && queue.status != QueueStatus.closed;
    final firstNumber = queue == null
        ? format.identifier('A-001')
        : format.identifier('${queue.prefix}-001');

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('session_start_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.sessionStartConfirmTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: PaperPassMetrics.md,
                ),
                child: Text(
                  messages.staffDeskLoading,
                  key: const Key('session_loading'),
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else ...[
              Text(
                messages.sessionStartConfirmBody(firstNumber),
                key: const Key('session_start_body'),
                style: theme.textTheme.bodyMedium,
              ),
              if (unavailable)
                StatusBanner(
                  key: const Key('session_start_unavailable'),
                  message: messages.sessionSheetUnavailable(
                    localizedQueueStatus(messages, queue.status),
                  ),
                  icon: Icons.info_outline_rounded,
                  warning: true,
                  liveRegion: true,
                ),
            ],
            if (!canMutate)
              StatusBanner(
                key: const Key('session_sheet_offline_note'),
                message: messages.sessionCloseOfflineNote,
                icon: Icons.cloud_off_outlined,
                warning: true,
                liveRegion: false,
              ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrPrimaryButton(
              key: const Key('session_start_confirm'),
              label: messages.sessionStartConfirmAction,
              onPressed:
                  !_confirmed && canMutate && queue != null && !unavailable
                  ? () {
                      if (_confirmed || !ref.read(queueOpsCanMutateProvider)) {
                        return;
                      }
                      setState(() => _confirmed = true);
                      Navigator.of(context).pop(true);
                    }
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('staff_sheet_cancel'),
              label: messages.staffSheetCancel,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Confirms pausing the Queue (`pause`), noting joins/walk-ins are blocked
/// while Staff can keep calling people already in line.
Future<bool> showPauseSessionSheet(
  BuildContext context, {
  required String orgId,
  required String queueId,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _PauseSessionSheet(orgId: orgId, queueId: queueId),
  );
  return confirmed ?? false;
}

class _PauseSessionSheet extends ConsumerStatefulWidget {
  const _PauseSessionSheet({required this.orgId, required this.queueId});

  final String orgId;
  final String queueId;

  @override
  ConsumerState<_PauseSessionSheet> createState() => _PauseSessionSheetState();
}

class _PauseSessionSheetState extends ConsumerState<_PauseSessionSheet> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final canMutate = ref.watch(queueOpsCanMutateProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final queue = _findLiveQueue(orgAsync, widget.queueId);
    final isLoading = orgAsync.isLoading && queue == null;
    final unavailable =
        !_confirmed && queue != null && queue.status != QueueStatus.open;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('session_pause_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.sessionPauseConfirmTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: PaperPassMetrics.md,
                ),
                child: Text(
                  messages.staffDeskLoading,
                  key: const Key('session_loading'),
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else ...[
              Text(
                messages.sessionPauseConfirmBody,
                key: const Key('session_pause_body'),
                style: theme.textTheme.bodyMedium,
              ),
              if (unavailable)
                StatusBanner(
                  key: const Key('session_pause_unavailable'),
                  message: messages.sessionSheetUnavailable(
                    localizedQueueStatus(messages, queue.status),
                  ),
                  icon: Icons.info_outline_rounded,
                  warning: true,
                  liveRegion: true,
                ),
            ],
            if (!canMutate)
              StatusBanner(
                key: const Key('session_sheet_offline_note'),
                message: messages.sessionCloseOfflineNote,
                icon: Icons.cloud_off_outlined,
                warning: true,
                liveRegion: false,
              ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrPrimaryButton(
              key: const Key('session_pause_confirm'),
              label: messages.sessionPauseConfirmAction,
              onPressed:
                  !_confirmed && canMutate && queue != null && !unavailable
                  ? () {
                      if (_confirmed || !ref.read(queueOpsCanMutateProvider)) {
                        return;
                      }
                      setState(() => _confirmed = true);
                      Navigator.of(context).pop(true);
                    }
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('staff_sheet_cancel'),
              label: messages.staffSheetCancel,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live closing flow implementing every row of the closing table in #116 and
/// the second confirmation step for Cancel remaining.
Future<CloseQueueSheetResult?> showCloseQueueSheet(
  BuildContext context, {
  required String orgId,
  required String queueId,
}) => showModalBottomSheet<CloseQueueSheetResult>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _CloseQueueSheet(orgId: orgId, queueId: queueId),
);

class _CloseQueueSheet extends ConsumerStatefulWidget {
  const _CloseQueueSheet({required this.orgId, required this.queueId});

  final String orgId;
  final String queueId;

  @override
  ConsumerState<_CloseQueueSheet> createState() => _CloseQueueSheetState();
}

class _CloseQueueSheetState extends ConsumerState<_CloseQueueSheet> {
  QueueTransitionAction? _choice;
  bool _confirmingCancel = false;
  bool _confirmed = false;
  Widget? _frozenExitChild;

  /// Signature of the affected Tickets that the user last reviewed in Step 2.
  String? _reviewedSignature;

  /// Tracks the latest signature for which the "line changed" notice has
  /// already been announced so rebuilds don't repeat it.
  String? _announcedChangedSignature;

  @override
  Widget build(BuildContext context) {
    if (_confirmed && _frozenExitChild != null) {
      return _frozenExitChild!;
    }
    final content = _buildLiveContent(context);
    _frozenExitChild = content;
    return content;
  }

  Widget _buildLiveContent(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final canMutate = ref.watch(queueOpsCanMutateProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final queue = _findLiveQueue(orgAsync, widget.queueId);
    final sessionId = queue?.currentSessionId;
    final ticketsAsync = sessionId == null
        ? const AsyncData(<Ticket>[])
        : ref.watch(
            deskTicketsProvider((
              orgId: widget.orgId,
              queueId: widget.queueId,
              sessionId: sessionId,
            )),
          );
    final tickets = ticketsAsync.value;
    final isLoading =
        (orgAsync.isLoading && queue == null) ||
        (queue != null && ticketsAsync.isLoading && tickets == null);

    if (isLoading || queue == null || tickets == null) {
      return SafeArea(
        top: false,
        child: Padding(
          key: const Key('staff_close_sheet'),
          padding: const EdgeInsets.fromLTRB(
            PaperPassMetrics.pageMargin,
            0,
            PaperPassMetrics.pageMargin,
            PaperPassMetrics.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: PaperPassMetrics.md,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          messages.staffCloseTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        messages.staffDeskLoading,
                        key: const Key('close_loading'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (!canMutate)
                        StatusBanner(
                          key: const Key('session_sheet_offline_note'),
                          message: messages.sessionCloseOfflineNote,
                          icon: Icons.cloud_off_outlined,
                          warning: true,
                          liveRegion: false,
                        ),
                    ],
                  ),
                ),
              ),
              DawrSecondaryButton(
                key: const Key('staff_sheet_cancel'),
                label: messages.staffCloseKeepOpen,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    final active = queue.status == QueueStatus.closed
        ? null
        : findActiveTicket(tickets);
    final waiting = queue.status == QueueStatus.closed
        ? const <Ticket>[]
        : tickets.where((t) => t.status == TicketStatus.waiting).toList();
    final affected = affectedTicketsForCancel(tickets);
    final servingTicket = active?.status == TicketStatus.serving;
    final mode = resolveCloseSheetMode(
      queueStatus: queue.status,
      active: active,
      waiting: waiting,
    );

    if (queue.status == QueueStatus.closed) {
      return SafeArea(
        top: false,
        child: Padding(
          key: const Key('staff_close_sheet'),
          padding: const EdgeInsets.fromLTRB(
            PaperPassMetrics.pageMargin,
            0,
            PaperPassMetrics.pageMargin,
            PaperPassMetrics.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: PaperPassMetrics.md,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          messages.staffCloseTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      StatusBanner(
                        key: const Key('session_close_unavailable'),
                        message: messages.sessionSheetUnavailable(
                          messages.queueStatusClosed,
                        ),
                        icon: Icons.info_outline_rounded,
                        warning: true,
                        liveRegion: true,
                      ),
                    ],
                  ),
                ),
              ),
              DawrSecondaryButton(
                key: const Key('staff_sheet_cancel'),
                label: messages.sessionCancelReceiptDone,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    if (_confirmingCancel) {
      final isEmptyWithoutServing = affected.isEmpty && !servingTicket;
      final currentSignature = cancelLineSignature(affected);
      final reviewed = _reviewedSignature ?? currentSignature;
      final lineChanged = currentSignature != reviewed;
      final announceLineChange =
          lineChanged &&
          !isEmptyWithoutServing &&
          _announcedChangedSignature != currentSignature;
      if (announceLineChange) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _announcedChangedSignature != currentSignature) {
            setState(() => _announcedChangedSignature = currentSignature);
          }
        });
      }
      return _CancelConfirmContent(
        affected: affected,
        servingTicket: servingTicket,
        isDraining: mode == CloseSheetMode.draining,
        canMutate: canMutate,
        lineChanged: lineChanged,
        announceLineChange: announceLineChange,
        onReviewUpdated: () {
          if (!ref.read(queueOpsCanMutateProvider)) return;
          setState(() {
            _reviewedSignature = currentSignature;
            _announcedChangedSignature = currentSignature;
          });
        },
        onConfirmCancel: () {
          if (!ref.read(queueOpsCanMutateProvider)) return;
          final liveAffected = affectedTicketsForCancel(tickets);
          final liveSignature = cancelLineSignature(liveAffected);
          if (liveSignature != (_reviewedSignature ?? currentSignature)) {
            setState(() {});
            return;
          }
          final confirmedWalkIns = liveAffected
              .where((t) => t.isWalkIn)
              .toList(growable: false);
          final affectedTicketIds = {for (final t in liveAffected) t.ticketId};
          if (_confirmed) return;
          setState(() => _confirmed = true);
          Navigator.of(context).pop(
            CloseQueueCancel(
              confirmedWalkIns: confirmedWalkIns,
              affectedTicketIds: affectedTicketIds,
            ),
          );
        },
        onCloseEmpty: () {
          if (_confirmed ||
              mode == CloseSheetMode.draining ||
              !ref.read(queueOpsCanMutateProvider)) {
            return;
          }
          setState(() => _confirmed = true);
          Navigator.of(context).pop(const CloseQueueDrain());
        },
        onBack: () => setState(() {
          _confirmingCancel = false;
          _reviewedSignature = null;
          _announcedChangedSignature = null;
        }),
      );
    }

    final format = PaperPassFormat(messages.localeName);
    final remaining = remainingInLineCount(active, waiting);
    final effectiveChoice = _effectiveChoice(mode, servingTicket);

    if (mode == CloseSheetMode.empty) {
      return SafeArea(
        top: false,
        child: Padding(
          key: const Key('staff_close_sheet'),
          padding: const EdgeInsets.fromLTRB(
            PaperPassMetrics.pageMargin,
            0,
            PaperPassMetrics.pageMargin,
            PaperPassMetrics.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: PaperPassMetrics.sm,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          messages.sessionCloseEmptyTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        messages.sessionCloseEmptyBody,
                        key: const Key('staff_close_empty_body'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (!canMutate)
                        StatusBanner(
                          key: const Key('session_sheet_offline_note'),
                          message: messages.sessionCloseOfflineNote,
                          icon: Icons.cloud_off_outlined,
                          warning: true,
                          liveRegion: false,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
              DawrPrimaryButton(
                key: const Key('staff_sheet_confirm'),
                label: messages.sessionCloseNowAction,
                onPressed: canMutate
                    ? () {
                        if (_confirmed ||
                            !ref.read(queueOpsCanMutateProvider)) {
                          return;
                        }
                        setState(() => _confirmed = true);
                        Navigator.of(context).pop(const CloseQueueDrain());
                      }
                    : null,
              ),
              DawrSecondaryButton(
                key: const Key('staff_sheet_cancel'),
                label: messages.staffCloseKeepOpen,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    final drainDisabled = mode == CloseSheetMode.draining;
    final cancelDisabled = servingTicket;
    final isCancelSelected =
        effectiveChoice == QueueTransitionAction.closeCancel;
    final isDrainingEmpty = mode == CloseSheetMode.draining && remaining == 0;

    return SafeArea(
      top: false,
      child: Padding(
        key: const Key('staff_close_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        messages.staffCloseTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      mode == CloseSheetMode.draining
                          ? messages.sessionCloseDrainingOnly
                          : messages.staffCloseBody,
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (mode == CloseSheetMode.draining)
                      StatusBanner(
                        key: const Key('close_drain_progress'),
                        message: messages.deskDrainingRemaining(
                          remaining,
                          format.count(remaining),
                        ),
                        icon: Icons.hourglass_bottom_rounded,
                        warning: false,
                        liveRegion: false,
                      ),
                    if (!canMutate)
                      StatusBanner(
                        key: const Key('session_sheet_offline_note'),
                        message: messages.sessionCloseOfflineNote,
                        icon: Icons.cloud_off_outlined,
                        warning: true,
                        liveRegion: false,
                      ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    _OutcomeCard(
                      key: const Key('staff_close_drain'),
                      title: messages.staffCloseDrainTitle,
                      body: drainDisabled
                          ? messages.staffCloseDrainActive
                          : messages.staffCloseDrainBody,
                      selected:
                          effectiveChoice == QueueTransitionAction.closeDrain,
                      destructive: false,
                      onSelected: drainDisabled
                          ? null
                          : () => setState(
                              () => _choice = QueueTransitionAction.closeDrain,
                            ),
                    ),
                    _OutcomeCard(
                      key: const Key('staff_close_cancel'),
                      title: messages.staffCloseCancelTitle,
                      body: cancelDisabled
                          ? (mode == CloseSheetMode.draining
                                ? messages
                                      .sessionCloseCancelBlockedWhileDraining
                                : messages.staffCloseCancelBlocked)
                          : messages.staffCloseCancelBody,
                      selected: isCancelSelected,
                      destructive: true,
                      onSelected: cancelDisabled
                          ? null
                          : () => setState(
                              () => _choice = QueueTransitionAction.closeCancel,
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.lg),
            DawrPrimaryButton(
              key: const Key('staff_sheet_confirm'),
              label: isDrainingEmpty
                  ? messages.sessionCloseNowAction
                  : isCancelSelected
                  ? messages.sessionCloseContinueCancel
                  : messages.staffActionCloseQueue,
              onPressed:
                  canMutate && !isDrainingEmpty && effectiveChoice != null
                  ? () {
                      if (!ref.read(queueOpsCanMutateProvider)) return;
                      if (isCancelSelected) {
                        setState(() {
                          _confirmingCancel = true;
                          _reviewedSignature = cancelLineSignature(affected);
                          _announcedChangedSignature = _reviewedSignature;
                        });
                        return;
                      }
                      if (_confirmed) return;
                      setState(() => _confirmed = true);
                      Navigator.of(context).pop(const CloseQueueDrain());
                    }
                  : null,
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrSecondaryButton(
              key: const Key('staff_sheet_cancel'),
              label: messages.staffCloseKeepOpen,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  QueueTransitionAction? _effectiveChoice(
    CloseSheetMode mode,
    bool servingTicket,
  ) {
    final choice = _choice;
    if (choice == QueueTransitionAction.closeDrain &&
        mode == CloseSheetMode.draining) {
      return null;
    }
    if (choice == QueueTransitionAction.closeCancel && servingTicket) {
      return null;
    }
    return choice;
  }
}

class _CancelConfirmContent extends StatelessWidget {
  const _CancelConfirmContent({
    required this.affected,
    required this.servingTicket,
    required this.isDraining,
    required this.canMutate,
    required this.lineChanged,
    required this.announceLineChange,
    required this.onReviewUpdated,
    required this.onConfirmCancel,
    required this.onCloseEmpty,
    required this.onBack,
  });

  final List<Ticket> affected;
  final bool servingTicket;
  final bool isDraining;
  final bool canMutate;
  final bool lineChanged;
  final bool announceLineChange;
  final VoidCallback onReviewUpdated;
  final VoidCallback onConfirmCancel;
  final VoidCallback onCloseEmpty;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final count = affected.length;
    final isEmptyWithoutServing = count == 0 && !servingTicket;

    return SafeArea(
      top: false,
      child: Padding(
        key: const Key('staff_cancel_confirm_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        messages.sessionCancelConfirmTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      isEmptyWithoutServing
                          ? messages.sessionCancelNoTicketsLeft
                          : messages.sessionCancelConfirmBody(
                              count,
                              format.count(count),
                            ),
                      key: const Key('staff_cancel_confirm_body'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (servingTicket)
                      StatusBanner(
                        key: const Key('staff_cancel_serving_blocked'),
                        message: messages.staffCloseCancelBlocked,
                        icon: Icons.block_rounded,
                        warning: true,
                        liveRegion: true,
                      ),
                    if (lineChanged && !isEmptyWithoutServing)
                      Semantics(
                        role: announceLineChange ? SemanticsRole.alert : null,
                        container: true,
                        child: StatusBanner(
                          key: const Key('staff_cancel_line_changed'),
                          message: messages.sessionCancelLineChanged,
                          icon: Icons.warning_amber_rounded,
                          warning: true,
                          liveRegion: false,
                        ),
                      ),
                    if (!canMutate)
                      StatusBanner(
                        key: const Key('session_sheet_offline_note'),
                        message: messages.sessionCloseOfflineNote,
                        icon: Icons.cloud_off_outlined,
                        warning: true,
                        liveRegion: false,
                      ),
                    if (affected.isNotEmpty) ...[
                      const SizedBox(height: PaperPassMetrics.xs),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.sessionCancelListHeading,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      DecoratedBox(
                        key: const Key('staff_cancel_affected_list'),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(
                            PaperPassMetrics.largeRadius,
                          ),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            for (final (index, ticket) in affected.indexed) ...[
                              if (index > 0)
                                Divider(
                                  height: 1,
                                  color: scheme.outlineVariant,
                                ),
                              _AffectedTicketRow(
                                key: Key(
                                  'staff_cancel_ticket_${ticket.ticketId}',
                                ),
                                ticket: ticket,
                                format: format,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.md),
            if (lineChanged && !isEmptyWithoutServing) ...[
              DawrSecondaryButton(
                key: const Key('staff_cancel_review_updated'),
                label: messages.sessionCancelReviewUpdatedAction,
                onPressed: canMutate ? onReviewUpdated : null,
              ),
              const SizedBox(height: PaperPassMetrics.sm),
            ],
            if (isEmptyWithoutServing)
              DawrPrimaryButton(
                key: const Key('staff_cancel_confirm'),
                label: messages.sessionCloseNowAction,
                onPressed: canMutate && !isDraining ? onCloseEmpty : null,
              )
            else
              DawrDestructiveButton(
                key: const Key('staff_cancel_confirm'),
                label: messages.sessionCancelConfirmAction(
                  count,
                  format.count(count),
                ),
                onPressed: canMutate && !lineChanged && !servingTicket
                    ? onConfirmCancel
                    : null,
              ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrSecondaryButton(
              key: const Key('staff_cancel_back'),
              label: messages.sessionCancelBackAction,
              onPressed: onBack,
            ),
          ],
        ),
      ),
    );
  }
}

class _AffectedTicketRow extends StatelessWidget {
  const _AffectedTicketRow({
    required this.ticket,
    required this.format,
    super.key,
  });

  final Ticket ticket;
  final PaperPassFormat format;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = ticket.displayLabel?.trim();
    return ConstrainedBox(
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
                spacing: PaperPassMetrics.sm,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    format.identifier(ticket.ticketNumber),
                    style: PaperPassTypography.identifier.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                  if (ticket.status == TicketStatus.called)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PaperPassMetrics.sm,
                          vertical: 2,
                        ),
                        child: Text(
                          messages.ticketStatusCalled,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  if (ticket.isWalkIn)
                    Text(
                      messages.staffWalkInBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (label != null && label.isNotEmpty)
                    Text(label, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({
    required this.title,
    required this.body,
    required this.selected,
    required this.destructive,
    required this.onSelected,
    super.key,
  });

  final String title;
  final String body;
  final bool selected;
  final bool destructive;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = destructive ? scheme.error : scheme.onSurface;
    final disabled = onSelected == null;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: !disabled,
      button: true,
      label: title,
      hint: body,
      excludeSemantics: true,
      onTap: onSelected,
      // Its own Material keeps the card's ink inside the scrolling clip.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          onTap: onSelected,
          child: Ink(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            decoration: BoxDecoration(
              color: selected ? scheme.surfaceContainer : null,
              borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
              border: Border.all(
                color: disabled
                    ? scheme.outline
                    : selected
                    ? accent
                    : scheme.outline,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: disabled ? scheme.outline : accent,
                ),
                const SizedBox(width: PaperPassMetrics.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: disabled ? scheme.outline : accent,
                        ),
                      ),
                      const SizedBox(height: PaperPassMetrics.xs),
                      Text(
                        body,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Receipt shown after `closeCancel` succeeds (or when a live check confirms
/// the Queue closed after an unconfirmed `closeCancel`).
///
/// Displays `canceledTicketCount` from API-20 (or an unknown-count note when
/// the reply was lost) and the walk-ins that were on screen when the person
/// confirmed. Says nothing about alerts delivered.
Future<void> showCancelReceiptSheet(
  BuildContext context, {
  required int? canceledTicketCount,
  required List<Ticket> confirmedWalkIns,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _CancelReceiptSheet(
    canceledTicketCount: canceledTicketCount,
    confirmedWalkIns: confirmedWalkIns,
  ),
);

class _CancelReceiptSheet extends StatelessWidget {
  const _CancelReceiptSheet({
    required this.canceledTicketCount,
    required this.confirmedWalkIns,
  });

  final int? canceledTicketCount;
  final List<Ticket> confirmedWalkIns;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);

    return SafeArea(
      top: false,
      child: Padding(
        key: const Key('session_cancel_receipt_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Row(
                      spacing: PaperPassMetrics.sm,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          color: scheme.onSurface,
                        ),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              messages.sessionCancelReceiptTitle,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      canceledTicketCount == null
                          ? messages.sessionCancelReceiptCountUnknown
                          : messages.sessionCancelReceiptCount(
                              canceledTicketCount!,
                              format.count(canceledTicketCount!),
                            ),
                      key: const Key('cancel_receipt_count'),
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    Semantics(
                      header: true,
                      child: Text(
                        messages.sessionCancelReceiptWalkInsHeading,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      messages.sessionCancelReceiptWalkInsCaption,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (confirmedWalkIns.isEmpty)
                      Text(
                        messages.sessionCancelReceiptNoWalkIns,
                        key: const Key('cancel_receipt_no_walkins'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else
                      DecoratedBox(
                        key: const Key('cancel_receipt_walkins_list'),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(
                            PaperPassMetrics.largeRadius,
                          ),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            for (final (index, ticket)
                                in confirmedWalkIns.indexed) ...[
                              if (index > 0)
                                Divider(
                                  height: 1,
                                  color: scheme.outlineVariant,
                                ),
                              _AffectedTicketRow(
                                key: Key(
                                  'cancel_receipt_walkin_${ticket.ticketId}',
                                ),
                                ticket: ticket,
                                format: format,
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.lg),
            DawrPrimaryButton(
              key: const Key('session_cancel_receipt_done'),
              label: messages.sessionCancelReceiptDone,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
