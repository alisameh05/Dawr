import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/domain/staff_invite_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Team tab: displays Staff capacity ("N of 10 used"), active members,
/// pending invites with confirmed revocation, and the entry to Invite Staff
/// (R-04, API-08, API-26).
///
/// Reassigning Queues and removing members live in a separate ticket (#128).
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

class _TeamScreenState extends ConsumerState<TeamScreen> {
  final _pendingSectionKey = GlobalKey();
  bool _revoking = false;
  bool _revokeSheetOpen = false;
  String? _revokeSheetInviteId;
  String? _statusText;
  bool _statusIsAlert = false;
  bool _showRefreshAction = false;

  @override
  void didUpdateWidget(TeamScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _revoking = false;
      _revokeSheetOpen = false;
      _revokeSheetInviteId = null;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    }
  }

  void _refreshTeam() {
    setState(() {
      _showRefreshAction = false;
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

  String _resolveQueueNames(
    List<String> queueIds,
    List<QueueConfig> activeQueues,
    AppLocalizations messages,
  ) {
    final names = <String>[
      for (final id in queueIds)
        if (activeQueues
                .where((q) => q.queueId == id && !q.archived)
                .firstOrNull
            case final queue?)
          BilingualName(
            arabic: queue.nameAr,
            english: queue.nameEn,
          ).resolveLocalized(messages),
    ];
    return names.join(messages.localeName == 'ar' ? '، ' : ', ');
  }

  Future<void> _openRevokeSheet({
    required BuildContext context,
    required StaffInvite invite,
    required String queueNames,
    required int usedBefore,
  }) async {
    if (_revokeSheetOpen ||
        _revoking ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    setState(() {
      _revokeSheetOpen = true;
      _revokeSheetInviteId = invite.inviteId;
    });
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
      setState(() {
        _revokeSheetOpen = false;
        _revokeSheetInviteId = null;
      });
    } else {
      _revokeSheetOpen = false;
      _revokeSheetInviteId = null;
    }
    if (confirmed == true && mounted) {
      final liveTeam = switch (ref.read(
        organizationTeamProvider(widget.orgId),
      )) {
        AsyncData(:final value) => value,
        _ => null,
      };
      final stillPending =
          liveTeam?.pendingInvites.any((i) => i.inviteId == invite.inviteId) ??
          false;
      if (!stillPending) {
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
    if (_revoking || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;
    final messages = AppLocalizations.of(context)!;

    setState(() {
      _revoking = true;
      _statusText = null;
      _statusIsAlert = false;
      _showRefreshAction = false;
    });

    try {
      await repo.revokeStaffInvite(orgId: widget.orgId, inviteId: inviteId);
      if (!mounted) return;
      setState(() {
        _revoking = false;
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
          _revoking = false;
          _statusText = messages.teamChangedStatus;
          _statusIsAlert = true;
          _showRefreshAction = false;
        });
        return;
      }
      if (isUnconfirmed(error)) {
        setState(() {
          _revoking = false;
          _statusText = messages.teamRevokeUnconfirmedStatus;
          _statusIsAlert = true;
          _showRefreshAction = true;
        });
        return;
      }
      setState(() {
        _revoking = false;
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

    // Close the revoke confirmation sheet immediately if the target invite
    // disappeared (redeemed, expired, or revoked on another device).
    ref.listen<AsyncValue<OrganizationTeam>>(
      organizationTeamProvider(widget.orgId),
      (_, next) {
        if (!_revokeSheetOpen || _revokeSheetInviteId == null) return;
        if (next case AsyncData(:final value)) {
          final stillPending = value.pendingInvites.any(
            (i) => i.inviteId == _revokeSheetInviteId,
          );
          if (!stillPending && mounted) {
            final navigator = Navigator.maybeOf(context);
            if (navigator != null && navigator.mounted) {
              navigator.popUntil(
                (route) => route.isFirst || route.settings is Page,
              );
            }
            setState(() {
              _statusText = messages.teamChangedStatus;
              _statusIsAlert = true;
              _showRefreshAction = false;
            });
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
        if (_revoking)
          InlineStatus(
            text: messages.teamRevokingStatus,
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
          onPressed: guard.canMutate && !isFull && !_revoking
              ? () {
                  if (!ref.read(offlineGuardProvider).canMutate || isFull) {
                    return;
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
              _StaffMemberCard(
                key: ValueKey('team_member_${member.uid}'),
                member: member,
                queueNames: _resolveQueueNames(
                  member.assignedQueueIds,
                  activeQueues,
                  messages,
                ),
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
              _PendingInviteCard(
                key: ValueKey('team_invite_${invite.inviteId}'),
                invite: invite,
                queueNames: _resolveQueueNames(
                  invite.assignedQueueIds,
                  activeQueues,
                  messages,
                ),
                revokeEnabled:
                    guard.canMutate && !_revoking && !_revokeSheetOpen,
                onRevoke: () => _openRevokeSheet(
                  context: context,
                  invite: invite,
                  queueNames: _resolveQueueNames(
                    invite.assignedQueueIds,
                    activeQueues,
                    messages,
                  ),
                  usedBefore: used,
                ),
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
                Material(
                  color: isFull ? colors.warning : colors.success,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(PaperPassMetrics.fullRadius),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PaperPassMetrics.sm,
                      vertical: PaperPassMetrics.xs,
                    ),
                    child: Text(
                      isFull
                          ? messages.teamPlacesFullBadge
                          : messages.teamPlacesFree(format.count(free)),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: isFull ? colors.onWarning : colors.onSuccess,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              messages.teamPlacesBreakdown(
                format.count(staffCount),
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
    super.key,
  });

  final StaffMember member;
  final String queueNames;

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
                Material(
                  color: colors.success,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(PaperPassMetrics.fullRadius),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PaperPassMetrics.sm,
                      vertical: PaperPassMetrics.xs,
                    ),
                    child: Text(
                      messages.teamActiveBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSuccess,
                      ),
                    ),
                  ),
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
                    Material(
                      color: colors.warning,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(PaperPassMetrics.fullRadius),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PaperPassMetrics.sm,
                          vertical: PaperPassMetrics.xs,
                        ),
                        child: Text(
                          messages.teamPendingBadge,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onWarning,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  messages.teamInviteExpires(
                    format.monthDayYear(invite.expiresAt),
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
                        format.monthDayYear(expiresAt),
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
