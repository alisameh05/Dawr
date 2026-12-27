import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/presentation/organization_deletion.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Receipt shown after deleting an Organization (API-06). Survives the session
/// transition to no Organization and leads back to workspace setup.
class OrganizationDeletedScreen extends ConsumerStatefulWidget {
  const OrganizationDeletedScreen({
    required this.onContinue,
    this.onDeleteAccount,
    super.key,
  });

  final VoidCallback onContinue;
  final VoidCallback? onDeleteAccount;

  @override
  ConsumerState<OrganizationDeletedScreen> createState() =>
      _OrganizationDeletedScreenState();
}

class _OrganizationDeletedScreenState
    extends ConsumerState<OrganizationDeletedScreen> {
  /// Kept locally so leaving the receipt never flashes blank after `onExit`
  /// clears the provider.
  late final OrganizationDeletionReceipt? _receipt = switch (ref.read(
    organizationDeletionProvider,
  )) {
    final OrganizationDeletionReceipt receipt => receipt,
    _ => null,
  };

  bool _animated = false;

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    if (receipt == null) return const Scaffold();
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = PaperPassFormat(messages.localeName);
    final venue = receipt.venueName.resolve(messages.localeName, unnamed: '');
    final staffCount = receipt.removedStaffCount;
    final queueCount = receipt.archivedQueueCount;
    final onDeleteAccount = widget.onDeleteAccount;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (_, _) => widget.onContinue(),
      child: Scaffold(
        key: const Key('dawr_organization_deleted'),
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
                    venue.isEmpty
                        ? messages.orgDeletedTitleUnnamed
                        : messages.orgDeletedTitle(venue),
                    style: theme.textTheme.headlineLarge,
                  ),
                ),
                StatusNews(
                  builder: (_, isNews) => InlineStatus(
                    text: messages.orgDeletedBody,
                    isAlert: false,
                    isAnnounced: isNews,
                  ),
                ),
                DeletionPoint(
                  icon: Icons.group_off_outlined,
                  text: staffCount == null
                      ? messages.orgDeletedStaffUnknown
                      : messages.orgDeletedStaffCount(
                          staffCount,
                          format.count(staffCount),
                        ),
                ),
                DeletionPoint(
                  icon: Icons.inventory_2_outlined,
                  text: queueCount == null
                      ? messages.orgDeletedQueueUnknown
                      : messages.orgDeletedQueueCount(
                          queueCount,
                          format.count(queueCount),
                        ),
                ),
                DeletionPoint(
                  icon: Icons.mail_outline_rounded,
                  text: messages.orgDeletedInvitesRevoked,
                ),
                DeletionPoint(
                  icon: Icons.check_circle_outline_rounded,
                  text: messages.orgDeletedAccountKept,
                ),
                DawrPrimaryButton(
                  key: const Key('org_deleted_continue'),
                  label: messages.orgDeletedContinueAction,
                  onPressed: widget.onContinue,
                ),
                if (onDeleteAccount != null) ...[
                  const SizedBox(height: PaperPassMetrics.xs),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  const SizedBox(height: PaperPassMetrics.xs),
                  DawrDestructiveButton(
                    key: const Key('org_deleted_delete_account'),
                    label: messages.orgDeletedDeleteAccountAction,
                    onPressed: onDeleteAccount,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
