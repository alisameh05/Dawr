import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/queue_ops/domain/desk_timing.dart';
import 'package:dawr/features/queue_ops/presentation/queue_ops_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One secondary desk action shown beside the primary action.
typedef DockAction = ({
  Key key,
  String label,
  VoidCallback? onPressed,
  bool destructive,
});

/// The Staff action dock (DESIGN.md §9): the primary action stays fixed at the
/// bottom of the desk while the waiting rows scroll and update above it.
/// Mark Absent and Close Queue sit apart from it.
///
/// Every control is disabled when [enabled] is false, which the desk derives
/// from `queueOpsCanMutateProvider` (the offline seam).
class StaffActionDock extends StatelessWidget {
  const StaffActionDock({
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondary,
    required this.enabled,
    required this.maxHeight,
    this.statusNote,
    super.key,
  });

  /// Label of the primary action, or `null` when the desk has none.
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final List<DockAction> secondary;
  final bool enabled;

  /// Optional non-live-region explanation shown above the primary action
  /// (for example why walk-ins or offline actions are disabled).
  final String? statusNote;

  /// Tallest the dock may grow; beyond it the dock content scrolls.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final normal = secondary.where((action) => !action.destructive).toList();
    final destructive = secondary.where((action) => action.destructive);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: messages.staffActionDockLabel,
      child: Material(
        key: const Key('staff_action_dock'),
        color: scheme.surface,
        elevation: 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Secondary actions scroll when large text leaves no room,
                  // so the primary action below is always on screen.
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (normal.isNotEmpty) ...[
                            Wrap(
                              spacing: PaperPassMetrics.sm,
                              runSpacing: PaperPassMetrics.sm,
                              children: [
                                for (final action in normal)
                                  DawrSecondaryButton(
                                    key: action.key,
                                    label: action.label,
                                    onPressed: enabled
                                        ? action.onPressed
                                        : null,
                                  ),
                              ],
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                          ],
                          if (destructive.isNotEmpty) ...[
                            Wrap(
                              spacing: PaperPassMetrics.sm,
                              runSpacing: PaperPassMetrics.sm,
                              children: [
                                for (final action in destructive)
                                  DawrDestructiveButton(
                                    key: action.key,
                                    label: action.label,
                                    onPressed: enabled
                                        ? action.onPressed
                                        : null,
                                  ),
                              ],
                            ),
                            const SizedBox(height: PaperPassMetrics.md),
                          ],
                          if (statusNote case final note?) ...[
                            Text(
                              note,
                              key: const Key('staff_dock_status_note'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: PaperPassMetrics.sm),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Last, so the primary action keeps its place while the
                  // secondary actions above it change with the desk state.
                  DawrPrimaryButton(
                    key: const Key('staff_primary_action'),
                    label: primaryLabel ?? messages.staffNoActiveTicket,
                    onPressed: enabled && primaryLabel != null
                        ? onPrimary
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Result of submitting one Walk-in Ticket from the Walk-in sheet.
///
/// When [ticket] is non-null the sheet displays the issued-number receipt.
/// Otherwise [error] is shown and [canRetrySameId] controls whether the next
/// tap reuses the same `requestId` as a safe "Try again" action.
typedef WalkInSubmitOutcome = ({
  Ticket? ticket,
  String? error,
  bool canRetrySameId,
});

/// Collects an optional walk-in label, displays live Queue status, waiting
/// count and capacity, and switches to a large issued-number receipt on
/// success.
///
/// [onLabelChanged] runs when the user changes the effective label after an
/// unconfirmed result so the next attempt starts with a fresh `requestId`.
Future<void> showWalkInSheet(
  BuildContext context, {
  required String queueId,
  required QueueStatus initialStatus,
  required int initialWaitingCount,
  required int initialCountedCount,
  required int? initialCapacityCap,
  required Future<WalkInSubmitOutcome> Function(String label) submit,
  required VoidCallback onLabelChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _WalkInSheet(
    queueId: queueId,
    initialStatus: initialStatus,
    initialWaitingCount: initialWaitingCount,
    initialCountedCount: initialCountedCount,
    initialCapacityCap: initialCapacityCap,
    submit: submit,
    onLabelChanged: onLabelChanged,
  ),
);

class _WalkInSheet extends ConsumerStatefulWidget {
  const _WalkInSheet({
    required this.queueId,
    required this.initialStatus,
    required this.initialWaitingCount,
    required this.initialCountedCount,
    required this.initialCapacityCap,
    required this.submit,
    required this.onLabelChanged,
  });

  final String queueId;
  final QueueStatus initialStatus;
  final int initialWaitingCount;
  final int initialCountedCount;
  final int? initialCapacityCap;
  final Future<WalkInSubmitOutcome> Function(String label) submit;
  final VoidCallback onLabelChanged;

  @override
  ConsumerState<_WalkInSheet> createState() => _WalkInSheetState();
}

class _WalkInSheetState extends ConsumerState<_WalkInSheet> {
  final _controller = TextEditingController();
  bool _sending = false;
  bool _canRetrySameId = false;
  String? _retryLabel;
  String? _error;
  Ticket? _receipt;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ({
    QueueStatus status,
    int waitingCount,
    int countedCount,
    int? capacityCap,
    WalkInBlockReason? blockReason,
  })
  _resolveLiveState(PublicQueueProjection? projection) {
    final status = projection?.status ?? widget.initialStatus;
    final waitingCount =
        projection?.waitingTicketIds.length ?? widget.initialWaitingCount;
    final countedCount =
        projection?.countedSessionTickets ?? widget.initialCountedCount;
    final capacityCap = projection != null
        ? projection.capacityCap
        : widget.initialCapacityCap;
    return (
      status: status,
      waitingCount: waitingCount,
      countedCount: countedCount,
      capacityCap: capacityCap,
      blockReason: resolveWalkInBlockReason(
        status: status,
        countedSessionTickets: countedCount,
        capacityCap: capacityCap,
      ),
    );
  }

  void _handleLabelChanged(String value) {
    final retryLabel = _retryLabel;
    if (retryLabel != null && value.trim() != retryLabel) {
      widget.onLabelChanged();
      setState(() {
        _canRetrySameId = false;
        _retryLabel = null;
        _error = null;
      });
    }
  }

  Future<void> _send() async {
    if (_sending || !ref.read(queueOpsCanMutateProvider)) return;
    final projection = ref
        .read(publicQueueProjectionProvider(widget.queueId))
        .value;
    final live = _resolveLiveState(projection);
    // Keep retrying allowed for a pending unconfirmed request: API-19 checks
    // idempotency replay before status or capacity.
    if (live.blockReason != null && !_canRetrySameId) return;
    final submittedLabel = _controller.text.trim();
    setState(() {
      _sending = true;
      _error = null;
    });
    final outcome = await widget.submit(_controller.text);
    if (!mounted) return;
    final ticket = outcome.ticket;
    if (ticket != null) {
      setState(() {
        _sending = false;
        _error = null;
        _canRetrySameId = false;
        _retryLabel = null;
        _receipt = ticket;
      });
      return;
    }
    setState(() {
      _sending = false;
      _error = outcome.error;
      _canRetrySameId = outcome.canRetrySameId;
      _retryLabel = outcome.canRetrySameId ? submittedLabel : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    if (receipt != null) {
      return KeyedSubtree(
        key: const Key('staff_walkin_sheet'),
        child: _WalkInReceiptView(
          ticket: receipt,
          onDone: () => Navigator.of(context).pop(),
        ),
      );
    }

    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final offlineState = ref.watch(offlineGuardProvider);
    final isOffline = offlineState.isOffline;
    final online = offlineState.canMutate;
    final projectionAsync = ref.watch(
      publicQueueProjectionProvider(widget.queueId),
    );
    final projection = projectionAsync.value;
    final live = _resolveLiveState(projection);
    final blockReason = live.blockReason;
    final canSubmit =
        online && !_sending && (blockReason == null || _canRetrySameId);
    final submitLabel = _sending
        ? messages.walkInIssuingLabel
        : _canRetrySameId
        ? messages.deskActionTryAgain
        : messages.staffWalkInSubmit;

    final capacityText = live.capacityCap == null
        ? messages.walkInCapacityUnlimited
        : messages.walkInCapacityLimited(
            format.count(live.countedCount),
            format.count(live.capacityCap!),
          );

    return KeyedSubtree(
      key: const Key('staff_walkin_sheet'),
      child: SingleChildScrollView(
        key: const Key('staff_walkin_form_scroll'),
        padding: EdgeInsets.only(
          left: PaperPassMetrics.pageMargin,
          right: PaperPassMetrics.pageMargin,
          bottom: MediaQuery.viewInsetsOf(context).bottom + PaperPassMetrics.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.staffWalkInTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.md),
            DecoratedBox(
              key: const Key('staff_walkin_status_summary'),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(
                  PaperPassMetrics.largeRadius,
                ),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    QueueStatusRibbon(live.status, announce: false),
                    Wrap(
                      spacing: PaperPassMetrics.md,
                      runSpacing: PaperPassMetrics.xs,
                      children: [
                        Text(
                          messages.walkInWaitingCount(
                            format.count(live.waitingCount),
                          ),
                          key: const Key('staff_walkin_waiting_count'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          capacityText,
                          key: const Key('staff_walkin_capacity'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (blockReason != null) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              _WalkInBlockBanner(
                reason: blockReason,
                countedCount: live.countedCount,
                capacityCap: live.capacityCap,
              ),
            ],
            if (isOffline) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              InfoNote(
                key: const Key('staff_walkin_offline_note'),
                icon: Icons.cloud_off_outlined,
                text: messages.deskOfflineActionsDisabled,
                warning: true,
              ),
            ] else if (projectionAsync.hasError) ...[
              const SizedBox(height: PaperPassMetrics.sm),
              InfoNote(
                key: const Key('staff_walkin_projection_error'),
                icon: Icons.error_outline_rounded,
                text: messages.adminQueueStatusUnavailable,
                warning: true,
                action: TextButton.icon(
                  key: const Key('staff_walkin_projection_retry'),
                  onPressed: () => ref.invalidate(
                    publicQueueProjectionProvider(widget.queueId),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(messages.ticketRetry),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      PaperPassMetrics.minimumTarget,
                      PaperPassMetrics.minimumTarget,
                    ),
                    foregroundColor: Theme.of(context)
                        .extension<PaperPassColors>()!
                        .onWarning,
                  ),
                ),
              ),
            ],
            const SizedBox(height: PaperPassMetrics.md),
            TextField(
              key: const Key('staff_walkin_label'),
              controller: _controller,
              enabled: !_sending,
              maxLength: walkInLabelMaxLength,
              inputFormatters: [
                LengthLimitingTextInputFormatter(walkInLabelMaxLength),
              ],
              onChanged: _handleLabelChanged,
              onSubmitted: canSubmit ? (_) => _send() : null,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: messages.staffWalkInLabelField,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Text(
              _sending ? messages.walkInIssuingHint : messages.staffWalkInHint,
              key: _sending ? const Key('staff_walkin_issuing_hint') : null,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            if (_error case final error?) ...[
              Semantics(
                role: SemanticsRole.alert,
                container: true,
                child: Text(
                  error,
                  key: const Key('staff_walkin_error'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ),
              const SizedBox(height: PaperPassMetrics.sm),
            ],
            const SizedBox(height: PaperPassMetrics.md),
            DawrPrimaryButton(
              key: const Key('staff_walkin_submit'),
              label: submitLabel,
              onPressed: canSubmit ? _send : null,
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrSecondaryButton(
              key: const Key('staff_sheet_cancel'),
              label: messages.staffSheetCancel,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalkInBlockBanner extends StatelessWidget {
  const _WalkInBlockBanner({
    required this.reason,
    required this.countedCount,
    required this.capacityCap,
  });

  final WalkInBlockReason reason;
  final int countedCount;
  final int? capacityCap;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final (icon, text) = switch (reason) {
      WalkInBlockReason.paused => (
        Icons.pause_circle_outline,
        messages.walkInBlockedPaused,
      ),
      WalkInBlockReason.draining => (
        Icons.hourglass_bottom,
        messages.walkInBlockedDraining,
      ),
      WalkInBlockReason.closed => (
        Icons.lock_outline,
        messages.walkInBlockedClosed,
      ),
      WalkInBlockReason.full => (
        Icons.warning_amber_rounded,
        messages.walkInBlockedFull(
          format.count(countedCount),
          format.count(capacityCap!),
        ),
      ),
    };
    return StatusNews(
      status: reason,
      builder: (_, isNews) => Semantics(
        container: true,
        liveRegion: isNews,
        child: InfoNote(
          key: const Key('staff_walkin_blocked_reason'),
          icon: icon,
          text: text,
          warning: true,
        ),
      ),
    );
  }
}

class _WalkInReceiptView extends StatelessWidget {
  const _WalkInReceiptView({required this.ticket, required this.onDone});

  final Ticket ticket;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final number = format.identifier(ticket.ticketNumber);
    final label = ticket.displayLabel?.trim();
    final hasLabel = label != null && label.isNotEmpty;

    return SingleChildScrollView(
      key: const Key('staff_walkin_receipt_scroll'),
      padding: const EdgeInsets.fromLTRB(
        PaperPassMetrics.pageMargin,
        0,
        PaperPassMetrics.pageMargin,
        PaperPassMetrics.lg,
      ),
      child: PassReveal(
        shouldLift: () => true,
        child: Column(
          key: const Key('staff_walkin_receipt'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.walkInReceiptTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                messages.staffWalkInAdded(number),
                key: const Key('staff_walkin_receipt_announcement'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.md),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(
                  PaperPassMetrics.largeRadius,
                ),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.xs,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TicketNumber(
                        number,
                        key: const Key('staff_walkin_receipt_number'),
                      ),
                    ),
                    Text(
                      hasLabel
                          ? messages.walkInReceiptLabel(label)
                          : messages.staffWalkInBadge,
                      style: theme.textTheme.labelLarge,
                    ),
                    Text(
                      messages.walkInReceiptReadAloud,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    Divider(height: 1, color: scheme.outlineVariant),
                    const SizedBox(height: PaperPassMetrics.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: PaperPassMetrics.sm,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        Expanded(
                          child: Text(
                            messages.walkInReceiptHint,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: PaperPassMetrics.lg),
            DawrPrimaryButton(
              key: const Key('staff_walkin_done'),
              label: messages.walkInReceiptDone,
              onPressed: onDone,
            ),
          ],
        ),
      ),
    );
  }
}

/// Confirms marking [ticketLabel] absent (C6); resolves to `true` on confirm.
Future<bool> showMarkAbsentSheet(
  BuildContext context, {
  required String ticketLabel,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _ConfirmSheet(
      key: const Key('staff_absent_sheet'),
      title: (messages) => messages.staffAbsentTitle(ticketLabel),
      body: (messages) => messages.staffAbsentBody,
      confirmLabel: (messages) => messages.staffActionMarkAbsent,
    ),
  );
  return confirmed ?? false;
}

class _ConfirmSheet extends ConsumerWidget {
  const _ConfirmSheet({
    required this.title,
    required this.body,
    required this.confirmLabel,
    super.key,
  });

  final String Function(AppLocalizations) title;
  final String Function(AppLocalizations) body;
  final String Function(AppLocalizations) confirmLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final enabled = ref.watch(queueOpsCanMutateProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PaperPassMetrics.pageMargin,
        0,
        PaperPassMetrics.pageMargin,
        PaperPassMetrics.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title(messages), style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          Text(body(messages), style: theme.textTheme.bodyMedium),
          const SizedBox(height: PaperPassMetrics.lg),
          DawrDestructiveButton(
            key: const Key('staff_sheet_confirm'),
            label: confirmLabel(messages),
            onPressed: enabled ? () => Navigator.of(context).pop(true) : null,
          ),
          const SizedBox(height: PaperPassMetrics.sm),
          DawrSecondaryButton(
            key: const Key('staff_sheet_cancel'),
            label: messages.staffAbsentKeep,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}
