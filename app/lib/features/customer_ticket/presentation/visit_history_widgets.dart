import 'package:dawr/core/core.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shared icon + localized label for [VisitReviewStatus], or `null` when
/// nothing should be shown in the Review area (#88 table).
({IconData icon, String label})? visitReviewStatusInfo(
  AppLocalizations messages,
  VisitReviewStatus status,
) => switch (status) {
  VisitReviewStatus.eligible => (
    icon: Icons.rate_review_outlined,
    label: messages.historyReviewEligible,
  ),
  VisitReviewStatus.reviewed => (
    icon: Icons.check_circle_outline,
    label: messages.historyReviewReviewed,
  ),
  VisitReviewStatus.windowClosed => (
    icon: Icons.schedule,
    label: messages.historyReviewWindowClosed,
  ),
  VisitReviewStatus.none => null,
};

/// Banner shown when a Ticket was recalled during this app session so the
/// Customer can jump straight to its Live Ticket (PRD R-15, story 105).
///
/// Uses a neutral outline rather than coral (DESIGN.md §1: coral is reserved
/// for the Ticket number, primary action, and selected marker).
class RecalledTicketBanner extends StatelessWidget {
  const RecalledTicketBanner({
    required this.ticket,
    required this.onOpen,
    super.key,
  });

  final Ticket ticket;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final venue = ticket.venueName.resolveLocalized(messages);
    final queue = ticket.queueName.resolveLocalized(messages);

    return Container(
      key: ValueKey('history_recall_banner_${ticket.ticketId}'),
      padding: const EdgeInsets.all(PaperPassMetrics.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.sm,
        children: [
          Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                color: scheme.onSurface,
                size: 20,
              ),
              const SizedBox(width: PaperPassMetrics.sm),
              Expanded(
                child: Text(
                  messages.historyRecallBannerTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: PaperPassMetrics.sm,
            runSpacing: PaperPassMetrics.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                venue,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              Text(
                queue,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                format.identifier(ticket.ticketNumber),
                style: PaperPassTypography.identifier.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          DawrPrimaryButton(
            label: messages.historyOpenLiveTicket,
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}
