import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/deletion_facts.dart';
import 'package:dawr/features/settings/presentation/deletion_page.dart';
import 'package:dawr/features/settings/presentation/status_news.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Says what the deletion does, then takes its confirmation.
class DeletionFormView extends ConsumerWidget {
  const DeletionFormView({
    required this.facts,
    required this.phrase,
    required this.notice,
    required this.isNews,
    required this.onChanged,
    required this.onSubmit,
    required this.onClose,
    super.key,
  });

  final DeletionFacts facts;
  final TextEditingController phrase;
  final DeletionNotice? notice;

  /// Whether the form itself is news, because it took time to be ready.
  final bool isNews;
  final VoidCallback onChanged;
  final VoidCallback onSubmit;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final word = format.identifier(AuthContractLimits.deleteConfirmPhrase);
    final connection = ref.watch(offlineGuardProvider);
    final notice = this.notice;
    return DeletionPage(
      title: messages.deleteAccountTitle,
      onClose: onClose,
      children: [
        StatusNews(
          status: notice,
          isNew: isNews || notice != null,
          builder: (_, isFresh) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.md,
            children: [
              if (notice != null)
                InlineStatus(
                  text: notice.copy(messages),
                  isAlert: notice.isAlert,
                  isAnnounced: isFresh,
                ),
              InlineStatus(
                text: messages.deleteAccountPermanent,
                isAlert: true,
                isAnnounced: isFresh && isNews && notice == null,
              ),
            ],
          ),
        ),
        ..._changes(messages),
        DeletionPoint(
          icon: Icons.schedule_rounded,
          text: messages.deleteAccountErasure(
            format.count(accountErasureWindow.inHours),
          ),
        ),
        DawrTextField(
          controller: phrase,
          label: messages.deleteAccountConfirmLabel(word),
          hint: messages.deleteAccountConfirmHint,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.done,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => onSubmit(),
        ),
        // The app's offline banner already announces the change.
        if (connection.isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.deleteAccountOffline,
          ),
        ListenableBuilder(
          listenable: phrase,
          builder: (_, _) => DawrDestructiveButton(
            label: messages.deleteAccountConfirmAction,
            onPressed:
                connection.canMutate &&
                    phrase.text == AuthContractLimits.deleteConfirmPhrase
                ? onSubmit
                : null,
          ),
        ),
      ],
    );
  }

  List<Widget> _changes(AppLocalizations messages) => switch (facts) {
    CustomerDeletionFacts(:final canceledTickets) => [
      if (canceledTickets.isEmpty)
        DeletionPoint(
          icon: Icons.confirmation_number_outlined,
          text: messages.deleteAccountNoTickets,
        )
      else ...[
        Builder(
          builder: (context) => Semantics(
            header: true,
            child: Text(
              messages.deleteAccountTicketsHeading,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        for (final ticket in canceledTickets)
          _CanceledTicket(ticket, key: ValueKey(ticket.ticketId)),
      ],
      DeletionPoint(
        icon: Icons.person_outline,
        text: messages.deleteAccountServing,
      ),
      DeletionPoint(
        icon: Icons.visibility_off_outlined,
        text: messages.deleteAccountHistory,
      ),
    ],
    MemberDeletionFacts(:final venue) => [
      DeletionPoint(
        icon: Icons.badge_outlined,
        text: messages.deleteAccountStaffEnds(venue.resolveLocalized(messages)),
      ),
      DeletionPoint(
        icon: Icons.storefront_outlined,
        text: messages.deleteAccountVenueContinues(
          venue.resolveLocalized(messages),
        ),
      ),
    ],
    ProviderDeletionFacts() => const [],
  };
}

class _CanceledTicket extends StatelessWidget {
  const _CanceledTicket(this.ticket, {super.key});

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return MergeSemantics(
      child: PassSurface(
        compact: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.sm,
          children: [
            TicketNumber(ticket.ticketNumber, compact: true),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket.venueName.resolveLocalized(messages),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.passMuted,
                  ),
                ),
                Text(
                  ticket.queueName.resolveLocalized(messages),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onPass,
                  ),
                ),
              ],
            ),
            TicketStatusBadge(ticket.status),
          ],
        ),
      ),
    );
  }
}
