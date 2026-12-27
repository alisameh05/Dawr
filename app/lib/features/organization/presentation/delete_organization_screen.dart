import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/presentation/organization_deletion.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Live projection details for one active Queue passed in from app-level
/// routing so this feature avoids importing `queue_ops` directly (AD-11).
typedef OrgDeleteQueueState = ({
  QueueStatus status,
  int? waitingCount,
  bool hasActiveTicket,
  bool isLoaded,
  bool isLoading,
  bool hasError,
});

/// Guarded Admin screen for deleting an Organization (R-03, API-06, SC-03).
///
/// Order: verify every non-archived Queue is Closed with zero active visits,
/// require a recent sign-in within 300 seconds (reusing [DeletionSignInView] and
/// [RecentSignInGuard] through the `auth` public export), display consequences,
/// require exact LTR text `DELETE`, lock navigation while pending, offer a
/// status check on unconfirmed outcomes, and show a receipt after the session
/// transitions to no Organization.
class DeleteOrganizationScreen extends ConsumerStatefulWidget {
  const DeleteOrganizationScreen({
    required this.orgId,
    required this.onClose,
    required this.onOpenQueueDesk,
    this.liveQueues = const {},
    this.onRefreshQueues,
    super.key,
  });

  final String orgId;
  final VoidCallback onClose;
  final void Function(String queueId) onOpenQueueDesk;
  final Map<String, OrgDeleteQueueState> liveQueues;
  final VoidCallback? onRefreshQueues;

  @override
  ConsumerState<DeleteOrganizationScreen> createState() =>
      _DeleteOrganizationScreenState();
}

class _DeleteOrganizationScreenState
    extends ConsumerState<DeleteOrganizationScreen>
    with WidgetsBindingObserver, RecentSignInGuard {
  final _phrase = TextEditingController();

  bool _serverQueuesNotClosed = false;
  bool _awaitingQueueRefresh = false;
  Map<String, OrgDeleteQueueState>? _staleLiveQueuesBeforeRefresh;
  bool _reopenedWhileConfirming = false;
  Set<String> _reopenedQueueIds = const {};
  DeletionNotice? _notice;

  /// Whether the step on screen replaced another one, driving [StatusNews].
  bool _hasMoved = false;
  bool _wasAllClosed = false;
  bool _hadInitialData = false;

  @override
  void initState() {
    super.initState();
    initRecentSignIn();
    _hasMoved = false;
  }

  @override
  void didUpdateWidget(DeleteOrganizationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _phrase.clear();
      _serverQueuesNotClosed = false;
      _awaitingQueueRefresh = false;
      _staleLiveQueuesBeforeRefresh = null;
      _reopenedWhileConfirming = false;
      _reopenedQueueIds = const {};
      _notice = null;
      _hasMoved = false;
      _wasAllClosed = false;
      _hadInitialData = false;
      resetRecentSignIn();
      _hasMoved = false;
      return;
    }
    if (oldWidget.liveQueues != widget.liveQueues) {
      if (!identical(widget.liveQueues, _staleLiveQueuesBeforeRefresh)) {
        _staleLiveQueuesBeforeRefresh = null;
      }
      final orgAsync = ref.read(organizationAndQueuesProvider(widget.orgId));
      if (orgAsync case AsyncData(:final value) when !orgAsync.isLoading) {
        _reconcileQueueSnapshot(value.queues);
      }
    }
  }

  @override
  void dispose() {
    disposeRecentSignIn();
    _phrase.dispose();
    super.dispose();
  }

  @override
  void onSignInRequired() {
    _notice = null;
    _hasMoved = true;
    _phrase.clear();
  }

  void _signedInAgain() {
    if (!mounted) return;
    setState(() {
      _notice = (copy: _signedInCopy, isAlert: false);
      _hasMoved = true;
      recordFreshSignIn();
    });
  }

  bool _isQueueBlockingDeletion(QueueConfig queue) {
    final live = widget.liveQueues[queue.queueId];
    final status = live?.status ?? queue.status;
    final waiting = live?.waitingCount ?? 0;
    final hasActive = live?.hasActiveTicket ?? false;
    return status != QueueStatus.closed || waiting > 0 || hasActive;
  }

  List<QueueConfig> _blockingQueuesFrom(List<QueueConfig> queues) => [
    for (final queue in queues)
      if (!queue.archived && _isQueueBlockingDeletion(queue)) queue,
  ];

  bool _hasUnresolvedProjection(List<QueueConfig> activeQueues) {
    if (widget.liveQueues.isEmpty && activeQueues.isNotEmpty) return false;
    return activeQueues.any((q) {
      final live = widget.liveQueues[q.queueId];
      if (live == null) return false;
      if (_awaitingQueueRefresh && live.isLoading) return true;
      return !live.isLoaded && !live.hasError;
    });
  }

  bool _hasErroredProjection(List<QueueConfig> activeQueues) =>
      activeQueues.any((q) {
        final live = widget.liveQueues[q.queueId];
        if (live == null) return false;
        return live.hasError && (_awaitingQueueRefresh || !live.isLoaded);
      });

  void _reconcileQueueSnapshot(List<QueueConfig> queues) {
    final activeQueues = queues.where((q) => !q.archived).toList();
    if (_awaitingQueueRefresh &&
        activeQueues.isNotEmpty &&
        identical(widget.liveQueues, _staleLiveQueuesBeforeRefresh)) {
      return;
    }
    if (_hasUnresolvedProjection(activeQueues) ||
        _hasErroredProjection(activeQueues)) {
      return;
    }
    final blocking = _blockingQueuesFrom(activeQueues);
    final allClosedNow = blocking.isEmpty;

    if (!_hadInitialData) {
      _hadInitialData = true;
      _wasAllClosed = allClosedNow;
      if (_awaitingQueueRefresh && allClosedNow) {
        _awaitingQueueRefresh = false;
        _staleLiveQueuesBeforeRefresh = null;
        _serverQueuesNotClosed = false;
      }
      return;
    }
    if (_wasAllClosed && !allClosedNow) {
      _wasAllClosed = false;
      _awaitingQueueRefresh = false;
      _staleLiveQueuesBeforeRefresh = null;
      _reopenedWhileConfirming = true;
      _reopenedQueueIds = {for (final q in blocking) q.queueId};
      _phrase.clear();
      _hasMoved = true;
    } else if (!_wasAllClosed && !allClosedNow) {
      final nextIds = {for (final q in blocking) q.queueId};
      if (_reopenedWhileConfirming &&
          !nextIds.every(_reopenedQueueIds.contains)) {
        _reopenedQueueIds = {..._reopenedQueueIds, ...nextIds};
        _hasMoved = true;
      }
    } else if (allClosedNow && (!_wasAllClosed || _awaitingQueueRefresh)) {
      _wasAllClosed = true;
      _awaitingQueueRefresh = false;
      _staleLiveQueuesBeforeRefresh = null;
      _serverQueuesNotClosed = false;
      _reopenedWhileConfirming = false;
      _reopenedQueueIds = const {};
      _hasMoved = true;
    }
  }

  void _refreshLiveQueues() {
    ref.invalidate(organizationAndQueuesProvider(widget.orgId));
    ref.invalidate(organizationTeamProvider(widget.orgId));
    widget.onRefreshQueues?.call();
  }

  void _manualCheckQueues() {
    setState(() {
      _awaitingQueueRefresh = true;
      _staleLiveQueuesBeforeRefresh = widget.liveQueues;
      _hasMoved = false;
    });
    _refreshLiveQueues();
  }

  Future<void> _submit(BilingualName venueName) async {
    setState(reviewSignIn);
    if (needsSignIn ||
        _phrase.text != AuthContractLimits.deleteConfirmPhrase ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    setState(() {
      _notice = null;
      _hasMoved = false;
      _serverQueuesNotClosed = false;
      _awaitingQueueRefresh = false;
    });
    await ref
        .read(organizationDeletionProvider.notifier)
        .submit(
          orgId: widget.orgId,
          venueName: venueName,
          confirmPhrase: _phrase.text,
        );
  }

  void _showOutcome(OrganizationDeletionIdle outcome) {
    if (outcome.refusal case final refusal?) {
      _explain(refusal);
    } else if (outcome.stillExists) {
      _phrase.clear();
      reviewSignIn();
      _notice = (copy: _stillExistsCopy, isAlert: true);
      _hasMoved = true;
    }
  }

  void _explain(Object failure) {
    switch (failure) {
      case ApiFailure(errorCode: 'reauth_required'):
        requireSignIn();
      case ApiFailure(errorCode: 'queues_not_closed'):
        _phrase.clear();
        _serverQueuesNotClosed = true;
        _awaitingQueueRefresh = false;
        _reopenedWhileConfirming = true;
        _notice = null;
        _hasMoved = true;
        _refreshLiveQueues();
      default:
        _notice = (
          copy: (messages) => failureCopy(messages, failure),
          isAlert: true,
        );
        _hasMoved = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    ref.listen(organizationDeletionProvider, (_, next) {
      if (next is OrganizationDeletionIdle) {
        setState(() => _showOutcome(next));
      }
    });
    ref.listen(organizationAndQueuesProvider(widget.orgId), (_, next) {
      if (next case AsyncData(:final value) when !next.isLoading) {
        setState(() => _reconcileQueueSnapshot(value.queues));
      }
    });

    switch (ref.watch(organizationDeletionProvider)) {
      case OrganizationDeletionPending() || OrganizationDeletionReceipt():
        return const _OrgDeletionPendingView();
      case OrganizationDeletionUnconfirmed(:final check, :final isSigningOut):
        return _OrgDeletionUnconfirmedView(
          check: check,
          isSigningOut: isSigningOut,
          onCheck: ref.read(organizationDeletionProvider.notifier).checkStatus,
        );
      case OrganizationDeletionIdle():
        break;
    }

    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final known = orgAsync.value;
    final activeQueues = known == null
        ? const <QueueConfig>[]
        : known.queues.where((q) => !q.archived).toList();
    final projectionsLoading =
        known != null && _hasUnresolvedProjection(activeQueues);
    final projectionsErrored =
        known != null && _hasErroredProjection(activeQueues);

    if (known == null ||
        orgAsync.hasError ||
        (!_serverQueuesNotClosed &&
            (projectionsLoading || projectionsErrored))) {
      final hasFailed =
          (orgAsync.hasError && !orgAsync.isLoading) ||
          (projectionsErrored && !projectionsLoading);
      return DeletionPage(
        appBarTitle: messages.deleteOrgTitle,
        scaffoldKey: const Key('delete_organization_screen'),
        title: messages.deleteOrgTitle,
        onClose: widget.onClose,
        children: [
          StatusNews(
            status: hasFailed,
            builder: (_, isNews) => InlineStatus(
              text: hasFailed
                  ? messages.deleteOrgReadFailed
                  : messages.deleteOrgChecking,
              isAlert: hasFailed,
              isAnnounced: isNews,
            ),
          ),
          if (hasFailed)
            DawrPrimaryButton(
              key: const Key('delete_org_retry_read'),
              label: messages.retryAction,
              onPressed: _refreshLiveQueues,
            )
          else
            DawrDestructiveButton(
              label: messages.deleteOrgConfirmAction,
              onPressed: null,
            ),
        ],
      );
    }

    final venueName = BilingualName(
      arabic: known.organization.nameAr,
      english: known.organization.nameEn,
    );
    final blockingQueues = _blockingQueuesFrom(activeQueues);
    if (!_hadInitialData) {
      _hadInitialData = true;
      _wasAllClosed = blockingQueues.isEmpty;
    }

    if (blockingQueues.isNotEmpty || _serverQueuesNotClosed) {
      return _NotClosedQueuesView(
        venueName: venueName,
        openQueues: blockingQueues,
        liveQueues: widget.liveQueues,
        reopenedWhileConfirming: _reopenedWhileConfirming,
        reopenedQueueIds: _reopenedQueueIds,
        serverBlockedWithoutOpenList: blockingQueues.isEmpty,
        isNews: _hasMoved,
        onOpenQueueDesk: widget.onOpenQueueDesk,
        onRefreshQueues: _manualCheckQueues,
        onClose: widget.onClose,
      );
    }

    if (needsSignIn) {
      return DeletionSignInView(
        appBarTitle: messages.deleteOrgTitle,
        scaffoldKey: const Key('delete_organization_screen'),
        title: messages.deleteOrgSignInTitle,
        body: messages.deleteOrgSignInBody(
          format.durationMinutes(recentSignInWindow.inMinutes),
        ),
        usesPassword:
            ref.read(authRepositoryProvider).currentUser?.hasPasswordProvider ??
            false,
        notice: _notice,
        isNews: _hasMoved,
        onSignedIn: _signedInAgain,
        onClose: widget.onClose,
      );
    }

    final teamAsync = ref.watch(organizationTeamProvider(widget.orgId));
    final pendingInvites = teamAsync.value?.pendingInvites.length;
    final staffCount =
        teamAsync.value?.staffMembers.length ?? known.organization.staffCount;
    final connection = ref.watch(offlineGuardProvider);
    final hasOnlineReadFailure =
        !connection.isOffline &&
        ((teamAsync.hasError && !teamAsync.isLoading) ||
            (connection.readFailed && !connection.canMutate));
    final word = format.identifier(AuthContractLimits.deleteConfirmPhrase);
    final resolvedVenue = venueName.resolveLocalized(messages);
    final notice = _notice;

    return DeletionPage(
      appBarTitle: messages.deleteOrgTitle,
      scaffoldKey: const Key('delete_organization_screen'),
      title: messages.deleteOrgHeading(resolvedVenue),
      onClose: widget.onClose,
      children: [
        StatusNews(
          status: notice,
          isNew: _hasMoved || notice != null,
          builder: (_, isFresh) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              if (notice != null)
                InlineStatus(
                  key: const Key('delete_org_notice'),
                  text: notice.copy(messages),
                  isAlert: notice.isAlert,
                  isAnnounced: isFresh,
                ),
              InlineStatus(
                text: messages.deleteOrgPermanent,
                isAlert: true,
                isAnnounced: isFresh && _hasMoved && notice == null,
              ),
            ],
          ),
        ),
        if (hasOnlineReadFailure) ...[
          StatusNews(
            status: hasOnlineReadFailure,
            builder: (_, isFresh) => InlineStatus(
              key: const Key('delete_org_read_failed_notice'),
              text: messages.deleteOrgReadFailed,
              isAlert: true,
              isAnnounced: isFresh,
            ),
          ),
          DawrPrimaryButton(
            key: const Key('delete_org_retry_read'),
            label: messages.retryAction,
            onPressed: _refreshLiveQueues,
          ),
        ],
        DeletionPoint(
          icon: Icons.inventory_2_outlined,
          text: messages.deleteOrgConsequenceQueues(
            activeQueues.length,
            format.count(activeQueues.length),
          ),
        ),
        DeletionPoint(
          icon: Icons.group_off_outlined,
          text: messages.deleteOrgConsequenceStaff(
            staffCount,
            format.count(staffCount),
          ),
        ),
        DeletionPoint(
          icon: Icons.mail_outline_rounded,
          text: pendingInvites == null
              ? messages.deleteOrgConsequenceInvitesGeneric
              : messages.deleteOrgConsequenceInvites(
                  pendingInvites,
                  format.count(pendingInvites),
                ),
        ),
        DeletionPoint(
          icon: Icons.qr_code_2_outlined,
          text: messages.deleteOrgConsequenceCodes,
        ),
        DeletionPoint(
          icon: Icons.check_circle_outline_rounded,
          text: messages.deleteOrgConsequenceAccount,
        ),
        DawrTextField(
          key: const Key('delete_org_confirm_field'),
          controller: _phrase,
          label: messages.deleteOrgConfirmLabel(word),
          hint: messages.deleteOrgConfirmHint,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {
            _notice = null;
            _hasMoved = false;
          }),
          onSubmitted: (_) => _submit(venueName),
        ),
        if (connection.isOffline)
          InfoNote(
            key: const Key('delete_org_offline_note'),
            icon: Icons.cloud_off_outlined,
            text: messages.deleteOrgOffline,
          ),
        ListenableBuilder(
          listenable: _phrase,
          builder: (_, _) => DawrDestructiveButton(
            key: const Key('delete_org_confirm'),
            label: messages.deleteOrgConfirmAction,
            onPressed:
                connection.canMutate &&
                    _phrase.text == AuthContractLimits.deleteConfirmPhrase
                ? () => _submit(venueName)
                : null,
          ),
        ),
      ],
    );
  }

  static String _signedInCopy(AppLocalizations messages) =>
      messages.deleteOrgSignInDone(
        PaperPassFormat(messages.localeName)
            .identifier(AuthContractLimits.deleteConfirmPhrase),
      );

  static String _stillExistsCopy(AppLocalizations messages) =>
      messages.deleteOrgStillExists;
}

class _NotClosedQueuesView extends StatelessWidget {
  const _NotClosedQueuesView({
    required this.venueName,
    required this.openQueues,
    required this.liveQueues,
    required this.reopenedWhileConfirming,
    required this.reopenedQueueIds,
    required this.serverBlockedWithoutOpenList,
    required this.isNews,
    required this.onOpenQueueDesk,
    required this.onRefreshQueues,
    required this.onClose,
  });

  final BilingualName venueName;
  final List<QueueConfig> openQueues;
  final Map<String, OrgDeleteQueueState> liveQueues;
  final bool reopenedWhileConfirming;
  final Set<String> reopenedQueueIds;
  final bool serverBlockedWithoutOpenList;
  final bool isNews;
  final void Function(String queueId) onOpenQueueDesk;
  final VoidCallback onRefreshQueues;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final namedQueueIds = [
      for (final queue in openQueues)
        if (reopenedQueueIds.isEmpty ||
            reopenedQueueIds.contains(queue.queueId))
          queue.queueId,
    ];
    final namedReopened = resolveActiveQueueNames(
      namedQueueIds,
      openQueues,
      messages,
    );

    final bannerText = switch ((
      reopenedWhileConfirming,
      serverBlockedWithoutOpenList,
      namedReopened.isNotEmpty,
    )) {
      (true, _, true) => messages.deleteOrgReopenedBody(namedReopened),
      (_, true, false) => messages.deleteOrgNotClosedServerBody,
      _ => messages.deleteOrgNotClosedBody,
    };

    return DeletionPage(
      appBarTitle: messages.deleteOrgTitle,
      scaffoldKey: const Key('delete_organization_screen'),
      title: messages.deleteOrgNotClosedTitle,
      onClose: onClose,
      children: [
        StatusNews(
          status: (
            reopenedWhileConfirming,
            serverBlockedWithoutOpenList,
            namedReopened,
          ),
          isNew: isNews,
          builder: (_, isFresh) => InlineStatus(
            key: const Key('delete_org_not_closed_status'),
            text: bannerText,
            isAlert: true,
            isAnnounced: isFresh,
          ),
        ),
        for (final queue in openQueues)
          _OpenQueueCard(
            key: ValueKey('delete_org_open_queue_${queue.queueId}'),
            queue: queue,
            live: liveQueues[queue.queueId],
            onOpenDesk: () => onOpenQueueDesk(queue.queueId),
          ),
        if (serverBlockedWithoutOpenList)
          DawrPrimaryButton(
            key: const Key('delete_org_refresh_queues'),
            label: messages.deleteOrgRefreshQueuesAction,
            onPressed: onRefreshQueues,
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.sm,
              children: [
                Text(
                  messages.deleteOrgHeading(
                    venueName.resolveLocalized(messages),
                  ),
                  style: theme.textTheme.labelLarge,
                ),
                DeletionPoint(
                  icon: Icons.check_circle_outline_rounded,
                  text: messages.deleteOrgConsequenceAccount,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OpenQueueCard extends StatelessWidget {
  const _OpenQueueCard({
    required this.queue,
    required this.live,
    required this.onOpenDesk,
    super.key,
  });

  final QueueConfig queue;
  final OrgDeleteQueueState? live;
  final VoidCallback onOpenDesk;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final status = live?.status ?? queue.status;
    final waiting = live?.waitingCount;
    final hasActive = live?.hasActiveTicket ?? false;
    final queueName = BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Text(queueName, style: theme.textTheme.titleMedium),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: PaperPassMetrics.sm,
              runSpacing: PaperPassMetrics.xs,
              children: [
                QueueStatusRibbon(status, announce: false),
                if (waiting != null)
                  Text(
                    messages.deleteOrgWaitingCount(
                      waiting,
                      format.count(waiting),
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (hasActive)
                  Text(
                    messages.deleteOrgActiveVisitNote,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            DawrSecondaryButton(
              key: ValueKey('delete_org_open_desk_${queue.queueId}'),
              label: messages.deleteOrgOpenDeskAction,
              onPressed: onOpenDesk,
            ),
          ],
        ),
      ),
    );
  }
}

class _OrgDeletionPendingView extends StatelessWidget {
  const _OrgDeletionPendingView();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return DeletionPage(
      appBarTitle: messages.deleteOrgTitle,
      scaffoldKey: const Key('delete_organization_screen'),
      title: messages.deleteOrgTitle,
      children: [
        StatusNews(
          builder: (_, isNews) => InlineStatus(
            text: messages.deleteOrgPending,
            isAlert: false,
            isAnnounced: isNews,
          ),
        ),
        Text(messages.deleteOrgPendingBody),
      ],
    );
  }
}

class _OrgDeletionUnconfirmedView extends ConsumerWidget {
  const _OrgDeletionUnconfirmedView({
    required this.check,
    required this.isSigningOut,
    required this.onCheck,
  });

  final OrganizationDeletionCheck check;
  final bool isSigningOut;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final isOffline = ref.watch(offlineGuardProvider).isOffline;
    final isChecking = check == OrganizationDeletionCheck.running;
    final found = switch (check) {
      OrganizationDeletionCheck.none => null,
      OrganizationDeletionCheck.running => messages.deleteOrgCheckPending,
      OrganizationDeletionCheck.failed => messages.deleteOrgCheckFailed,
    };
    return DeletionPage(
      appBarTitle: messages.deleteOrgTitle,
      scaffoldKey: const Key('delete_organization_screen'),
      title: messages.deleteOrgUnknownTitle,
      children: [
        StatusNews(
          status: check,
          builder: (_, isNews) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              InlineStatus(
                text: messages.deleteOrgUnknownBody,
                isAlert: true,
                isAnnounced: isNews && found == null,
              ),
              if (found != null)
                InlineStatus(
                  text: found,
                  isAlert: check == OrganizationDeletionCheck.failed,
                  isAnnounced: isNews,
                ),
            ],
          ),
        ),
        if (isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.deleteOrgCheckOffline,
          ),
        DawrPrimaryButton(
          key: const Key('delete_org_check_status'),
          label: isChecking
              ? messages.deleteOrgCheckPending
              : messages.deleteOrgCheckAction,
          onPressed: isChecking || isSigningOut || isOffline ? null : onCheck,
        ),
        if (check == OrganizationDeletionCheck.failed)
          SignOutButton(
            enabled: !isSigningOut,
            signOut: ref.read(organizationDeletionProvider.notifier).signOut,
          ),
      ],
    );
  }
}
