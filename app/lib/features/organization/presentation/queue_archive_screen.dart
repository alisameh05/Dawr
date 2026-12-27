import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/domain/queue_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Matches `serverReadWait` so an unanswered live check never hangs forever.
const _archiveCheckTimeout = Duration(seconds: 3);

enum _ArchivePhase { confirm, reopened, notClosed, unconfirmed }

/// Admin confirmation screen for archiving a Closed Queue (API-14, R-05).
///
/// States the freed slot, dead codes, and kept history. If the Queue is
/// reopened while this screen is open (either via the live API-25 stream or a
/// `queues_not_closed` server rejection), shows the blocked state with the
/// live status and no blind retry. After an unconfirmed result, offers a live
/// server check first. Disables archiving while offline.
class QueueArchiveScreen extends ConsumerStatefulWidget {
  const QueueArchiveScreen({
    required this.orgId,
    required this.queueId,
    required this.onBack,
    required this.onArchived,
    required this.unavailableFallback,
    super.key,
  });

  final String orgId;
  final String queueId;
  final VoidCallback onBack;
  final VoidCallback onArchived;
  final Widget unavailableFallback;

  @override
  ConsumerState<QueueArchiveScreen> createState() => _QueueArchiveScreenState();
}

class _QueueArchiveScreenState extends ConsumerState<QueueArchiveScreen> {
  _ArchivePhase _phase = _ArchivePhase.confirm;
  bool _initialized = false;
  bool _archiving = false;
  bool _checkingLive = false;
  QueueStatus? _lastObservedStatus;
  String? _lastQueueName;
  String? _lastVenueName;
  String? _statusText;
  bool _statusIsAlert = false;

  @override
  void didUpdateWidget(QueueArchiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _phase = _ArchivePhase.confirm;
      _initialized = false;
      _archiving = false;
      _checkingLive = false;
      _lastObservedStatus = null;
      _lastQueueName = null;
      _lastVenueName = null;
      _statusText = null;
      _statusIsAlert = false;
    }
  }

  QueueConfig? _activeQueueById(Iterable<QueueConfig> queues) => queues
      .where((q) => q.queueId == widget.queueId && !q.archived)
      .firstOrNull;

  void _initializeIfNeeded(QueueConfig liveQueue) {
    if (_initialized) return;
    _initialized = true;
    _lastObservedStatus = liveQueue.status;
    if (liveQueue.status != QueueStatus.closed) {
      _phase = _ArchivePhase.notClosed;
    }
  }

  void _handleLiveStatusChange(QueueConfig liveQueue) {
    if (!_initialized) {
      _lastObservedStatus = liveQueue.status;
      return;
    }
    final previous = _lastObservedStatus;
    _lastObservedStatus = liveQueue.status;
    if (_archiving || _checkingLive || !mounted) return;
    if (_phase == _ArchivePhase.confirm &&
        previous == QueueStatus.closed &&
        liveQueue.status != QueueStatus.closed) {
      setState(() {
        _phase = _ArchivePhase.reopened;
        _statusText = null;
        _statusIsAlert = false;
      });
    } else if ((_phase == _ArchivePhase.notClosed ||
            _phase == _ArchivePhase.reopened) &&
        previous != QueueStatus.closed &&
        liveQueue.status == QueueStatus.closed) {
      setState(() {
        _phase = _ArchivePhase.confirm;
        _statusText = null;
        _statusIsAlert = false;
      });
    }
  }

  Future<void> _confirmArchive(
    QueueConfig current,
    String queueName,
    AppLocalizations messages,
  ) async {
    if (_archiving || _checkingLive || _phase != _ArchivePhase.confirm) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    // Re-check live state immediately before mutating.
    final liveQueue = switch (ref.read(
      organizationAndQueuesProvider(widget.orgId),
    )) {
      AsyncData(:final value) => _activeQueueById(value.queues),
      _ => current,
    };
    if (liveQueue == null) return;
    if (liveQueue.status != QueueStatus.closed) {
      setState(() {
        _lastObservedStatus = liveQueue.status;
        _phase = _ArchivePhase.reopened;
        _statusText = null;
        _statusIsAlert = false;
      });
      return;
    }

    setState(() {
      _archiving = true;
      _statusText = null;
      _statusIsAlert = false;
    });

    try {
      await repo.archiveQueue(orgId: widget.orgId, queueId: widget.queueId);
      if (!mounted) return;
      ref
          .read(queueDirectoryNoticeProvider.notifier)
          .set(QueueDirectoryArchived(queueName));
      widget.onArchived();
    } on Object catch (error) {
      if (!mounted) return;
      if (isUnconfirmed(error)) {
        setState(() {
          _archiving = false;
          _phase = _ArchivePhase.unconfirmed;
          _statusText = null;
          _statusIsAlert = false;
        });
        return;
      }
      if (error is ApiFailure && error.errorCode == 'queues_not_closed') {
        setState(() {
          _archiving = false;
          _phase = _ArchivePhase.reopened;
          _statusText = null;
          _statusIsAlert = false;
        });
        return;
      }
      if (_lastObservedStatus != null &&
          _lastObservedStatus != QueueStatus.closed) {
        setState(() {
          _archiving = false;
          _phase = _ArchivePhase.reopened;
          _statusText = null;
          _statusIsAlert = false;
        });
        return;
      }
      setState(() {
        _archiving = false;
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
      });
    }
  }

  Future<void> _checkLiveState(
    String queueName,
    AppLocalizations messages, {
    bool fromBlocked = false,
  }) async {
    if (_checkingLive || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _checkingLive = true;
      _statusText = null;
      _statusIsAlert = false;
    });

    try {
      final fresh =
          (await repo
                  .watchOrganizationAndQueues(
                    widget.orgId,
                    includeArchived: true,
                  )
                  .where((snapshot) => !snapshot.isFromCache)
                  .first
                  .timeout(_archiveCheckTimeout))
              .data;
      if (!mounted) return;
      final target = fresh.queues
          .where((q) => q.queueId == widget.queueId)
          .firstOrNull;
      if (target == null) {
        setState(() {
          _checkingLive = false;
          _phase = _ArchivePhase.confirm;
        });
        ref.invalidate(organizationAndQueuesProvider(widget.orgId));
        return;
      }
      if (target.archived) {
        ref
            .read(queueDirectoryNoticeProvider.notifier)
            .set(QueueDirectoryArchived(queueName));
        setState(() => _checkingLive = false);
        widget.onArchived();
        return;
      }
      _lastObservedStatus = target.status;
      if (target.status != QueueStatus.closed) {
        setState(() {
          _checkingLive = false;
          _phase = _ArchivePhase.reopened;
          _statusText = null;
          _statusIsAlert = false;
        });
        return;
      }
      setState(() {
        _checkingLive = false;
        _phase = _ArchivePhase.confirm;
        _statusText = fromBlocked
            ? null
            : messages.queueArchiveCheckStillClosed;
        _statusIsAlert = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _checkingLive = false;
        _statusText = messages.queueArchiveCheckFailed;
        _statusIsAlert = true;
      });
    }
  }

  void _refreshQueues() {
    ref.invalidate(organizationAndQueuesProvider(widget.orgId));
    ref.invalidate(organizationAllQueuesProvider(widget.orgId));
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final guard = ref.watch(offlineGuardProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final isBusy = _archiving || _checkingLive;

    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        if (next case AsyncData(:final value)) {
          final liveQueue = _activeQueueById(value.queues);
          if (liveQueue != null) {
            _handleLiveStatusChange(liveQueue);
          }
        }
      },
    );

    return PopScope(
      canPop: !isBusy,
      child: Scaffold(
        key: const Key('queue_archive_screen'),
        body: SafeArea(
          child: orgAsync.when(
            loading: () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ArchiveHeader(
                  title: messages.queueArchiveTitle,
                  venueName: null,
                  onBack: widget.onBack,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketSkeleton(label: messages.queueArchiveLoading),
                  ),
                ),
              ],
            ),
            error: (error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ArchiveHeader(
                  title: messages.queueArchiveTitle,
                  venueName: null,
                  onBack: widget.onBack,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketRetry(
                      key: const Key('queue_archive_error'),
                      message: failureCopy(messages, error),
                      retry: _refreshQueues,
                    ),
                  ),
                ),
              ],
            ),
            data: (data) {
              final activeQueues = data.queues
                  .where((queue) => !queue.archived)
                  .toList();
              final queue = _activeQueueById(activeQueues);
              final venueName = BilingualName(
                arabic: data.organization.nameAr,
                english: data.organization.nameEn,
              ).resolveLocalized(messages);
              if (queue == null) {
                // While archiving is still in flight, wait calmly for the
                // command reply rather than flashing "not confirmed" or
                // "unavailable" if the live stream drops the Queue first.
                if (_archiving) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ArchiveHeader(
                        title: messages.queueArchiveTitle,
                        venueName: _lastVenueName ?? venueName,
                        onBack: null,
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(
                            PaperPassMetrics.pageMargin,
                          ),
                          child: TicketSkeleton(
                            label: messages.queueArchiveInProgress,
                          ),
                        ),
                      ),
                    ],
                  );
                }
                // Keep the unconfirmed view visible even if the live stream
                // already dropped the newly archived Queue while the command
                // reply was lost or the live state check is running.
                if (_lastQueueName != null &&
                    (_phase == _ArchivePhase.unconfirmed || _checkingLive)) {
                  final savedName = _lastQueueName!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ArchiveHeader(
                        title: messages.queueArchiveTitle,
                        venueName: _lastVenueName ?? venueName,
                        onBack: isBusy ? null : widget.onBack,
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const Key('queue_archive_body'),
                          padding: const EdgeInsets.all(
                            PaperPassMetrics.pageMargin,
                          ),
                          child: _UnconfirmedBody(
                            queueName: savedName,
                            isOffline: guard.isOffline,
                            canCheck: guard.canMutate && !_checkingLive,
                            checking: _checkingLive,
                            statusText: _statusText,
                            statusIsAlert: _statusIsAlert,
                            onCheckLive: () =>
                                _checkLiveState(savedName, messages),
                            onBack: widget.onBack,
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ArchiveHeader(
                      title: messages.queueArchiveTitle,
                      venueName: null,
                      onBack: isBusy ? null : widget.onBack,
                    ),
                    Expanded(child: widget.unavailableFallback),
                  ],
                );
              }

              _initializeIfNeeded(queue);

              final queueName = BilingualName(
                arabic: queue.nameAr,
                english: queue.nameEn,
              ).resolveLocalized(messages);
              _lastQueueName = queueName;
              _lastVenueName = venueName;
              final isBlocked =
                  _phase == _ArchivePhase.reopened ||
                  _phase == _ArchivePhase.notClosed;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ArchiveHeader(
                    title: isBlocked
                        ? messages.queueArchiveBlockedTitle
                        : messages.queueArchiveTitle,
                    venueName: venueName,
                    onBack: isBusy ? null : widget.onBack,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('queue_archive_body'),
                      padding: const EdgeInsets.all(
                        PaperPassMetrics.pageMargin,
                      ),
                      child: switch (_phase) {
                        _ArchivePhase.reopened ||
                        _ArchivePhase.notClosed => _BlockedBody(
                          queue: queue,
                          queueName: queueName,
                          activeCount: activeQueues.length,
                          reopened: _phase == _ArchivePhase.reopened,
                          checking: _checkingLive,
                          canRefresh: guard.canMutate && !_checkingLive,
                          statusText: _statusText,
                          statusIsAlert: _statusIsAlert,
                          onRefresh: () => _checkLiveState(
                            queueName,
                            messages,
                            fromBlocked: true,
                          ),
                          onBack: widget.onBack,
                        ),
                        _ArchivePhase.unconfirmed => _UnconfirmedBody(
                          queueName: queueName,
                          isOffline: guard.isOffline,
                          canCheck: guard.canMutate && !_checkingLive,
                          checking: _checkingLive,
                          statusText: _statusText,
                          statusIsAlert: _statusIsAlert,
                          onCheckLive: () =>
                              _checkLiveState(queueName, messages),
                          onBack: widget.onBack,
                        ),
                        _ArchivePhase.confirm => _ConfirmBody(
                          queue: queue,
                          queueName: queueName,
                          activeCount: activeQueues.length,
                          isOffline: guard.isOffline,
                          canArchive: guard.canMutate && !_archiving,
                          archiving: _archiving,
                          statusText: _statusText,
                          statusIsAlert: _statusIsAlert,
                          onConfirm: () =>
                              _confirmArchive(queue, queueName, messages),
                          onKeep: widget.onBack,
                        ),
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ArchiveHeader extends StatelessWidget {
  const _ArchiveHeader({
    required this.title,
    required this.venueName,
    required this.onBack,
  });

  final String title;
  final String? venueName;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.xs,
        vertical: PaperPassMetrics.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          BackButton(key: const Key('queue_archive_back'), onPressed: onBack),
          DawrLogo(size: 32, semanticLabel: messages.logoLabel),
          const SizedBox(width: PaperPassMetrics.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                end: PaperPassMetrics.pageMargin,
                top: PaperPassMetrics.xs,
                bottom: PaperPassMetrics.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  if (venueName != null)
                    Text(
                      '$venueName · ${messages.adminRoleBadge}',
                      key: const Key('queue_archive_context'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmBody extends StatelessWidget {
  const _ConfirmBody({
    required this.queue,
    required this.queueName,
    required this.activeCount,
    required this.isOffline,
    required this.canArchive,
    required this.archiving,
    required this.statusText,
    required this.statusIsAlert,
    required this.onConfirm,
    required this.onKeep,
  });

  final QueueConfig queue;
  final String queueName;
  final int activeCount;
  final bool isOffline;
  final bool canArchive;
  final bool archiving;
  final String? statusText;
  final bool statusIsAlert;
  final VoidCallback onConfirm;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final afterCount = activeCount > 0 ? activeCount - 1 : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (isOffline)
          InfoNote(
            key: const Key('queue_archive_offline_note'),
            icon: Icons.cloud_off_outlined,
            text: messages.queueArchiveOfflineNote,
            warning: true,
          ),
        if (statusText != null)
          InlineStatus(
            key: const Key('queue_archive_status'),
            text: statusText!,
            isAlert: statusIsAlert,
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    messages.queueArchiveHeading(queueName),
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    _PrefixPill(prefix: queue.prefix),
                    QueueStatusRibbon(queue.status, announce: false),
                    Text(
                      messages.queueArchiveZeroActive,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const Divider(),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Text(
                      messages.queueArchiveSlotsLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      messages.queueArchiveSlotsChange(
                        format.count(activeCount),
                        format.count(afterCount),
                        format.count(QueueRuleLimits.maxActiveQueues),
                      ),
                      key: const Key('queue_archive_slot_change'),
                      style: theme.textTheme.labelLarge,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                _ImpactRow(
                  icon: Icons.check_circle_outline_rounded,
                  text: messages.queueArchiveFreedSlot,
                ),
                _ImpactRow(
                  icon: Icons.qr_code_2_rounded,
                  text: messages.queueArchiveDeadCodes,
                ),
                _ImpactRow(
                  icon: Icons.analytics_outlined,
                  text: messages.queueArchiveKeptHistory,
                ),
              ],
            ),
          ),
        ),
        if (archiving)
          InlineStatus(
            text: messages.queueArchiveInProgress,
            isAlert: false,
            isAnnounced: false,
          ),
        DawrDestructiveButton(
          key: const Key('queue_archive_confirm'),
          label: messages.queueArchiveConfirmAction(queueName),
          onPressed: canArchive ? onConfirm : null,
        ),
        DawrSecondaryButton(
          key: const Key('queue_archive_keep'),
          label: messages.queueArchiveKeepAction(queueName),
          onPressed: archiving ? null : onKeep,
        ),
      ],
    );
  }
}

class _BlockedBody extends StatelessWidget {
  const _BlockedBody({
    required this.queue,
    required this.queueName,
    required this.activeCount,
    required this.reopened,
    required this.checking,
    required this.canRefresh,
    required this.statusText,
    required this.statusIsAlert,
    required this.onRefresh,
    required this.onBack,
  });

  final QueueConfig queue;
  final String queueName;
  final int activeCount;
  final bool reopened;
  final bool checking;
  final bool canRefresh;
  final String? statusText;
  final bool statusIsAlert;
  final VoidCallback onRefresh;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);

    final streamStillClosed = queue.status == QueueStatus.closed;
    final title = reopened
        ? (streamStillClosed
              ? messages.queueArchiveBlockedTitle
              : messages.queueArchiveReopenedTitle(queueName))
        : messages.queueArchiveNotClosedTitle;
    final body = reopened
        ? (streamStillClosed
              ? messages.queueArchiveRejectedPendingBody
              : messages.queueArchiveReopenedBody)
        : messages.queueArchiveNotClosedBody(queueName);

    return Column(
      key: const Key('queue_archive_blocked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.warning,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: colors.onWarning.withValues(alpha: 0.3)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Icon(Icons.sync_problem_rounded, color: colors.onWarning),
                Expanded(
                  child: Semantics(
                    role: SemanticsRole.alert,
                    container: true,
                    explicitChildNodes: true,
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: PaperPassMetrics.xs,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onWarning,
                            ),
                          ),
                          Text(
                            body,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onWarning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Text(
                      messages.queueArchiveCurrentCapacity,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      messages.queueDirectoryActiveCount(
                        format.count(activeCount),
                        format.count(QueueRuleLimits.maxActiveQueues),
                      ),
                      style: theme.textTheme.labelLarge,
                    ),
                  ],
                ),
                const Divider(),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    _PrefixPill(prefix: queue.prefix),
                    Text(queueName, style: theme.textTheme.labelLarge),
                    if (!(reopened && streamStillClosed))
                      QueueStatusRibbon(queue.status, announce: false),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (statusText != null)
          InlineStatus(
            key: const Key('queue_archive_status'),
            text: statusText!,
            isAlert: statusIsAlert,
          ),
        if (checking)
          InlineStatus(
            text: messages.queueArchiveCheckingLive,
            isAlert: false,
            isAnnounced: false,
          ),
        DawrSecondaryButton(
          key: const Key('queue_archive_refresh'),
          label: messages.queueArchiveRefreshAction,
          onPressed: canRefresh ? onRefresh : null,
        ),
        DawrPrimaryButton(
          key: const Key('queue_archive_back_to_queues'),
          label: messages.queueArchiveBackToQueues,
          onPressed: checking ? null : onBack,
        ),
      ],
    );
  }
}

class _UnconfirmedBody extends StatelessWidget {
  const _UnconfirmedBody({
    required this.queueName,
    required this.isOffline,
    required this.canCheck,
    required this.checking,
    required this.statusText,
    required this.statusIsAlert,
    required this.onCheckLive,
    required this.onBack,
  });

  final String queueName;
  final bool isOffline;
  final bool canCheck;
  final bool checking;
  final String? statusText;
  final bool statusIsAlert;
  final VoidCallback onCheckLive;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (isOffline)
          InfoNote(
            key: const Key('queue_archive_offline_note'),
            icon: Icons.cloud_off_outlined,
            text: messages.queueArchiveOfflineUnconfirmedNote,
            warning: true,
          ),
        DecoratedBox(
          key: const Key('queue_archive_uncertain'),
          decoration: BoxDecoration(
            color: colors.warning,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: colors.onWarning.withValues(alpha: 0.3)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Semantics(
              role: SemanticsRole.alert,
              container: true,
              explicitChildNodes: true,
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: PaperPassMetrics.xs,
                  children: [
                    Text(
                      messages.queueArchiveUncertainTitle,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onWarning,
                      ),
                    ),
                    Text(
                      messages.queueArchiveUncertainBody(queueName),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onWarning,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (statusText != null)
          InlineStatus(
            key: const Key('queue_archive_status'),
            text: statusText!,
            isAlert: statusIsAlert,
          ),
        if (checking)
          InlineStatus(
            text: messages.queueArchiveCheckingLive,
            isAlert: false,
            isAnnounced: false,
          ),
        InfoNote(
          icon: Icons.info_outline_rounded,
          text: messages.queueArchiveNeverAutoRepeat,
        ),
        DawrPrimaryButton(
          key: const Key('queue_archive_check_live'),
          label: messages.queueArchiveCheckLiveAction,
          onPressed: canCheck ? onCheckLive : null,
        ),
        DawrSecondaryButton(
          key: const Key('queue_archive_back_to_queues'),
          label: messages.queueArchiveBackToQueues,
          onPressed: checking ? null : onBack,
        ),
      ],
    );
  }
}

class _ImpactRow extends StatelessWidget {
  const _ImpactRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.sm,
      children: [
        Icon(icon, size: 20, color: scheme.onSurfaceVariant),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }
}

class _PrefixPill extends StatelessWidget {
  const _PrefixPill({required this.prefix});

  final String prefix;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.sm,
        vertical: PaperPassMetrics.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(PaperPassMetrics.smallRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Text(format.identifier(prefix), style: theme.textTheme.labelSmall),
    );
  }
}
