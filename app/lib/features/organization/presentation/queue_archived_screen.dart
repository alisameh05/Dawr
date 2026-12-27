import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Read-only summary of an archived Queue, read via API-25 with
/// `includeArchived: true` (`organizationAllQueuesProvider`).
///
/// Combines the `queue_archived` settings summary with the `codes_archived`
/// inactive code notice. No controls mutate the Queue or export active codes.
class QueueArchivedScreen extends ConsumerWidget {
  const QueueArchivedScreen({
    required this.orgId,
    required this.queueId,
    required this.onBack,
    required this.unavailableFallback,
    super.key,
  });

  final String orgId;
  final String queueId;
  final VoidCallback onBack;
  final Widget unavailableFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final orgAsync = ref.watch(organizationAllQueuesProvider(orgId));

    return Scaffold(
      key: const Key('queue_archived_screen'),
      body: SafeArea(
        child: orgAsync.when(
          loading: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ArchivedHeader(
                title: messages.queueArchivedTitle,
                subtitle: null,
                onBack: onBack,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: TicketSkeleton(label: messages.queueArchivedLoading),
                ),
              ),
            ],
          ),
          error: (error, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ArchivedHeader(
                title: messages.queueArchivedTitle,
                subtitle: null,
                onBack: onBack,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: TicketRetry(
                    key: const Key('queue_archived_error'),
                    message: failureCopy(messages, error),
                    retry: () =>
                        ref.invalidate(organizationAllQueuesProvider(orgId)),
                  ),
                ),
              ),
            ],
          ),
          data: (data) {
            final queue = data.queues
                .where((q) => q.queueId == queueId && q.archived)
                .firstOrNull;
            if (queue == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ArchivedHeader(
                    title: messages.queueArchivedTitle,
                    subtitle: null,
                    onBack: onBack,
                  ),
                  Expanded(child: unavailableFallback),
                ],
              );
            }

            final venueName = BilingualName(
              arabic: data.organization.nameAr,
              english: data.organization.nameEn,
            ).resolveLocalized(messages);
            final queueName = BilingualName(
              arabic: queue.nameAr,
              english: queue.nameEn,
            ).resolveLocalized(messages);
            final capacityText = queue.capacityCap == null
                ? messages.queueEditorCapacityUnlimitedLabel
                : format.count(queue.capacityCap!);
            final codePairs = formatQueueCodePairs(queue.fallbackCode);
            final codeLetters = queueCodeCharacters(queue.fallbackCode);

            String optionalName(String? value) =>
                value ?? messages.queueReviewNoValue;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ArchivedHeader(
                  title: queueName,
                  subtitle: '$venueName · ${messages.adminRoleBadge}',
                  onBack: onBack,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('queue_archived_body'),
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: PaperPassMetrics.md,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: PaperPassMetrics.sm,
                          runSpacing: PaperPassMetrics.xs,
                          children: [
                            _Badge(
                              icon: Icons.archive_outlined,
                              label: messages.queueDirectoryArchivedBadge,
                            ),
                            _Badge(
                              icon: Icons.visibility_outlined,
                              label: messages.queueArchivedReadOnlyBadge,
                            ),
                            _Badge(
                              icon: Icons.lock_outline_rounded,
                              label: messages.queueArchivedLockedLabel,
                            ),
                          ],
                        ),
                        DecoratedBox(
                          key: const Key('queue_archived_rules_card'),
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
                                _ReadOnlyRow(
                                  label: messages.queueEditorNameEnLabel,
                                  value: optionalName(queue.nameEn),
                                  textDirection: TextDirection.ltr,
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorNameArLabel,
                                  value: optionalName(queue.nameAr),
                                  textDirection: TextDirection.rtl,
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorPrefixLabel,
                                  value: format.identifier(queue.prefix),
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorServiceLabel,
                                  value: messages.queueValueMinutes(
                                    format.count(queue.defaultServiceMinutes),
                                  ),
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorAlertLabel,
                                  value: messages.queueValueAhead(
                                    format.count(queue.alertThreshold),
                                  ),
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorGraceLabel,
                                  value: messages.queueValueMinutes(
                                    format.count(queue.graceTimerMinutes),
                                  ),
                                ),
                                _ReadOnlyRow(
                                  label: messages.queueEditorCapacityHeading,
                                  value: capacityText,
                                ),
                              ],
                            ),
                          ),
                        ),
                        DecoratedBox(
                          key: const Key('queue_archived_codes_card'),
                          decoration: BoxDecoration(
                            color: scheme.surface,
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
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: PaperPassMetrics.sm,
                                  runSpacing: PaperPassMetrics.xs,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        messages.queueArchivedCodesHeading,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                    ),
                                    _Badge(
                                      icon: Icons.qr_code_2_rounded,
                                      label: messages
                                          .queueArchivedCodesInactiveBadge,
                                    ),
                                  ],
                                ),
                                Text(
                                  messages.queueArchivedOldCodeLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Semantics(
                                  label: messages.queueArchivedOldCodeReadAloud(
                                    codeLetters.join(' '),
                                  ),
                                  excludeSemantics: true,
                                  child: Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      codePairs,
                                      key: const Key('queue_archived_old_code'),
                                      style: PaperPassTypography.identifier
                                          .copyWith(
                                            fontSize: 18,
                                            color: scheme.onSurfaceVariant,
                                            decoration:
                                                TextDecoration.lineThrough,
                                          ),
                                    ),
                                  ),
                                ),
                                Text(
                                  messages.queueArchivedCodesBody,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        InfoNote(
                          key: const Key('queue_archived_history_note'),
                          icon: Icons.history_rounded,
                          text: messages.queueArchivedHistoryNote,
                        ),
                        DawrPrimaryButton(
                          key: const Key('queue_archived_back_button'),
                          label: messages.queueArchiveBackToQueues,
                          onPressed: onBack,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ArchivedHeader extends StatelessWidget {
  const _ArchivedHeader({
    required this.title,
    required this.subtitle,
    required this.onBack,
  });

  final String title;
  final String? subtitle;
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
          BackButton(key: const Key('queue_archived_back'), onPressed: onBack),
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
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      key: const Key('queue_archived_context'),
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

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.sm,
        vertical: PaperPassMetrics.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.fullRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: PaperPassMetrics.xs,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({
    required this.label,
    required this.value,
    this.textDirection,
  });

  final String label;
  final String value;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final valueText = Text(value, style: theme.textTheme.labelLarge);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.xs,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (textDirection == null)
          valueText
        else
          Directionality(textDirection: textDirection!, child: valueText),
      ],
    );
  }
}
