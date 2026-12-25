import 'dart:async';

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

/// Customer History tab: 12 months of finalized visits grouped by
/// `Africa/Cairo` date, with cursor pagination and recalled-Ticket banner.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({
    required this.onOpenVisit,
    required this.onOpenReview,
    required this.onOpenLiveTicket,
    required this.onJoinQueue,
    required this.onOpenSettings,
    super.key,
  });

  final ValueChanged<String> onOpenVisit;
  final ValueChanged<String> onOpenReview;
  final ValueChanged<String> onOpenLiveTicket;
  final VoidCallback onJoinQueue;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);

    return Scaffold(
      key: const Key('history_screen'),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _HistoryHeader(onOpenSettings: onOpenSettings),
            Expanded(
              child: repo == null
                  ? const SizedBox.shrink()
                  : _HistoryBody(
                      key: ObjectKey(repo),
                      repo: repo,
                      onOpenVisit: onOpenVisit,
                      onOpenReview: onOpenReview,
                      onOpenLiveTicket: onOpenLiveTicket,
                      onJoinQueue: onJoinQueue,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryHeader extends StatelessWidget {
  const _HistoryHeader({required this.onOpenSettings});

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
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: PaperPassMetrics.sm,
        runSpacing: PaperPassMetrics.xs,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DawrLogo(size: 32, semanticLabel: messages.logoLabel),
              const SizedBox(width: PaperPassMetrics.sm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        messages.navCustomerHistory,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      messages.historySubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
    );
  }
}

class _HistoryBody extends ConsumerWidget {
  const _HistoryBody({
    required this.repo,
    required this.onOpenVisit,
    required this.onOpenReview,
    required this.onOpenLiveTicket,
    required this.onJoinQueue,
    super.key,
  });

  final CustomerTicketRepository repo;
  final ValueChanged<String> onOpenVisit;
  final ValueChanged<String> onOpenReview;
  final ValueChanged<String> onOpenLiveTicket;
  final VoidCallback onJoinQueue;

  Widget _withBanners(List<Ticket> recalledTickets, Widget child) =>
      SingleChildScrollView(
        padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            for (final ticket in recalledTickets)
              RecalledTicketBanner(
                ticket: ticket,
                onOpen: () => onOpenLiveTicket(ticket.ticketId),
              ),
            child,
          ],
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyState = ref.watch(visitHistoryProvider(repo));
    final notifier = ref.read(visitHistoryProvider(repo).notifier);
    final activeSnapshot = ref.watch(activeTicketsProvider(repo)).value;
    final activeTickets = activeSnapshot?.data ?? const <Ticket>[];
    final session = ref.watch(ticketSessionProvider(repo));
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final messages = AppLocalizations.of(context)!;

    final recalledTickets = findRecalledTickets(
      activeTickets: activeTickets,
      historyItems: historyState.items,
      session: session,
    );

    if (isSignedOut(historyState.initialError) ||
        isSignedOut(historyState.nextPageError)) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(PaperPassMetrics.pageMargin),
        child: SessionExpiredState(),
      );
    }

    if (historyState.initialError case final error?) {
      return _withBanners(
        recalledTickets,
        TicketMessageState(
          icon: Icons.cloud_off_outlined,
          title: messages.historyErrorTitle,
          body: ticketErrorMessage(context, error),
          actions: [
            DawrSecondaryButton(
              label: messages.ticketRetry,
              onPressed: notifier.reload,
            ),
          ],
        ),
      );
    }

    if (historyState.isLoadingInitial && historyState.items.isEmpty) {
      return _withBanners(
        recalledTickets,
        TicketSkeleton(label: messages.historyLoading),
      );
    }

    final initialNow = ref.read(clockProvider).now();
    final merged = mergeHistoryWithSession(
      loadedItems: historyState.items,
      activeTickets: activeTickets,
      session: session,
      now: initialNow,
    );
    final hasEligible = merged.any(
      (ticket) =>
          visitReviewStatus(ticket, initialNow) == VisitReviewStatus.eligible,
    );
    final now = hasEligible
        ? (ref.watch(ticketClockProvider).value ?? initialNow)
        : initialNow;
    final groups = groupVisitsByCairoDate(merged, now: now);

    if (groups.isEmpty) {
      return _withBanners(
        recalledTickets,
        TicketMessageState(
          icon: Icons.history_rounded,
          title: messages.historyEmptyTitle,
          body: messages.historyEmptyBody,
          actions: [
            DawrPrimaryButton(
              label: messages.historyJoinAction,
              onPressed: onJoinQueue,
            ),
          ],
        ),
      );
    }

    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final rows = <Widget>[
      for (final ticket in recalledTickets)
        RecalledTicketBanner(
          ticket: ticket,
          onOpen: () => onOpenLiveTicket(ticket.ticketId),
        ),
      for (final group in groups) ...[
        Padding(
          padding: const EdgeInsets.only(top: PaperPassMetrics.sm),
          child: Semantics(
            header: true,
            child: Text(
              _dateHeader(messages, format, group),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        for (final visit in group.visits)
          _HistoryVisitCard(
            key: ValueKey('history_visit_${visit.ticketId}'),
            ticket: visit,
            now: now,
            onTap: () => onOpenVisit(visit.ticketId),
            onOpenReview: () => onOpenReview(visit.ticketId),
          ),
      ],
      if (historyState.isLoadingMore)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: PaperPassMetrics.md),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: PaperPassMetrics.sm,
              children: [
                if (!MediaQuery.disableAnimationsOf(context))
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                Flexible(
                  child: Text(
                    messages.historyLoadingMore,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        )
      else if (historyState.nextPageError != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: PaperPassMetrics.sm),
          child: offline
              ? InfoNote(
                  icon: Icons.cloud_off_outlined,
                  text: messages.historyOfflineNotice,
                )
              : TicketRetry(
                  message: messages.historyLoadMoreFailed,
                  retry: notifier.loadMore,
                ),
        ),
    ];

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (!offline &&
            historyState.hasMore &&
            !historyState.isLoadingMore &&
            historyState.nextPageError == null &&
            (notification is ScrollUpdateNotification ||
                notification is ScrollEndNotification ||
                notification is OverscrollNotification) &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 240) {
          scheduleMicrotask(() => unawaited(notifier.loadMore()));
        }
        return false;
      },
      child: ListView.separated(
        key: const Key('history_list'),
        padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
        itemCount: rows.length,
        separatorBuilder: (_, _) => const SizedBox(height: PaperPassMetrics.sm),
        itemBuilder: (_, index) => rows[index],
      ),
    );
  }

  String _dateHeader(
    AppLocalizations messages,
    PaperPassFormat format,
    VisitDateGroup group,
  ) {
    final formatted = format.monthDayYear(
      CairoTime.toDateWallClock(group.dateCairo),
    );
    return group.isToday ? messages.historyTodayHeader(formatted) : formatted;
  }
}

class _HistoryVisitCard extends StatefulWidget {
  const _HistoryVisitCard({
    required this.ticket,
    required this.now,
    required this.onTap,
    required this.onOpenReview,
    super.key,
  });

  final Ticket ticket;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onOpenReview;

  @override
  State<_HistoryVisitCard> createState() => _HistoryVisitCardState();
}

class _HistoryVisitCardState extends State<_HistoryVisitCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = AppLocalizations.of(context)!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final format = PaperPassFormat(localeTag);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final ticket = widget.ticket;
    final venue = ticket.venueName.resolveLocalized(messages);
    final queue = ticket.queueName.resolveLocalized(messages);
    final time = ticket.finalizedAt == null
        ? null
        : format.wallTime(
            CairoTime.toWallClock(ticket.finalizedAt!),
            use24HourFormat: use24Hour,
          );
    final waitMinutes = visitWaitMinutes(ticket);
    final reviewStatus = visitReviewStatus(ticket, widget.now);
    final reviewInfo = visitReviewStatusInfo(messages, reviewStatus);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    final headerDetails = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.xs,
      children: [
        Text(venue, style: theme.textTheme.titleMedium),
        Text(
          queue,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final numberAndTime = Wrap(
      spacing: PaperPassMetrics.sm,
      runSpacing: PaperPassMetrics.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          format.identifier(ticket.ticketNumber),
          style: PaperPassTypography.identifier.copyWith(
            color: scheme.onSurface,
          ),
        ),
        if (time != null)
          Text(
            time,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaperPassTheme.focusRing(
            scheme.surface,
            MergeSemantics(
              child: Semantics(
                button: true,
                child: Material(
                  color: Colors.transparent,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(PaperPassMetrics.largeRadius),
                  ),
                  child: InkWell(
                    onTap: widget.onTap,
                    onFocusChange: (focused) =>
                        setState(() => _focused = focused),
                    borderRadius: const BorderRadius.all(
                      Radius.circular(PaperPassMetrics.largeRadius),
                    ),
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
                                  if (largeText) ...[
                                    headerDetails,
                                    numberAndTime,
                                  ] else
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: PaperPassMetrics.sm,
                                      children: [
                                        Expanded(child: headerDetails),
                                        numberAndTime,
                                      ],
                                    ),
                                  Wrap(
                                    spacing: PaperPassMetrics.sm,
                                    runSpacing: PaperPassMetrics.xs,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      TicketStatusBadge(
                                        ticket.status,
                                        announce: false,
                                      ),
                                      if (waitMinutes != null)
                                        Text(
                                          messages.historyWaited(
                                            format.durationMinutes(waitMinutes),
                                          ),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                    ],
                                  ),
                                  if (reviewInfo != null)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: PaperPassMetrics.xs,
                                      children: [
                                        Icon(
                                          reviewInfo.icon,
                                          size: 16,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                        Flexible(
                                          child: Text(
                                            reviewInfo.label,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ],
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
                ),
              ),
            ),
            focused: _focused,
          ),
          if (reviewStatus == VisitReviewStatus.eligible)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                PaperPassMetrics.md,
                0,
                PaperPassMetrics.md,
                PaperPassMetrics.md,
              ),
              child: DawrSecondaryButton(
                key: ValueKey('history_review_action_${ticket.ticketId}'),
                label: messages.reviewLeaveAction,
                onPressed: widget.onOpenReview,
              ),
            ),
        ],
      ),
    );
  }
}
