import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/domain/staff_invite_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Team tab: displays Staff capacity ("N of 10 used"), active members
/// with Queue reassignment and removal, pending invites with confirmed
/// revocation, and the entry to Invite Staff (R-04, API-08, API-10, API-26).
class TeamScreen extends ConsumerStatefulWidget {
  const TeamScreen({
    required this.orgId,
    required this.onOpenSettings,
    required this.onInviteStaff,
    super.key,
  });

  final String orgId;
  final VoidCallback onOpenSettings;
  final VoidCallback onInviteStaff;

  @override
  ConsumerState<TeamScreen> createState() => _TeamScreenState();
}

sealed class _ActiveTeamSheet {
  const _ActiveTeamSheet();
}

final class _RevokeSheetToken extends _ActiveTeamSheet {
  const _RevokeSheetToken(this.inviteId);

  final String inviteId;
}

final class _AssignSheetToken extends _ActiveTeamSheet {
  const _AssignSheetToken({
    required this.staffUid,
    required this.initialQueueIds,
  });

  final String staffUid;
  final List<String> initialQueueIds;
}

final class _RemoveSheetToken extends _ActiveTeamSheet {
  const _RemoveSheetToken({
    required this.staffUid,
    required this.initialQueueIds,
  });

  final String staffUid;
  final List<String> initialQueueIds;
}

class _TeamScreenState extends ConsumerState<TeamScreen> {
  final _pendingSectionKey = GlobalKey();
  bool _busy = false;
  String? _busyText;
  _ActiveTeamSheet? _activeSheet;
  String? _statusText;
  bool _statusIsAlert = false;
  bool _showRefreshAction = false;

  @override
  void didUpdateWidget(TeamScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _busy = false;
      _busyText = null;
      _activeSheet = null;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    }
  }

  void _refreshTeam() {
    setState(() {
      _showRefreshAction = false;
      _statusText = null;
      _statusIsAlert = false;
    });
    ref.invalidate(organizationAndQueuesProvider(widget.orgId));
    ref.invalidate(organizationTeamProvider(widget.orgId));
  }

  void _scrollToPending() {
    final targetContext = _pendingSectionKey.currentContext;
    if (targetContext != null) {
      unawaited(
        Scrollable.ensureVisible(
          targetContext,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
        ),
      );
    }
  }

  void _closeActiveSheetWithStatus(String text) {
    final navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.mounted) {
      navigator.popUntil((route) => route.isFirst || route.settings is Page);
    }
    setState(() {
      _statusText = text;
      _statusIsAlert = true;
      _showRefreshAction = false;
    });
  }

  void _showMemberChanged() {
    final messages = AppLocalizations.of(context)!;
    ref.invalidate(organizationAndQueuesProvider(widget.orgId));
    ref.invalidate(organizationTeamProvider(widget.orgId));
    setState(() {
      _busy = false;
      _busyText = null;
      _statusText = messages.teamMemberChangedStatus;
      _statusIsAlert = true;
      _showRefreshAction = false;
    });
  }

  Future<void> _openRevokeSheet({
    required BuildContext context,
    required StaffInvite invite,
    required String queueNames,
    required int usedBefore,
  }) async {
    if (_activeSheet != null ||
        _busy ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final sheetToken = _RevokeSheetToken(invite.inviteId);
    setState(() => _activeSheet = sheetToken);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RevokeInviteSheet(
        queueNames: queueNames,
        expiresAt: invite.expiresAt,
        usedBefore: usedBefore,
      ),
    );
    if (mounted) {
      if (identical(_activeSheet, sheetToken)) {
        setState(() => _activeSheet = null);
      }
    } else if (identical(_activeSheet, sheetToken)) {
      _activeSheet = null;
    }
    if (confirmed == true && mounted) {
      final liveTeam = ref.read(organizationTeamProvider(widget.orgId)).value;
      if (liveTeam != null &&
          !liveTeam.pendingInvites.any((i) => i.inviteId == invite.inviteId)) {
        final messages = AppLocalizations.of(this.context)!;
        setState(() {
          _statusText = messages.teamChangedStatus;
          _statusIsAlert = true;
          _showRefreshAction = false;
        });
        return;
      }
      await _revokeInvite(invite.inviteId);
    }
  }

  Future<void> _revokeInvite(String inviteId) async {
    if (_busy || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;
    final messages = AppLocalizations.of(context)!;

    setState(() {
      _busy = true;
      _busyText = messages.teamRevokingStatus;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    });

    try {
      await repo.revokeStaffInvite(orgId: widget.orgId, inviteId: inviteId);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = messages.teamRevokedStatus;
        _statusIsAlert = false;
        _showRefreshAction = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (error is ApiFailure &&
          error.errorCode == 'invite_invalid_or_expired') {
        ref.invalidate(organizationTeamProvider(widget.orgId));
        setState(() {
          _busy = false;
          _busyText = null;
          _statusText = messages.teamChangedStatus;
          _statusIsAlert = true;
          _showRefreshAction = false;
        });
        return;
      }
      if (isUnconfirmed(error)) {
        setState(() {
          _busy = false;
          _busyText = null;
          _statusText = messages.teamRevokeUnconfirmedStatus;
          _statusIsAlert = true;
          _showRefreshAction = true;
        });
        return;
      }
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
        _showRefreshAction = true;
      });
    }
  }

  Future<void> _openAssignSheet({
    required BuildContext context,
    required StaffMember member,
    required List<QueueConfig> activeQueues,
  }) async {
    if (_activeSheet != null ||
        _busy ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final initialQueueIds = List<String>.unmodifiable(member.assignedQueueIds);
    final sheetToken = _AssignSheetToken(
      staffUid: member.uid,
      initialQueueIds: initialQueueIds,
    );
    setState(() => _activeSheet = sheetToken);
    final selected = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AssignQueuesSheet(
        orgId: widget.orgId,
        memberName: member.displayName,
        initialQueueIds: initialQueueIds,
        initialActiveQueues: activeQueues,
      ),
    );
    if (mounted) {
      if (identical(_activeSheet, sheetToken)) {
        setState(() => _activeSheet = null);
      }
    } else if (identical(_activeSheet, sheetToken)) {
      _activeSheet = null;
    }
    if (selected == null || !mounted) return;
    final liveTeam = ref.read(organizationTeamProvider(widget.orgId)).value;
    final liveMember = liveTeam?.staffMembers
        .where((m) => m.uid == member.uid)
        .firstOrNull;
    if (liveTeam != null &&
        (liveMember == null ||
            !sameQueueSelection(
              liveMember.assignedQueueIds,
              initialQueueIds,
            ))) {
      _showMemberChanged();
      return;
    }
    final currentQueues =
        ref
            .read(organizationAndQueuesProvider(widget.orgId))
            .value
            ?.queues
            .where((q) => !q.archived)
            .map((q) => q.queueId) ??
        activeQueues.map((q) => q.queueId);
    final check = validateStaffQueueAssignment(
      selectedQueueIds: selected,
      currentQueueIds: liveMember?.assignedQueueIds ?? initialQueueIds,
      availableQueueIds: currentQueues,
    );
    if (!check.canSave) return;
    await _assignQueues(
      member: member,
      assignedQueueIds: check.selectedQueueIds,
    );
  }

  Future<void> _assignQueues({
    required StaffMember member,
    required List<String> assignedQueueIds,
  }) async {
    if (_busy || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;
    final messages = AppLocalizations.of(context)!;

    setState(() {
      _busy = true;
      _busyText = messages.teamSavingStatus;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    });

    try {
      await repo.assignStaffQueues(
        orgId: widget.orgId,
        staffUid: member.uid,
        assignedQueueIds: assignedQueueIds,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = messages.teamAssignedStatus(member.displayName);
        _statusIsAlert = false;
        _showRefreshAction = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (error is ApiFailure &&
          (error.errorCode == 'not_found' ||
              (error.errorCode == 'invalid_input' &&
                  error.params['field'] == 'assignedQueueIds'))) {
        _showMemberChanged();
        return;
      }
      if (isUnconfirmed(error)) {
        setState(() {
          _busy = false;
          _busyText = null;
          _statusText = messages.teamAssignUnconfirmedStatus;
          _statusIsAlert = true;
          _showRefreshAction = true;
        });
        return;
      }
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
        _showRefreshAction = true;
      });
    }
  }

  Future<void> _openRemoveSheet({
    required BuildContext context,
    required StaffMember member,
    required String venueName,
    required String queueNames,
    required int usedBefore,
  }) async {
    if (_activeSheet != null ||
        _busy ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final initialQueueIds = List<String>.unmodifiable(member.assignedQueueIds);
    final sheetToken = _RemoveSheetToken(
      staffUid: member.uid,
      initialQueueIds: initialQueueIds,
    );
    setState(() => _activeSheet = sheetToken);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RemoveMemberSheet(
        orgId: widget.orgId,
        staffUid: member.uid,
        memberName: member.displayName,
        fallbackVenueName: venueName,
        fallbackQueueNames: queueNames,
        fallbackUsedBefore: usedBefore,
      ),
    );
    if (mounted) {
      if (identical(_activeSheet, sheetToken)) {
        setState(() => _activeSheet = null);
      }
    } else if (identical(_activeSheet, sheetToken)) {
      _activeSheet = null;
    }
    if (confirmed != true || !mounted) return;
    final liveTeam = ref.read(organizationTeamProvider(widget.orgId)).value;
    final liveMember = liveTeam?.staffMembers
        .where((m) => m.uid == member.uid)
        .firstOrNull;
    if (liveTeam != null &&
        (liveMember == null ||
            !sameQueueSelection(
              liveMember.assignedQueueIds,
              initialQueueIds,
            ))) {
      _showMemberChanged();
      return;
    }
    await _removeMember(member);
  }

  Future<void> _removeMember(StaffMember member) async {
    if (_busy || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;
    final messages = AppLocalizations.of(context)!;

    setState(() {
      _busy = true;
      _busyText = messages.teamSavingStatus;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    });

    try {
      await repo.removeStaffMember(orgId: widget.orgId, staffUid: member.uid);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = messages.teamRemovedStatus(member.displayName);
        _statusIsAlert = false;
        _showRefreshAction = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (error is ApiFailure && error.errorCode == 'not_found') {
        _showMemberChanged();
        return;
      }
      if (isUnconfirmed(error)) {
        setState(() {
          _busy = false;
          _busyText = null;
          _statusText = messages.teamRemoveUnconfirmedStatus;
          _statusIsAlert = true;
          _showRefreshAction = true;
        });
        return;
      }
      setState(() {
        _busy = false;
        _busyText = null;
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
        _showRefreshAction = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final teamAsync = ref.watch(organizationTeamProvider(widget.orgId));

    // Close an open sheet immediately if its target changed or disappeared
    // on another device.
    ref.listen<AsyncValue<OrganizationTeam>>(
      organizationTeamProvider(widget.orgId),
      (_, next) {
        final sheet = _activeSheet;
        if (sheet == null || !mounted) return;
        if (next case AsyncData(:final value)) {
          switch (sheet) {
            case _RevokeSheetToken(:final inviteId):
              final stillPending = value.pendingInvites.any(
                (i) => i.inviteId == inviteId,
              );
              if (!stillPending) {
                _closeActiveSheetWithStatus(messages.teamChangedStatus);
              }
            case _AssignSheetToken(:final staffUid, :final initialQueueIds) ||
                _RemoveSheetToken(:final staffUid, :final initialQueueIds):
              final liveMember = value.staffMembers
                  .where((m) => m.uid == staffUid)
                  .firstOrNull;
              if (liveMember == null ||
                  !sameQueueSelection(
                    liveMember.assignedQueueIds,
                    initialQueueIds,
                  )) {
                _closeActiveSheetWithStatus(messages.teamMemberChangedStatus);
              }
          }
        }
      },
    );

    final venueName = switch (orgAsync) {
      AsyncData(:final value) => BilingualName(
        arabic: value.organization.nameAr,
        english: value.organization.nameEn,
      ).resolveLocalized(messages),
      _ => null,
    };

    return Scaffold(
      key: const Key('admin_team_screen'),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const Key('admin_team_list'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TeamHeader(
                title: messages.navAdminTeam,
                venueName: venueName,
                onOpenSettings: widget.onOpenSettings,
              ),
              Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: _buildBody(
                  context: context,
                  messages: messages,
                  theme: theme,
                  format: format,
                  guard: guard,
                  orgAsync: orgAsync,
                  teamAsync: teamAsync,
                  venueName: venueName ?? '',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required AppLocalizations messages,
    required ThemeData theme,
    required PaperPassFormat format,
    required OfflineState guard,
    required AsyncValue<OrganizationAndQueues> orgAsync,
    required AsyncValue<OrganizationTeam> teamAsync,
    required String venueName,
  }) {
    if (orgAsync.hasError) {
      return TicketRetry(
        key: const Key('admin_team_error'),
        message: failureCopy(messages, orgAsync.error!),
        retry: _refreshTeam,
      );
    }
    if (teamAsync.hasError) {
      return TicketRetry(
        key: const Key('admin_team_error'),
        message: failureCopy(messages, teamAsync.error!),
        retry: _refreshTeam,
      );
    }
    final orgData = orgAsync.value;
    final team = teamAsync.value;
    if (orgData == null || team == null) {
      return TicketSkeleton(label: messages.teamLoading);
    }

    final activeQueues = orgData.queues.where((q) => !q.archived).toList();
    final used = usedStaffPlaces(
      staffCount: team.staffMembers.length,
      pendingInviteCount: team.pendingInvites.length,
    );
    final free = freeStaffPlaces(
      staffCount: team.staffMembers.length,
      pendingInviteCount: team.pendingInvites.length,
    );
    final isFull = used >= StaffRuleLimits.maxStaff;
    final isEmpty = team.staffMembers.isEmpty && team.pendingInvites.isEmpty;
    final canActOnRow = guard.canMutate && !_busy && _activeSheet == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (guard.isOffline)
          InfoNote(
            key: const Key('team_offline_note'),
            icon: Icons.cloud_off_outlined,
            text: messages.teamOfflineNote,
            warning: true,
          ),
        if (_statusText != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              InlineStatus(
                key: const Key('team_status'),
                text: _statusText!,
                isAlert: _statusIsAlert,
              ),
              if (_showRefreshAction)
                DawrSecondaryButton(
                  key: const Key('team_refresh_button'),
                  label: messages.teamRefreshAction,
                  onPressed: _refreshTeam,
                ),
            ],
          ),
        if (_busy && _busyText != null)
          InlineStatus(
            key: const Key('team_saving_status'),
            text: _busyText!,
            isAlert: false,
            isAnnounced: false,
          ),
        _CapacityCard(
          used: used,
          free: free,
          staffCount: team.staffMembers.length,
          pendingCount: team.pendingInvites.length,
          isFull: isFull,
        ),
        if (isFull)
          InfoNote(
            key: const Key('team_full_note'),
            icon: Icons.info_outline_rounded,
            warning: true,
            text: team.pendingInvites.isNotEmpty
                ? messages.teamFullWithPendingNote
                : messages.teamFullNoPendingNote,
            action: team.pendingInvites.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: PaperPassMetrics.sm),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DawrSecondaryButton(
                        key: const Key('team_review_pending'),
                        label: messages.teamReviewPendingAction,
                        onPressed: _scrollToPending,
                      ),
                    ),
                  )
                : null,
          ),
        DawrPrimaryButton(
          key: const Key('team_invite_button'),
          label: messages.teamInviteAction,
          onPressed: guard.canMutate && !isFull && !_busy
              ? () {
                  if (!ref.read(offlineGuardProvider).canMutate || isFull) {
                    return;
                  }
                  if (_statusText != null || _showRefreshAction) {
                    setState(() {
                      _statusText = null;
                      _statusIsAlert = false;
                      _showRefreshAction = false;
                    });
                  }
                  widget.onInviteStaff();
                }
              : null,
        ),
        if (isEmpty)
          DecoratedBox(
            key: const Key('team_empty_state'),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(PaperPassMetrics.lg),
              child: TicketMessageState(
                icon: Icons.group_outlined,
                title: messages.teamEmptyTitle,
                body: messages.teamEmptyBody,
                announce: false,
              ),
            ),
          )
        else ...[
          Semantics(
            header: true,
            child: Text(
              messages.teamActiveStaffHeading(
                format.count(team.staffMembers.length),
              ),
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (team.staffMembers.isEmpty)
            Text(
              messages.teamActiveStaffEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final member in team.staffMembers)
              Builder(
                builder: (context) {
                  final memberQueues = resolveActiveQueueNames(
                    member.assignedQueueIds,
                    activeQueues,
                    messages,
                  );
                  return _StaffMemberCard(
                    key: ValueKey('team_member_${member.uid}'),
                    member: member,
                    queueNames: memberQueues,
                    actionsEnabled: canActOnRow,
                    onEditQueues: () => _openAssignSheet(
                      context: context,
                      member: member,
                      activeQueues: activeQueues,
                    ),
                    onRemove: () => _openRemoveSheet(
                      context: context,
                      member: member,
                      venueName: venueName,
                      queueNames: memberQueues,
                      usedBefore: used,
                    ),
                  );
                },
              ),
          const SizedBox(height: PaperPassMetrics.xs),
          Semantics(
            key: _pendingSectionKey,
            header: true,
            child: Text(
              messages.teamPendingInvitesHeading(
                format.count(team.pendingInvites.length),
              ),
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (team.pendingInvites.isEmpty)
            Text(
              messages.teamPendingInvitesEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final invite in team.pendingInvites)
              Builder(
                builder: (context) {
                  final inviteQueues = resolveActiveQueueNames(
                    invite.assignedQueueIds,
                    activeQueues,
                    messages,
                  );
                  return _PendingInviteCard(
                    key: ValueKey('team_invite_${invite.inviteId}'),
                    invite: invite,
                    queueNames: inviteQueues,
                    revokeEnabled: canActOnRow,
                    onRevoke: () => _openRevokeSheet(
                      context: context,
                      invite: invite,
                      queueNames: inviteQueues,
                      usedBefore: used,
                    ),
                  );
                },
              ),
        ],
      ],
    );
  }
}

class _TeamHeader extends StatelessWidget {
  const _TeamHeader({
    required this.title,
    required this.venueName,
    required this.onOpenSettings,
  });

  final String title;
  final String? venueName;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.pageMargin,
        vertical: PaperPassMetrics.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: PaperPassMetrics.sm,
        runSpacing: PaperPassMetrics.xs,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: PaperPassMetrics.sm,
            children: [
              DawrLogo(size: 32, semanticLabel: messages.logoLabel),
              Flexible(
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
                        key: const Key('team_header_context'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_outlined, size: 20),
            label: Text(messages.settingsTitle),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface,
              minimumSize: const Size(
                PaperPassMetrics.minimumTarget,
                PaperPassMetrics.minimumTarget,
              ),
              textStyle: theme.textTheme.labelLarge,
            ),
          ),
        ],
      ),
    );
  }
}

class _CapacityCard extends StatelessWidget {
  const _CapacityCard({
    required this.used,
    required this.free,
    required this.staffCount,
    required this.pendingCount,
    required this.isFull,
  });

  final int used;
  final int free;
  final int staffCount;
  final int pendingCount;
  final bool isFull;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);

    return DecoratedBox(
      key: const Key('team_capacity_card'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: PaperPassMetrics.sm,
              runSpacing: PaperPassMetrics.xs,
              children: [
                Text(
                  messages.teamPlacesUsed(
                    format.count(used),
                    format.count(StaffRuleLimits.maxStaff),
                  ),
                  key: const Key('team_places_used'),
                  style: theme.textTheme.titleMedium,
                ),
                _StatusPill(
                  label: isFull
                      ? messages.teamPlacesFullBadge
                      : messages.teamPlacesFree(free, format.count(free)),
                  background: isFull ? colors.warning : colors.success,
                  foreground: isFull ? colors.onWarning : colors.onSuccess,
                ),
              ],
            ),
            Text(
              messages.teamPlacesBreakdown(
                staffCount,
                format.count(staffCount),
                pendingCount,
                format.count(pendingCount),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Text(
              messages.teamPlacesExplanation,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffMemberCard extends StatelessWidget {
  const _StaffMemberCard({
    required this.member,
    required this.queueNames,
    required this.actionsEnabled,
    required this.onEditQueues,
    required this.onRemove,
    super.key,
  });

  final StaffMember member;
  final String queueNames;
  final bool actionsEnabled;
  final VoidCallback onEditQueues;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;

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
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.xs,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Text(member.displayName, style: theme.textTheme.titleSmall),
                    _StatusPill(
                      label: messages.teamActiveBadge,
                      background: colors.success,
                      foreground: colors.onSuccess,
                    ),
                  ],
                ),
                Text(
                  queueNames.isEmpty
                      ? messages.teamNoAssignedQueues
                      : messages.teamMemberQueues(queueNames),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            DawrSecondaryButton(
              key: Key('team_assign_${member.uid}'),
              label: messages.teamEditQueuesAction,
              onPressed: actionsEnabled ? onEditQueues : null,
            ),
            DawrDestructiveButton(
              key: Key('team_remove_${member.uid}'),
              label: messages.teamRemoveAction,
              onPressed: actionsEnabled ? onRemove : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingInviteCard extends StatelessWidget {
  const _PendingInviteCard({
    required this.invite,
    required this.queueNames,
    required this.revokeEnabled,
    required this.onRevoke,
    super.key,
  });

  final StaffInvite invite;
  final String queueNames;
  final bool revokeEnabled;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);
    final title = queueNames.isEmpty
        ? messages.teamInviteRowTitleFallback
        : messages.teamInviteRowTitle(queueNames);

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
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.xs,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    _StatusPill(
                      label: messages.teamPendingBadge,
                      background: colors.warning,
                      foreground: colors.onWarning,
                    ),
                  ],
                ),
                Text(
                  messages.teamInviteExpires(
                    format.monthDayYear(
                      CairoTime.toWallClock(invite.expiresAt),
                    ),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  invite.email != null
                      ? messages.teamInviteEmailTag(
                          format.identifier(invite.email!),
                        )
                      : messages.teamInviteCodeOnlyTag,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            DawrDestructiveButton(
              key: Key('team_revoke_${invite.inviteId}'),
              label: messages.teamRevokeAction,
              onPressed: revokeEnabled ? onRevoke : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: const BorderRadius.all(
      Radius.circular(PaperPassMetrics.fullRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.sm,
        vertical: PaperPassMetrics.xs,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground),
      ),
    ),
  );
}

class _RevokeInviteSheet extends ConsumerWidget {
  const _RevokeInviteSheet({
    required this.queueNames,
    required this.expiresAt,
    required this.usedBefore,
  });

  final String queueNames;
  final DateTime expiresAt;
  final int usedBefore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);
    final usedAfter = usedBefore > 0 ? usedBefore - 1 : 0;
    final queuesLabel = queueNames.isEmpty
        ? messages.teamInviteRowTitleFallback
        : queueNames;

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('team_revoke_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.xs,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.teamRevokeConfirmTitle,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (guard.isOffline)
              InfoNote(
                key: const Key('team_revoke_sheet_offline'),
                icon: Icons.cloud_off_outlined,
                text: messages.teamOfflineNote,
                warning: true,
              ),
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
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Text(
                      messages.teamRevokeConfirmBody(
                        queuesLabel,
                        format.monthDayYear(CairoTime.toWallClock(expiresAt)),
                      ),
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      messages.teamRevokeSlotsChange(
                        format.count(usedBefore),
                        format.count(usedAfter),
                        format.count(StaffRuleLimits.maxStaff),
                      ),
                      style: theme.textTheme.labelLarge,
                    ),
                  ],
                ),
              ),
            ),
            DawrDestructiveButton(
              key: const Key('team_revoke_confirm'),
              label: messages.teamRevokeConfirmAction,
              onPressed: guard.canMutate
                  ? () => Navigator.of(context).pop(true)
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('team_revoke_cancel'),
              label: messages.teamRevokeKeepAction,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssignQueuesSheet extends ConsumerStatefulWidget {
  const _AssignQueuesSheet({
    required this.orgId,
    required this.memberName,
    required this.initialQueueIds,
    required this.initialActiveQueues,
  });

  final String orgId;
  final String memberName;
  final List<String> initialQueueIds;
  final List<QueueConfig> initialActiveQueues;

  @override
  ConsumerState<_AssignQueuesSheet> createState() => _AssignQueuesSheetState();
}

class _AssignQueuesSheetState extends ConsumerState<_AssignQueuesSheet> {
  late final Set<String> _selectedQueueIds = {
    for (final queue in widget.initialActiveQueues)
      if (widget.initialQueueIds.contains(queue.queueId)) queue.queueId,
  };
  bool _interacted = false;

  void _toggleQueue(String queueId) {
    setState(() {
      _interacted = true;
      if (!_selectedQueueIds.remove(queueId)) {
        _selectedQueueIds.add(queueId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final guard = ref.watch(offlineGuardProvider);
    final orgData = ref
        .watch(organizationAndQueuesProvider(widget.orgId))
        .value;
    final activeQueues = orgData == null
        ? widget.initialActiveQueues
        : orgData.queues.where((q) => !q.archived).toList();
    final activeQueueIds = activeQueues.map((q) => q.queueId).toList();
    final currentQueueNames = resolveActiveQueueNames(
      widget.initialQueueIds,
      activeQueues,
      messages,
    );
    final validation = validateStaffQueueAssignment(
      selectedQueueIds: _selectedQueueIds,
      currentQueueIds: widget.initialQueueIds,
      availableQueueIds: activeQueueIds,
    );
    final errorText = switch (validation.error) {
      NoQueuesSelectedError() => messages.teamAssignErrorNoQueues,
      TooManyQueuesSelectedError() => messages.inviteStaffErrorTooManyQueues,
      _ => null,
    };

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('team_assign_sheet'),
        padding: EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.xs,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.xs,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    messages.teamAssignTitle,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Text(
                  currentQueueNames.isEmpty
                      ? messages.teamAssignNoCurrentQueues(widget.memberName)
                      : messages.teamAssignCurrentQueues(
                          widget.memberName,
                          currentQueueNames,
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (guard.isOffline)
              InfoNote(
                key: const Key('team_assign_sheet_offline'),
                icon: Icons.cloud_off_outlined,
                text: messages.teamOfflineNote,
                warning: true,
              ),
            if (activeQueues.isEmpty)
              InfoNote(
                key: const Key('team_assign_no_queues'),
                icon: Icons.info_outline_rounded,
                text: messages.teamAssignNoActiveQueues,
                warning: true,
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.sm,
                children: [
                  for (final queue in activeQueues)
                    _AssignQueueOptionTile(
                      key: Key('team_assign_queue_${queue.queueId}'),
                      queue: queue,
                      isCurrentlyAssigned: widget.initialQueueIds.contains(
                        queue.queueId,
                      ),
                      selected: _selectedQueueIds.contains(queue.queueId),
                      enabled: guard.canMutate,
                      onChanged: () => _toggleQueue(queue.queueId),
                    ),
                ],
              ),
            if (errorText != null && activeQueues.isNotEmpty)
              InlineStatus(
                key: const Key('team_assign_error'),
                text: errorText,
                isAlert: true,
                isAnnounced: _interacted,
              ),
            DawrPrimaryButton(
              key: const Key('team_assign_save'),
              label: messages.teamAssignSaveAction,
              onPressed: guard.canMutate && validation.canSave
                  ? () {
                      if (!ref.read(offlineGuardProvider).canMutate ||
                          !validation.canSave) {
                        return;
                      }
                      Navigator.of(context).pop(validation.selectedQueueIds);
                    }
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('team_assign_cancel'),
              label: messages.teamAssignCancelAction,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssignQueueOptionTile extends StatefulWidget {
  const _AssignQueueOptionTile({
    required this.queue,
    required this.isCurrentlyAssigned,
    required this.selected,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final QueueConfig queue;
  final bool isCurrentlyAssigned;
  final bool selected;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  State<_AssignQueueOptionTile> createState() => _AssignQueueOptionTileState();
}

class _AssignQueueOptionTileState extends State<_AssignQueueOptionTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final diff = staffQueueDiffFor(
      isCurrentlyAssigned: widget.isCurrentlyAssigned,
      isSelected: widget.selected,
    );
    final queueName = BilingualName(
      arabic: widget.queue.nameAr,
      english: widget.queue.nameEn,
    ).resolveLocalized(messages);
    final pill = switch (diff) {
      StaffQueueDiff.current => (
        label: messages.teamAssignTagCurrent,
        background: scheme.surface,
        foreground: scheme.onSurfaceVariant,
      ),
      StaffQueueDiff.added => (
        label: messages.teamAssignTagAdded,
        background: colors.success,
        foreground: colors.onSuccess,
      ),
      StaffQueueDiff.removed => (
        label: messages.teamAssignTagRemoved,
        background: colors.warning,
        foreground: colors.onWarning,
      ),
      StaffQueueDiff.available => null,
    };

    final tile = Material(
      color: widget.selected ? scheme.surfaceContainer : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        side: BorderSide(
          color: widget.selected ? scheme.primary : scheme.outline,
          width: widget.selected ? 2 : 1,
        ),
      ),
      child: CheckboxListTile(
        value: widget.selected,
        onChanged: widget.enabled ? (_) => widget.onChanged() : null,
        onFocusChange: (focused) => setState(() => _focused = focused),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.sm,
          vertical: PaperPassMetrics.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        ),
        title: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: PaperPassMetrics.sm,
          runSpacing: PaperPassMetrics.xs,
          children: [
            Text(queueName, style: theme.textTheme.labelLarge),
            if (pill != null)
              _StatusPill(
                label: pill.label,
                background: pill.background,
                foreground: pill.foreground,
              ),
          ],
        ),
      ),
    );
    return PaperPassTheme.focusRing(scheme.surface, tile, focused: _focused);
  }
}

class _RemoveMemberSheet extends ConsumerWidget {
  const _RemoveMemberSheet({
    required this.orgId,
    required this.staffUid,
    required this.memberName,
    required this.fallbackVenueName,
    required this.fallbackQueueNames,
    required this.fallbackUsedBefore,
  });

  final String orgId;
  final String staffUid;
  final String memberName;
  final String fallbackVenueName;
  final String fallbackQueueNames;
  final int fallbackUsedBefore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);
    final orgData = ref.watch(organizationAndQueuesProvider(orgId)).value;
    final team = ref.watch(organizationTeamProvider(orgId)).value;
    final liveMember = team?.staffMembers
        .where((m) => m.uid == staffUid)
        .firstOrNull;
    final venueName = orgData == null
        ? fallbackVenueName
        : BilingualName(
            arabic: orgData.organization.nameAr,
            english: orgData.organization.nameEn,
          ).resolveLocalized(messages);
    final queueNames = orgData == null || liveMember == null
        ? fallbackQueueNames
        : resolveActiveQueueNames(
            liveMember.assignedQueueIds,
            orgData.queues.where((q) => !q.archived).toList(),
            messages,
          );
    final usedBefore = team == null
        ? fallbackUsedBefore
        : usedStaffPlaces(
            staffCount: team.staffMembers.length,
            pendingInviteCount: team.pendingInvites.length,
          );
    final usedAfter = usedBefore > 0 ? usedBefore - 1 : 0;

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('team_remove_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.xs,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.teamRemoveConfirmTitle(memberName),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (guard.isOffline)
              InfoNote(
                key: const Key('team_remove_sheet_offline'),
                icon: Icons.cloud_off_outlined,
                text: messages.teamOfflineNote,
                warning: true,
              ),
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
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Text(
                      messages.teamRemoveConfirmBody(memberName, venueName),
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (queueNames.isNotEmpty)
                      Text(
                        messages.teamRemoveQueuesLine(queueNames),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      messages.teamRevokeSlotsChange(
                        format.count(usedBefore),
                        format.count(usedAfter),
                        format.count(StaffRuleLimits.maxStaff),
                      ),
                      style: theme.textTheme.labelLarge,
                    ),
                  ],
                ),
              ),
            ),
            DawrDestructiveButton(
              key: const Key('team_remove_confirm'),
              label: messages.teamRemoveConfirmAction,
              onPressed: guard.canMutate
                  ? () {
                      if (!ref.read(offlineGuardProvider).canMutate) return;
                      Navigator.of(context).pop(true);
                    }
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('team_remove_cancel'),
              label: messages.teamRemoveKeepAction,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
