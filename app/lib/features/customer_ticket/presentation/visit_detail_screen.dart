import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/visit_history.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/features/customer_ticket/presentation/visit_history_controller.dart';
import 'package:dawr/features/customer_ticket/presentation/visit_history_widgets.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Detail view for a finalized visit, mounted on the root navigator so the
/// bottom navigation bar stays hidden (DESIGN.md §10, PRD R-20).
class VisitDetailScreen extends ConsumerWidget {
  const VisitDetailScreen({
    required this.ticketId,
    required this.onBack,
    required this.onOpenLiveTicket,
    required this.onOpenReview,
    super.key,
  });

  final String ticketId;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenLiveTicket;
  final ValueChanged<String> onOpenReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    final messages = AppLocalizations.of(context)!;

    return Scaffold(
      key: const Key('visit_detail_screen'),
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: Text(messages.historyDetailTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
          child: repo == null
              ? const SizedBox.shrink()
              : _VisitDetailBody(
                  repo: repo,
                  ticketId: ticketId,
                  onBack: onBack,
                  onOpenLiveTicket: onOpenLiveTicket,
                  onOpenReview: onOpenReview,
                ),
        ),
      ),
    );
  }
}

class _VisitDetailBody extends ConsumerStatefulWidget {
  const _VisitDetailBody({
    required this.repo,
    required this.ticketId,
    required this.onBack,
    required this.onOpenLiveTicket,
    required this.onOpenReview,
  });

  final CustomerTicketRepository repo;
  final String ticketId;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenLiveTicket;
  final ValueChanged<String> onOpenReview;

  @override
  ConsumerState<_VisitDetailBody> createState() => _VisitDetailBodyState();
}

class _VisitDetailBodyState extends ConsumerState<_VisitDetailBody> {
  // Remembers if this detail view already observed a Missed snapshot (e.g.
  // from a page-2 deep link lookup) so recalling it keeps showing the recall
  // banner across rebuilds without re-reading the autoDispose lookup provider.
  bool _sawMissed = false;

  @override
  void didUpdateWidget(covariant _VisitDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ticketId != widget.ticketId ||
        oldWidget.repo != widget.repo) {
      _sawMissed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo;
    final ticketId = widget.ticketId;
    final messages = AppLocalizations.of(context)!;
    final now = ref.read(clockProvider).now();
    final activeTickets =
        ref.watch(activeTicketsProvider(repo)).value?.data ?? const <Ticket>[];
    final session = ref.watch(ticketSessionProvider(repo));

    final loadedItems = ref.watch(visitHistoryProvider(repo)).items;
    final loaded = loadedItems
        .where((item) => item.ticketId == ticketId)
        .firstOrNull;
    final sessionEnding = session.endings[ticketId]?.ticket;
    if (loaded?.status == TicketStatus.missed ||
        sessionEnding?.status == TicketStatus.missed) {
      _sawMissed = true;
    }
    final activeTicket = activeTickets
        .where((ticket) => ticket.ticketId == ticketId)
        .firstOrNull;

    // Never render a stale finalized snapshot while the Ticket is active.
    if (activeTicket != null && sessionEnding == null) {
      final recalledFromMissed =
          session.calledAgain.contains(ticketId) ||
          loaded?.status == TicketStatus.missed ||
          _sawMissed;
      if (activeTicket.status == TicketStatus.called && recalledFromMissed) {
        return RecalledTicketBanner(
          ticket: activeTicket,
          onOpen: () => widget.onOpenLiveTicket(activeTicket.ticketId),
        );
      }
      return TicketMessageState(
        icon: Icons.confirmation_number_outlined,
        title: messages.historyDetailUnavailableTitle,
        body: messages.historyDetailUnavailableBody,
        actions: [
          DawrPrimaryButton(
            label: messages.historyOpenLiveTicket,
            onPressed: () => widget.onOpenLiveTicket(activeTicket.ticketId),
          ),
        ],
      );
    }

    // Prefer already-loaded History items or session endings (works offline).
    final reviewedInSession = session.reviewedIds.contains(ticketId);
    Ticket? ticket = loaded == null
        ? sessionEnding
        : reconcileHistoryTicket(
            loaded,
            sessionEnding,
            reviewedInSession: reviewedInSession,
          );

    if (ticket == null) {
      final lookup = ref.watch(
        visitDetailLookupProvider((repository: repo, ticketId: ticketId)),
      );
      if (lookup.isLoading) {
        return TicketSkeleton(label: messages.historyLoading);
      }
      if (lookup.hasError) {
        if (isSignedOut(lookup.error)) return const SessionExpiredState();
        return TicketRetry(
          message: ticketErrorMessage(context, lookup.error!),
          retry: () => ref.invalidate(
            visitDetailLookupProvider((repository: repo, ticketId: ticketId)),
          ),
        );
      }
      ticket = lookup.value;
    }

    if (ticket?.status == TicketStatus.missed) {
      _sawMissed = true;
    }

    if (ticket == null || !isWithinHistoryRetention(ticket, now)) {
      return TicketMessageState(
        icon: Icons.history_toggle_off_rounded,
        title: messages.historyDetailUnavailableTitle,
        body: messages.historyDetailUnavailableBody,
        actions: [
          DawrSecondaryButton(
            label: messages.historyBackToHistory,
            onPressed: widget.onBack,
          ),
        ],
      );
    }

    final effectiveTicket =
        reviewedInSession &&
            ticket.status == TicketStatus.completed &&
            !ticket.reviewed
        ? ticket.copyWith(status: ticket.status, reviewed: true)
        : ticket;

    final effectiveNow =
        visitReviewStatus(effectiveTicket, now) == VisitReviewStatus.eligible
        ? (ref.watch(ticketClockProvider).value ?? now)
        : now;
    return _VisitDetailContent(
      ticket: effectiveTicket,
      now: effectiveNow,
      onOpenReview: () => widget.onOpenReview(effectiveTicket.ticketId),
    );
  }
}

class _VisitDetailContent extends StatelessWidget {
  const _VisitDetailContent({
    required this.ticket,
    required this.now,
    required this.onOpenReview,
  });

  final Ticket ticket;
  final DateTime now;
  final VoidCallback onOpenReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final venue = ticket.venueName.resolveLocalized(messages);
    final queue = ticket.queueName.resolveLocalized(messages);
    final finalizedAt = ticket.finalizedAt;
    final finalizedWall = finalizedAt == null
        ? null
        : CairoTime.toWallClock(finalizedAt);
    final waitMinutes = visitWaitMinutes(ticket);
    final reviewStatus = visitReviewStatus(ticket, now);
    final reviewInfo = visitReviewStatusInfo(messages, reviewStatus);
    final deadline = reviewDeadline(ticket);
    final deadlineWall = deadline == null
        ? null
        : CairoTime.toWallClock(deadline);

    final details = <({String label, String value})>[
      if (finalizedWall != null)
        (
          label: messages.historyDetailDateTime,
          value:
              '${format.monthDayYear(finalizedWall)} · ${format.wallTime(finalizedWall, use24HourFormat: use24Hour)}',
        ),
      if (waitMinutes != null)
        (
          label: messages.historyDetailWaitTime,
          value: messages.historyWaited(format.durationMinutes(waitMinutes)),
        ),
      if (reviewInfo != null)
        (label: messages.historyDetailReviewStatus, value: reviewInfo.label),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        PassSurface(
          child: Column(
            children: [
              Text(
                venue,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.passMuted,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.xs),
              Text(
                queue,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge?.copyWith(
                  color: colors.onPass,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.md),
              TicketStatusBadge(ticket.status, announce: false),
              const SizedBox(height: PaperPassMetrics.sm),
              TicketNumber(ticket.ticketNumber),
            ],
          ),
        ),
        if (details.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: const BorderRadius.all(
                Radius.circular(PaperPassMetrics.largeRadius),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < details.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: PaperPassMetrics.lg,
                      color: scheme.outlineVariant,
                    ),
                  Text(
                    details[i].label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: PaperPassMetrics.xs),
                  Text(details[i].value, style: theme.textTheme.labelLarge),
                ],
              ],
            ),
          ),
        if (reviewStatus == VisitReviewStatus.eligible &&
            deadlineWall != null) ...[
          InfoNote(
            icon: Icons.schedule,
            text: messages.historyDetailReviewDeadline(
              format.monthDayYear(deadlineWall),
              format.wallTime(deadlineWall, use24HourFormat: use24Hour),
            ),
          ),
          DawrPrimaryButton(
            key: const Key('leave_private_review_button'),
            label: messages.reviewLeaveAction,
            onPressed: onOpenReview,
          ),
        ],
      ],
    );
  }
}
