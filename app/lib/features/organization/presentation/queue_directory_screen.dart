import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/domain/queue_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin Queue directory showing active Queues with "N of 5 active", creation
/// entry point (disabled at cap or offline with reason), tap-to-edit rules,
/// archive suggestions when at the limit, and a separate read-only section
/// listing archived Queues via `organizationAllQueuesProvider`
/// (`includeArchived: true`).
class QueueDirectoryScreen extends ConsumerWidget {
  const QueueDirectoryScreen({
    required this.orgId,
    required this.onBack,
    required this.onAddQueue,
    required this.onEditQueue,
    this.onOpenCodes,
    this.onReviewArchive,
    this.onOpenArchived,
    this.liveStatuses = const {},
    required this.queueStatusBuilder,
    super.key,
  });

  final String orgId;
  final VoidCallback onBack;
  final VoidCallback onAddQueue;
  final void Function(String queueId) onEditQueue;
  final void Function(String queueId)? onOpenCodes;
  final void Function(String queueId)? onReviewArchive;
  final void Function(String queueId)? onOpenArchived;

  /// Optional live Queue statuses from API-24 projections (keeps AD-11
  /// acyclic); falls back to each [QueueConfig.status] when absent.
  final Map<String, QueueStatus> liveStatuses;

  /// Builds the live status and waiting-count line for [queue] using the
  /// feature-composed API-24 projection stream (keeps AD-11 acyclic).
  final Widget Function(BuildContext context, QueueConfig queue)
  queueStatusBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final orgAsync = ref.watch(organizationAndQueuesProvider(orgId));
    final guard = ref.watch(offlineGuardProvider);
    final notice = ref.watch(queueDirectoryNoticeProvider);

    final venueName = switch (orgAsync) {
      AsyncData(:final value) => BilingualName(
        arabic: value.organization.nameAr,
        english: value.organization.nameEn,
      ).resolveLocalized(messages),
      _ => null,
    };

    void handleAddQueue() {
      if (!ref.read(offlineGuardProvider).canMutate) return;
      final currentQueues = switch (ref.read(
        organizationAndQueuesProvider(orgId),
      )) {
        AsyncData(:final value) =>
          value.queues.where((queue) => !queue.archived).length,
        _ => QueueRuleLimits.maxActiveQueues,
      };
      if (currentQueues >= QueueRuleLimits.maxActiveQueues) return;
      ref.read(queueDirectoryNoticeProvider.notifier).clear();
      onAddQueue();
    }

    return Scaffold(
      key: const Key('queue_directory_screen'),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DirectoryHeader(venueName: venueName, onBack: onBack),
            Expanded(
              child: SingleChildScrollView(
                key: const Key('queue_directory_list'),
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: orgAsync.when(
                  loading: () =>
                      TicketSkeleton(label: messages.queueDirectoryLoading),
                  error: (error, _) => TicketRetry(
                    key: const Key('queue_directory_error'),
                    message: failureCopy(messages, error),
                    retry: () =>
                        ref.invalidate(organizationAndQueuesProvider(orgId)),
                  ),
                  data: (data) {
                    final activeQueues = data.queues
                        .where((queue) => !queue.archived)
                        .toList();
                    final atLimit =
                        activeQueues.length >= QueueRuleLimits.maxActiveQueues;
                    final canAdd = guard.canMutate && !atLimit;
                    final limitLabel = messages.queueDirectoryActiveCount(
                      format.count(activeQueues.length),
                      format.count(QueueRuleLimits.maxActiveQueues),
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: PaperPassMetrics.md,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: PaperPassMetrics.sm,
                          runSpacing: PaperPassMetrics.xs,
                          children: [
                            Container(
                              key: const Key('queue_directory_count'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: PaperPassMetrics.md,
                                vertical: PaperPassMetrics.xs,
                              ),
                              decoration: BoxDecoration(
                                color: atLimit
                                    ? theme
                                          .extension<PaperPassColors>()!
                                          .warning
                                    : scheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(
                                  PaperPassMetrics.fullRadius,
                                ),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              child: Text(
                                limitLabel,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: atLimit
                                      ? theme
                                            .extension<PaperPassColors>()!
                                            .onWarning
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: PaperPassMetrics.sm,
                                vertical: PaperPassMetrics.xs,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(
                                  PaperPassMetrics.fullRadius,
                                ),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              child: Text(
                                messages.adminRoleBadge,
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                          ],
                        ),
                        if (guard.isOffline)
                          InfoNote(
                            key: const Key('queue_directory_offline_note'),
                            icon: Icons.cloud_off_outlined,
                            text: messages.adminAddQueueOfflineReason,
                            warning: true,
                          ),
                        if (notice != null)
                          _DirectoryNoticeBanner(
                            notice: notice,
                            onRefresh: () {
                              ref
                                  .read(queueDirectoryNoticeProvider.notifier)
                                  .clear();
                              ref.invalidate(
                                organizationAndQueuesProvider(orgId),
                              );
                            },
                          ),
                        if (activeQueues.isEmpty)
                          _EmptyDirectoryCard(
                            canAdd: canAdd,
                            onCreate: handleAddQueue,
                          )
                        else ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: PaperPassMetrics.sm,
                            children: [
                              DawrPrimaryButton(
                                key: const Key('queue_directory_add'),
                                label: messages.adminAddQueueAction,
                                onPressed: canAdd ? handleAddQueue : null,
                              ),
                              if (atLimit)
                                _LimitArchiveCard(
                                  closedQueues: [
                                    for (final queue in activeQueues)
                                      if ((liveStatuses[queue.queueId] ??
                                              queue.status) ==
                                          QueueStatus.closed)
                                        queue,
                                  ],
                                  onReviewArchive: onReviewArchive == null
                                      ? null
                                      : (queueId) {
                                          ref
                                              .read(
                                                queueDirectoryNoticeProvider
                                                    .notifier,
                                              )
                                              .clear();
                                          onReviewArchive!(queueId);
                                        },
                                )
                              else if (!guard.canMutate && !guard.isOffline)
                                InfoNote(
                                  icon: Icons.info_outline_rounded,
                                  text: messages.adminAddQueueOfflineReason,
                                ),
                            ],
                          ),
                          for (final queue in activeQueues)
                            _QueueDirectoryRow(
                              queue: queue,
                              statusLine: queueStatusBuilder(context, queue),
                              onTap: () {
                                ref
                                    .read(queueDirectoryNoticeProvider.notifier)
                                    .clear();
                                onEditQueue(queue.queueId);
                              },
                              onOpenCodes: onOpenCodes == null
                                  ? null
                                  : () {
                                      ref
                                          .read(
                                            queueDirectoryNoticeProvider
                                                .notifier,
                                          )
                                          .clear();
                                      ref
                                          .read(
                                            queueCodesCreatedNoticeProvider
                                                .notifier,
                                          )
                                          .clear();
                                      onOpenCodes!(queue.queueId);
                                    },
                            ),
                        ],
                        _ArchivedQueuesSection(
                          orgId: orgId,
                          onOpenArchived: onOpenArchived == null
                              ? null
                              : (queueId) {
                                  ref
                                      .read(
                                        queueDirectoryNoticeProvider.notifier,
                                      )
                                      .clear();
                                  onOpenArchived!(queueId);
                                },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectoryHeader extends StatelessWidget {
  const _DirectoryHeader({required this.venueName, required this.onBack});

  final String? venueName;
  final VoidCallback onBack;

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
          BackButton(key: const Key('queue_directory_back'), onPressed: onBack),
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
                    child: Text(
                      messages.queueDirectoryTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (venueName != null)
                    Text(
                      venueName!,
                      key: const Key('queue_directory_venue_name'),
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

class _DirectoryNoticeBanner extends StatelessWidget {
  const _DirectoryNoticeBanner({required this.notice, required this.onRefresh});

  final QueueDirectoryNotice notice;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;

    return switch (notice) {
      QueueDirectoryCreated(:final queueName) => InlineStatus(
        key: const Key('queue_directory_created_banner'),
        text: messages.queueDirectoryCreatedBanner(queueName),
        isAlert: false,
      ),
      QueueDirectorySaved(:final queueName) => InlineStatus(
        key: const Key('queue_directory_saved_banner'),
        text: messages.queueDirectorySavedBanner(queueName),
        isAlert: false,
      ),
      QueueDirectoryArchived(:final queueName) => InlineStatus(
        key: const Key('queue_directory_archived_banner'),
        text: messages.queueDirectoryArchivedBanner(queueName),
        isAlert: false,
      ),
      QueueDirectoryLimitRace() => DecoratedBox(
        key: const Key('queue_directory_limit_race'),
        decoration: BoxDecoration(
          color: colors.warning,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(color: colors.onWarning.withValues(alpha: 0.3)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: PaperPassMetrics.sm,
                children: [
                  Icon(Icons.error_outline_rounded, color: colors.onWarning),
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
                              messages.queueDirectoryLimitRaceTitle,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: colors.onWarning,
                              ),
                            ),
                            Text(
                              messages.queueDirectoryLimitRaceBody,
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
              DawrSecondaryButton(
                key: const Key('queue_directory_refresh'),
                label: messages.queueDirectoryRefreshAction,
                onPressed: onRefresh,
              ),
            ],
          ),
        ),
      ),
    };
  }
}

class _EmptyDirectoryCard extends StatelessWidget {
  const _EmptyDirectoryCard({required this.canAdd, required this.onCreate});

  final bool canAdd;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const Key('queue_directory_empty'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Center(
              child: IconBadge(
                Icons.confirmation_number_outlined,
                fill: scheme.surface,
                foreground: scheme.onSurfaceVariant,
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                messages.queueDirectoryEmptyTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              messages.queueDirectoryEmptyBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            DawrPrimaryButton(
              key: const Key('queue_directory_create_first'),
              label: messages.queueDirectoryCreateFirstAction,
              onPressed: canAdd ? onCreate : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueDirectoryRow extends StatefulWidget {
  const _QueueDirectoryRow({
    required this.queue,
    required this.statusLine,
    required this.onTap,
    this.onOpenCodes,
  });

  final QueueConfig queue;
  final Widget statusLine;
  final VoidCallback onTap;
  final VoidCallback? onOpenCodes;

  @override
  State<_QueueDirectoryRow> createState() => _QueueDirectoryRowState();
}

class _QueueDirectoryRowState extends State<_QueueDirectoryRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final queue = widget.queue;
    final name = BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    final mainCard = Material(
      key: Key('directory_queue_row_${queue.queueId}'),
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: widget.onOpenCodes == null
            ? BorderRadius.circular(PaperPassMetrics.largeRadius)
            : const BorderRadius.vertical(
                top: Radius.circular(PaperPassMetrics.largeRadius),
              ),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: PaperPassMetrics.minimumTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: PaperPassMetrics.sm,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.sm,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: PaperPassMetrics.sm,
                        runSpacing: PaperPassMetrics.xs,
                        children: [
                          Text(name, style: theme.textTheme.labelLarge),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PaperPassMetrics.sm,
                              vertical: PaperPassMetrics.xs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(
                                PaperPassMetrics.smallRadius,
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              messages.queueDirectoryPrefixLabel(
                                format.identifier(queue.prefix),
                              ),
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                      widget.statusLine,
                      Text(
                        messages.queueDirectoryEditHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isRtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final framedMain = PaperPassTheme.focusRing(
      scheme.surface,
      mainCard,
      focused: _focused,
    );

    if (widget.onOpenCodes == null) return framedMain;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        framedMain,
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(PaperPassMetrics.largeRadius),
            ),
            border: Border(
              left: BorderSide(color: scheme.outline),
              right: BorderSide(color: scheme.outline),
              bottom: BorderSide(color: scheme.outline),
            ),
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(PaperPassMetrics.largeRadius),
            ),
            child: TextButton.icon(
              key: Key('directory_queue_codes_${queue.queueId}'),
              onPressed: widget.onOpenCodes,
              icon: const Icon(Icons.qr_code_2_rounded, size: 20),
              label: Text(messages.queueDirectoryCodesAction),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurface,
                minimumSize: const Size(
                  PaperPassMetrics.minimumTarget,
                  PaperPassMetrics.minimumTarget,
                ),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(
                  horizontal: PaperPassMetrics.md,
                  vertical: PaperPassMetrics.xs,
                ),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(PaperPassMetrics.largeRadius),
                  ),
                ),
                textStyle: theme.textTheme.labelLarge,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LimitArchiveCard extends StatelessWidget {
  const _LimitArchiveCard({
    required this.closedQueues,
    required this.onReviewArchive,
  });

  final List<QueueConfig> closedQueues;
  final void Function(String queueId)? onReviewArchive;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;

    String nameOf(QueueConfig queue) => BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    final listSeparator = messages.localeName.startsWith('ar') ? '، ' : ', ';
    final body = switch (closedQueues.length) {
      0 => messages.queueDirectoryLimitNoneClosed,
      1 => messages.queueDirectoryLimitClosedSingle(nameOf(closedQueues.first)),
      _ => messages.queueDirectoryLimitClosedMultiple(
        closedQueues.map(nameOf).join(listSeparator),
      ),
    };

    return DecoratedBox(
      key: const Key('queue_directory_full_note'),
      decoration: BoxDecoration(
        color: colors.warning,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: colors.onWarning.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Icon(
                  closedQueues.isEmpty
                      ? Icons.info_outline_rounded
                      : Icons.archive_outlined,
                  color: colors.onWarning,
                ),
                Expanded(
                  child: Text(
                    body,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onWarning,
                    ),
                  ),
                ),
              ],
            ),
            if (onReviewArchive != null)
              for (final queue in closedQueues)
                DawrSecondaryButton(
                  key: Key('queue_directory_review_archive_${queue.queueId}'),
                  label: messages.queueDirectoryReviewArchiveAction(
                    nameOf(queue),
                  ),
                  onPressed: () => onReviewArchive!(queue.queueId),
                ),
          ],
        ),
      ),
    );
  }
}

class _ArchivedQueuesSection extends ConsumerWidget {
  const _ArchivedQueuesSection({
    required this.orgId,
    required this.onOpenArchived,
  });

  final String orgId;
  final void Function(String queueId)? onOpenArchived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final allQueuesAsync = ref.watch(organizationAllQueuesProvider(orgId));

    return Column(
      key: const Key('queue_directory_archived_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        const Divider(),
        allQueuesAsync.when(
          loading: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Semantics(
                header: true,
                child: Text(
                  messages.queueDirectoryArchivedHeading,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TicketSkeleton(label: messages.queueDirectoryArchivedLoading),
            ],
          ),
          error: (error, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Semantics(
                header: true,
                child: Text(
                  messages.queueDirectoryArchivedHeading,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TicketRetry(
                key: const Key('queue_directory_archived_error'),
                message: failureCopy(messages, error),
                retry: () =>
                    ref.invalidate(organizationAllQueuesProvider(orgId)),
              ),
            ],
          ),
          data: (data) {
            final archivedQueues = data.queues
                .where((queue) => queue.archived)
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.sm,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PaperPassMetrics.sm,
                  runSpacing: PaperPassMetrics.xs,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        messages.queueDirectoryArchivedHeading,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Container(
                      key: const Key('queue_directory_archived_count'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: PaperPassMetrics.sm,
                        vertical: PaperPassMetrics.xs,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(
                          PaperPassMetrics.fullRadius,
                        ),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Text(
                        messages.queueDirectoryArchivedCount(
                          format.count(archivedQueues.length),
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                if (archivedQueues.isEmpty)
                  InfoNote(
                    key: const Key('queue_directory_archived_empty'),
                    icon: Icons.archive_outlined,
                    text: messages.queueDirectoryArchivedEmpty,
                  )
                else
                  for (final queue in archivedQueues)
                    _ArchivedQueueDirectoryRow(
                      queue: queue,
                      onTap: onOpenArchived == null
                          ? null
                          : () => onOpenArchived!(queue.queueId),
                    ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ArchivedQueueDirectoryRow extends StatefulWidget {
  const _ArchivedQueueDirectoryRow({required this.queue, required this.onTap});

  final QueueConfig queue;
  final VoidCallback? onTap;

  @override
  State<_ArchivedQueueDirectoryRow> createState() =>
      _ArchivedQueueDirectoryRowState();
}

class _ArchivedQueueDirectoryRowState
    extends State<_ArchivedQueueDirectoryRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final queue = widget.queue;
    final name = BilingualName(
      arabic: queue.nameAr,
      english: queue.nameEn,
    ).resolveLocalized(messages);

    final card = Material(
      key: Key('directory_archived_queue_row_${queue.queueId}'),
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: PaperPassMetrics.minimumTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: PaperPassMetrics.sm,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.xs,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: PaperPassMetrics.sm,
                        runSpacing: PaperPassMetrics.xs,
                        children: [
                          Text(name, style: theme.textTheme.labelLarge),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PaperPassMetrics.sm,
                              vertical: PaperPassMetrics.xs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface,
                              borderRadius: BorderRadius.circular(
                                PaperPassMetrics.smallRadius,
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              messages.queueDirectoryPrefixLabel(
                                format.identifier(queue.prefix),
                              ),
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PaperPassMetrics.sm,
                              vertical: PaperPassMetrics.xs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface,
                              borderRadius: BorderRadius.circular(
                                PaperPassMetrics.fullRadius,
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              messages.queueDirectoryArchivedBadge,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        messages.queueDirectoryArchivedReadOnlyHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onTap != null)
                  Icon(
                    isRtl
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return PaperPassTheme.focusRing(scheme.surface, card, focused: _focused);
  }
}
