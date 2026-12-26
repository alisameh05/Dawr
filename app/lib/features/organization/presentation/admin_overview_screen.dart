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
    required this.onOpenQueueDesk,
    required this.onAddQueue,
    required this.onManageQueues,
    required this.queueRowBuilder,
    super.key,
  });

  final String orgId;
  final VoidCallback onOpenSettings;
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
              _OverviewHeader(title: venueName, onOpenSettings: onOpenSettings),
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
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isOffline) ...[
                          InfoNote(
                            key: const Key('admin_overview_offline_note'),
                            icon: Icons.cloud_off_outlined,
                            text: messages.adminOverviewOfflineNote,
                          ),
                          const SizedBox(height: PaperPassMetrics.md),
                        ],
                        Wrap(
                          spacing: PaperPassMetrics.sm,
                          runSpacing: PaperPassMetrics.sm,
                          children: [
                            DawrPrimaryButton(
                              key: const Key('admin_overview_add_queue'),
                              label: messages.adminAddQueueAction,
                              onPressed: guard.canMutate && !atLimit
                                  ? () {
                                      if (!ref
                                          .read(offlineGuardProvider)
                                          .canMutate) {
                                        return;
                                      }
                                      ref
                                          .read(
                                            queueDirectoryNoticeProvider
                                                .notifier,
                                          )
                                          .clear();
                                      onAddQueue();
                                    }
                                  : null,
                            ),
                            DawrSecondaryButton(
                              key: const Key('admin_overview_manage_queues'),
                              label: messages.adminManageQueuesAction,
                              onPressed: () {
                                ref
                                    .read(queueDirectoryNoticeProvider.notifier)
                                    .clear();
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
                        if (activeQueues.isEmpty)
                          const _EmptyVenueCard()
                        else
                          for (final (index, queue)
                              in activeQueues.indexed) ...[
                            if (index > 0)
                              const SizedBox(height: PaperPassMetrics.sm),
                            queueRowBuilder(
                              context,
                              queue,
                              () => onOpenQueueDesk(queue.queueId),
                            ),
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
  const _OverviewHeader({required this.title, required this.onOpenSettings});

  final String title;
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
    );
  }
}

class _EmptyVenueCard extends StatelessWidget {
  const _EmptyVenueCard();

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const Key('admin_overview_empty'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Center(
              child: IconBadge(
                Icons.queue_outlined,
                fill: scheme.surface,
                foreground: scheme.onSurfaceVariant,
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                messages.adminNoQueuesTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              messages.adminNoQueuesBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
