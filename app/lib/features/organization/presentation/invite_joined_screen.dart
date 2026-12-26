import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/presentation/invite_join.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Post-join receipt that survives the session change from
/// `SessionProviderNeedsOrg` to `SessionStaff` and then leads to the desk.
class InviteJoinedScreen extends ConsumerStatefulWidget {
  const InviteJoinedScreen({required this.onContinue, super.key});

  final VoidCallback onContinue;

  @override
  ConsumerState<InviteJoinedScreen> createState() => _InviteJoinedScreenState();
}

class _InviteJoinedScreenState extends ConsumerState<InviteJoinedScreen> {
  /// Kept locally so the exit transition never flashes blank after `onExit`
  /// clears the provider.
  late final InviteJoinReceipt? _receipt = switch (ref.read(
    inviteJoinProvider,
  )) {
    final InviteJoinReceipt receipt => receipt,
    _ => null,
  };

  bool _animated = false;

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    if (receipt == null) return const Scaffold();
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final orgName = BilingualName(
      arabic: receipt.organization.nameAr,
      english: receipt.organization.nameEn,
    ).resolveLocalized(messages);
    final queuesAsync = ref.watch(
      organizationAndQueuesProvider(receipt.organization.orgId),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, _) => widget.onContinue(),
      child: Scaffold(
        key: const Key('invite_joined_screen'),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PaperPassMetrics.md,
              children: [
                const SizedBox(height: PaperPassMetrics.md),
                CompletionCheck(
                  shouldDraw: () {
                    if (_animated) return false;
                    _animated = true;
                    return true;
                  },
                ),
                Semantics(
                  header: true,
                  child: Text(
                    messages.inviteJoinedTitle,
                    style: theme.textTheme.headlineLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
                InlineStatus(
                  key: const Key('invite_joined_status'),
                  text: messages.inviteJoinedAnnounced(orgName),
                  isAlert: false,
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(
                      PaperPassMetrics.largeRadius,
                    ),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(PaperPassMetrics.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: PaperPassMetrics.md,
                      children: [
                        _ReceiptField(
                          label: messages.inviteJoinedOrganizationLabel,
                          value: orgName,
                        ),
                        _ReceiptField(
                          label: messages.inviteJoinedRoleLabel,
                          value: messages.inviteJoinedRoleStaff,
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: PaperPassMetrics.xs,
                          children: [
                            Text(
                              messages.inviteJoinedQueuesHeading,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            _AssignedQueuesList(
                              assignedQueueIds: receipt.assignedQueueIds,
                              queuesAsync: queuesAsync,
                              onRetry: () => ref.invalidate(
                                organizationAndQueuesProvider(
                                  receipt.organization.orgId,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                DawrPrimaryButton(
                  label: messages.inviteJoinedGoToDesk,
                  onPressed: widget.onContinue,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceiptField extends StatelessWidget {
  const _ReceiptField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.xs,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleMedium),
      ],
    );
  }
}

class _AssignedQueuesList extends StatelessWidget {
  const _AssignedQueuesList({
    required this.assignedQueueIds,
    required this.queuesAsync,
    required this.onRetry,
  });

  final List<String> assignedQueueIds;
  final AsyncValue<OrganizationAndQueues> queuesAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    if (assignedQueueIds.isEmpty) {
      return Text(
        messages.inviteJoinedQueuesEmpty,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return queuesAsync.when(
      loading: () => Text(
        messages.inviteJoinedQueuesLoading,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      error: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.sm,
        children: [
          Text(
            messages.inviteJoinedQueuesError,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          DawrSecondaryButton(
            label: messages.inviteJoinRetryQueues,
            onPressed: onRetry,
          ),
        ],
      ),
      data: (data) {
        final matching = <String>[
          for (final id in assignedQueueIds)
            if (data.queues
                    .where((q) => q.queueId == id && !q.archived)
                    .firstOrNull
                case final queue?)
              BilingualName(
                arabic: queue.nameAr,
                english: queue.nameEn,
              ).resolveLocalized(messages),
        ];
        if (matching.isEmpty) {
          return Text(
            messages.inviteJoinedQueuesEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.xs,
          children: [
            for (final name in matching)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: PaperPassMetrics.sm,
                children: [
                  Icon(
                    Icons.queue_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  Expanded(
                    child: Text(name, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
