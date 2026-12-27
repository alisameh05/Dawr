import 'package:dawr/core/core.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/status_news.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shown until it is known what the deletion would change, and when that can't
/// be read, which leaves [onRetry].
class DeletionFactsView extends StatelessWidget {
  const DeletionFactsView({
    required this.hasFailed,
    required this.onRetry,
    required this.onClose,
    super.key,
  });

  final bool hasFailed;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return DeletionPage(
      title: messages.deleteAccountTitle,
      onClose: onClose,
      children: [
        StatusNews(
          status: hasFailed,
          builder: (_, isNews) => InlineStatus(
            text: hasFailed
                ? messages.deleteAccountReadFailed
                : messages.deleteAccountChecking,
            isAlert: hasFailed,
            isAnnounced: isNews,
          ),
        ),
        if (hasFailed)
          DawrPrimaryButton(label: messages.retryAction, onPressed: onRetry)
        else
          DawrDestructiveButton(
            label: messages.deleteAccountConfirmAction,
            onPressed: null,
          ),
      ],
    );
  }
}

/// Explains to an Admin what has to happen first, with a direct link to
/// Organization deletion when [onDeleteOrganization] is provided.
class DeletionOwnerView extends StatelessWidget {
  const DeletionOwnerView({
    required this.venue,
    required this.isNews,
    required this.onClose,
    this.onDeleteOrganization,
    super.key,
  });

  /// Null while it has no name to show or it couldn't be read.
  final String? venue;

  /// Whether this replaced another step, so the person has to hear why.
  final bool isNews;
  final VoidCallback onClose;
  final VoidCallback? onDeleteOrganization;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final style = Theme.of(context).textTheme.bodyMedium;
    final onDeleteOrganization = this.onDeleteOrganization;
    return DeletionPage(
      title: switch (venue) {
        final venue? => messages.deleteAccountOwnerTitle(venue),
        null => messages.deleteAccountOwnerTitleUnnamed,
      },
      onClose: onClose,
      children: [
        StatusNews(
          isNew: isNews,
          builder: (_, isNews) => InlineStatus(
            text: messages.deleteAccountOwnerBody,
            isAlert: true,
            isAnnounced: isNews,
          ),
        ),
        for (final (index, step) in [
          messages.deleteAccountOwnerCloseQueues,
          messages.deleteAccountOwnerDeleteOrganization,
          messages.deleteAccountOwnerReturn,
        ].indexed)
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PaperPassMetrics.sm,
              children: [
                Text('${format.count(index + 1)}.', style: style),
                Expanded(child: Text(step, style: style)),
              ],
            ),
          ),
        if (onDeleteOrganization != null)
          DawrPrimaryButton(
            key: const Key('delete_account_owner_delete_org'),
            label: messages.deleteAccountOwnerDeleteOrgAction,
            onPressed: onDeleteOrganization,
          ),
      ],
    );
  }
}
