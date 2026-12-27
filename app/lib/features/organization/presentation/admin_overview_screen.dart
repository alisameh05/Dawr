import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/domain/queue_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Maximum number of non-archived Queue projection streams opened on Overview
/// (R-05 caps active Queues at 5 per Organization).
const int maxOverviewQueues = QueueRuleLimits.maxActiveQueues;

/// Admin Overview tab: shows the venue header and every non-archived Queue
/// with live status and waiting count provided by [queueRowBuilder].
class AdminOverviewScreen extends ConsumerWidget {
  const AdminOverviewScreen({
    required this.orgId,
    required this.onOpenSettings,
    required this.onEditVenue,
    required this.onOpenQueueDesk,
    required this.onAddQueue,
    required this.onManageQueues,
    required this.queueRowBuilder,
    super.key,
  });

  final String orgId;
  final VoidCallback onOpenSettings;
  final VoidCallback onEditVenue;
  final void Function(String queueId) onOpenQueueDesk;
  final VoidCallback onAddQueue;
  final VoidCallback onManageQueues;
  final Widget Function(
    BuildContext context,
    QueueConfig queue,
    VoidCallback onTap,
  )
  queueRowBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final orgAsync = ref.watch(organizationAndQueuesProvider(orgId));
    final guard = ref.watch(offlineGuardProvider);
    final isOffline = guard.isOffline;
    final venueUpdated = ref.watch(organizationUpdatedNoticeProvider);

    void clearNotices() {
      ref.read(organizationUpdatedNoticeProvider.notifier).clear();
      ref.read(queueDirectoryNoticeProvider.notifier).clear();
    }

    void openEditVenue() {
      ref.read(organizationUpdatedNoticeProvider.notifier).clear();
      onEditVenue();
    }

    final venueName = switch (orgAsync) {
      AsyncData(:final value) => BilingualName(
        arabic: value.organization.nameAr,
        english: value.organization.nameEn,
      ).resolveLocalized(messages),
      _ => messages.navAdminOverview,
    };

    return Scaffold(
      key: const Key('admin_overview_screen'),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const Key('admin_overview_list'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OverviewHeader(
                title: venueName,
                onOpenSettings: onOpenSettings,
                onEditVenue: orgAsync.hasValue ? openEditVenue : null,
              ),
              Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: orgAsync.when(
                  loading: () =>
                      TicketSkeleton(label: messages.adminOverviewLoading),
                  error: (error, _) => TicketRetry(
                    key: const Key('admin_overview_error'),
                    message: failureCopy(messages, error),
                    retry: () =>
                        ref.invalidate(organizationAndQueuesProvider(orgId)),
                  ),
                  data: (data) {
                    final activeQueues = data.queues
                        .where((queue) => !queue.archived)
                        .take(maxOverviewQueues)
                        .toList();
                    final atLimit = activeQueues.length >= maxOverviewQueues;
                    void startAddQueue() {
                      if (!ref.read(offlineGuardProvider).canMutate) {
                        return;
                      }
                      clearNotices();
                      onAddQueue();
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (venueUpdated) ...[
                          InlineStatus(
                            key: const Key('admin_overview_venue_updated'),
                            text: messages.editOrgSavedNotice,
                            isAlert: false,
                          ),
                          const SizedBox(height: PaperPassMetrics.md),
                        ],
                        if (isOffline) ...[
                          InfoNote(
                            key: const Key('admin_overview_offline_note'),
                            icon: Icons.cloud_off_outlined,
                            text: messages.adminOverviewOfflineNote,
                          ),
                          const SizedBox(height: PaperPassMetrics.md),
                        ],
                        if (activeQueues.isEmpty)
                          _FirstQueueSetupCard(
                            venueName: venueName,
                            canMutate: guard.canMutate,
                            onCreateFirstQueue: startAddQueue,
                          )
                        else ...[
                          Wrap(
                            spacing: PaperPassMetrics.sm,
                            runSpacing: PaperPassMetrics.sm,
                            children: [
                              DawrPrimaryButton(
                                key: const Key('admin_overview_add_queue'),
                                label: messages.adminAddQueueAction,
                                onPressed: guard.canMutate && !atLimit
                                    ? startAddQueue
                                    : null,
                              ),
                              DawrSecondaryButton(
                                key: const Key('admin_overview_manage_queues'),
                                label: messages.adminManageQueuesAction,
                                onPressed: () {
                                  clearNotices();
                                  onManageQueues();
                                },
                              ),
                            ],
                          ),
                          if (atLimit) ...[
                            const SizedBox(height: PaperPassMetrics.sm),
                            InfoNote(
                              key: const Key('admin_overview_full_note'),
                              icon: Icons.info_outline_rounded,
                              text: messages.queueDirectoryLimitBody,
                              warning: true,
                            ),
                          ],
                          const SizedBox(height: PaperPassMetrics.md),
                          Semantics(
                            header: true,
                            child: Text(
                              messages.adminQueuesHeading,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(height: PaperPassMetrics.sm),
                          for (final (index, queue)
                              in activeQueues.indexed) ...[
                            if (index > 0)
                              const SizedBox(height: PaperPassMetrics.sm),
                            queueRowBuilder(context, queue, () {
                              ref
                                  .read(
                                    organizationUpdatedNoticeProvider.notifier,
                                  )
                                  .clear();
                              onOpenQueueDesk(queue.queueId);
                            }),
                          ],
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewHeader extends StatelessWidget {
  const _OverviewHeader({
    required this.title,
    required this.onOpenSettings,
    required this.onEditVenue,
  });

  final String title;
  final VoidCallback onOpenSettings;
  final VoidCallback? onEditVenue;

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
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.xs,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PaperPassMetrics.sm,
            children: [
              DawrLogo(size: 32, semanticLabel: messages.logoLabel),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: PaperPassMetrics.xs),
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      key: const Key('admin_overview_venue_name'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: PaperPassMetrics.sm,
            runSpacing: PaperPassMetrics.xs,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: PaperPassMetrics.sm,
                  vertical: PaperPassMetrics.xs,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(PaperPassMetrics.fullRadius),
                  ),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Text(
                  messages.adminRoleBadge,
                  style: theme.textTheme.labelSmall,
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: PaperPassMetrics.xs,
                runSpacing: PaperPassMetrics.xs,
                children: [
                  if (onEditVenue != null)
                    TextButton.icon(
                      key: const Key('admin_overview_edit_venue'),
                      onPressed: onEditVenue,
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      label: Text(messages.adminEditVenueAction),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurface,
                        minimumSize: const Size(
                          PaperPassMetrics.minimumTarget,
                          PaperPassMetrics.minimumTarget,
                        ),
                        textStyle: theme.textTheme.labelLarge,
                      ),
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
            ],
          ),
        ],
      ),
    );
  }
}

class _FirstQueueSetupCard extends StatelessWidget {
  const _FirstQueueSetupCard({
    required this.venueName,
    required this.canMutate,
    required this.onCreateFirstQueue,
  });

  final String venueName;
  final bool canMutate;
  final VoidCallback onCreateFirstQueue;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);
    return Column(
      key: const Key('admin_overview_empty'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: [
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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: PaperPassMetrics.xs,
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 16,
                      color: colors.onSuccess,
                    ),
                    Flexible(
                      child: Text(
                        messages.setupAdminBadge,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSuccess,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                messages.setupVenueHeading(venueName),
                style: theme.textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        DecoratedBox(
          key: const Key('setup_checklist'),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SetupDoneStep(
                key: const Key('setup_step_venue'),
                label: messages.setupStepCreateVenue,
                doneLabel: messages.setupStepDoneLabel,
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              Padding(
                key: const Key('setup_step_first_queue'),
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: PaperPassMetrics.sm,
                      children: [
                        ExcludeSemantics(
                          child: _StepNumberBadge(
                            numberText: format.count(2),
                            active: true,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: PaperPassMetrics.xs,
                            children: [
                              Text(
                                messages.setupStepFirstQueueTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                messages.setupStepFirstQueueBody,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    DawrPrimaryButton(
                      key: const Key('admin_overview_add_queue'),
                      label: messages.setupStepFirstQueueAction,
                      onPressed: canMutate ? onCreateFirstQueue : null,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              _SetupUpcomingStep(
                key: const Key('setup_step_codes'),
                numberText: format.count(3),
                label: messages.setupStepCodes,
                upcomingLabel: messages.setupStepUpcomingLabel,
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              _SetupUpcomingStep(
                key: const Key('setup_step_poster'),
                numberText: format.count(4),
                label: messages.setupStepPoster,
                upcomingLabel: messages.setupStepUpcomingLabel,
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              _SetupUpcomingStep(
                key: const Key('setup_step_staff'),
                numberText: format.count(5),
                label: messages.setupStepInviteStaff,
                upcomingLabel: messages.setupStepUpcomingLabel,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SetupDoneStep extends StatelessWidget {
  const _SetupDoneStep({
    required this.label,
    required this.doneLabel,
    super.key,
  });

  final String label;
  final String doneLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    return Semantics(
      label: '$label, $doneLabel',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Row(
          spacing: PaperPassMetrics.sm,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colors.success,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_rounded,
                size: 16,
                color: colors.onSuccess,
              ),
            ),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SetupUpcomingStep extends StatelessWidget {
  const _SetupUpcomingStep({
    required this.numberText,
    required this.label,
    required this.upcomingLabel,
    super.key,
  });

  final String numberText;
  final String label;
  final String upcomingLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: '$numberText, $label, $upcomingLabel',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Row(
          spacing: PaperPassMetrics.sm,
          children: [
            _StepNumberBadge(numberText: numberText, active: false),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepNumberBadge extends StatelessWidget {
  const _StepNumberBadge({required this.numberText, required this.active});

  final String numberText;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: active ? scheme.primary : scheme.surfaceContainer,
      shape: CircleBorder(
        side: active
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant),
      ),
      child: SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: Text(
            numberText,
            style: theme.textTheme.labelSmall?.copyWith(
              color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
