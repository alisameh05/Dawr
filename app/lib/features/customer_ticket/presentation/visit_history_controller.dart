import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/visit_history.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Paginated state for the Customer's 12-month visit history (API-28, R-20).
final class VisitHistoryState {
  VisitHistoryState({
    List<Ticket> items = const [],
    this.hasMore = false,
    this.nextCursor,
    this.isLoadingInitial = true,
    this.isLoadingMore = false,
    this.initialError,
    this.nextPageError,
  }) : items = List.unmodifiable(items);

  final List<Ticket> items;
  final bool hasMore;
  final TicketHistoryCursor? nextCursor;
  final bool isLoadingInitial;
  final bool isLoadingMore;
  final Object? initialError;
  final Object? nextPageError;

  VisitHistoryState copyWith({
    List<Ticket>? items,
    bool? hasMore,
    Object? nextCursor = _unchanged,
    bool? isLoadingInitial,
    bool? isLoadingMore,
    Object? initialError = _unchanged,
    Object? nextPageError = _unchanged,
  }) => VisitHistoryState(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    nextCursor: identical(nextCursor, _unchanged)
        ? this.nextCursor
        : nextCursor as TicketHistoryCursor?,
    isLoadingInitial: isLoadingInitial ?? this.isLoadingInitial,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    initialError: identical(initialError, _unchanged)
        ? this.initialError
        : initialError,
    nextPageError: identical(nextPageError, _unchanged)
        ? this.nextPageError
        : nextPageError,
  );
}

const Object _unchanged = Object();

const int historyPageSize = 20;

final visitHistoryProvider = NotifierProvider.autoDispose
    .family<VisitHistoryNotifier, VisitHistoryState, CustomerTicketRepository>(
      VisitHistoryNotifier.new,
    );

final class VisitHistoryNotifier extends Notifier<VisitHistoryState> {
  VisitHistoryNotifier(this.repository);

  final CustomerTicketRepository repository;
  int _generation = 0;

  @override
  VisitHistoryState build() {
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(_fetchInitial());
    });
    return VisitHistoryState();
  }

  /// Retries the first page or refreshes loaded visits.
  Future<void> reload() => _fetchInitial();

  /// Loads the next page using the last API-28 cursor, keeping already-loaded
  /// visits intact on failure.
  Future<void> loadMore() async {
    if (ref.read(offlineGuardProvider).isOffline ||
        state.isLoadingInitial ||
        state.isLoadingMore ||
        !state.hasMore ||
        state.nextCursor == null) {
      return;
    }
    final generation = _generation;
    final cursor = state.nextCursor;
    state = state.copyWith(isLoadingMore: true, nextPageError: null);
    try {
      final page = await repository.listCustomerTicketHistory(
        pageSize: historyPageSize,
        startAfterCursor: cursor,
      );
      if (!ref.mounted || _generation != generation) return;
      final seen = <String>{for (final item in state.items) item.ticketId};
      final merged = <Ticket>[
        ...state.items,
        for (final item in page.items)
          if (seen.add(item.ticketId)) item,
      ];
      state = state.copyWith(
        items: merged,
        hasMore: page.hasMore,
        nextCursor: page.hasMore ? page.nextCursor : null,
        isLoadingMore: false,
        nextPageError: null,
      );
    } on Exception catch (error) {
      if (!ref.mounted || _generation != generation) return;
      state = state.copyWith(isLoadingMore: false, nextPageError: error);
    }
  }

  Future<void> _fetchInitial() async {
    final generation = ++_generation;
    state = state.copyWith(
      isLoadingInitial: state.items.isEmpty,
      isLoadingMore: false,
      initialError: null,
      nextPageError: null,
    );
    try {
      final page = await repository.listCustomerTicketHistory(
        pageSize: historyPageSize,
      );
      if (!ref.mounted || _generation != generation) return;
      state = VisitHistoryState(
        items: page.items,
        hasMore: page.hasMore,
        nextCursor: page.hasMore ? page.nextCursor : null,
        isLoadingInitial: false,
      );
    } on Exception catch (error) {
      if (!ref.mounted || _generation != generation) return;
      // Preserve already-loaded visits if a background refresh fails.
      if (state.items.isNotEmpty) {
        state = state.copyWith(isLoadingInitial: false, isLoadingMore: false);
      } else {
        state = VisitHistoryState(isLoadingInitial: false, initialError: error);
      }
    }
  }
}

/// Chooses the fresher snapshot between a loaded History item and an in-session
/// ending (handles both recall + re-finalization and in-session reviews).
Ticket reconcileHistoryTicket(
  Ticket loaded,
  Ticket? sessionEnding, {
  bool reviewedInSession = false,
}) {
  Ticket candidate = loaded;
  if (sessionEnding != null) {
    if (sessionEnding.reviewed && !candidate.reviewed) {
      candidate = sessionEnding;
    } else {
      final loadedAt = candidate.finalizedAt;
      final endingAt = sessionEnding.finalizedAt;
      if (endingAt != null &&
          (loadedAt == null || endingAt.isAfter(loadedAt))) {
        candidate = sessionEnding;
      }
    }
  }
  if (reviewedInSession &&
      candidate.status == TicketStatus.completed &&
      !candidate.reviewed) {
    return candidate.copyWith(status: candidate.status, reviewed: true);
  }
  return candidate;
}

/// Active `called` Tickets that were recalled after appearing as `missed` in
/// this session or in the loaded History pages.
List<Ticket> findRecalledTickets({
  required List<Ticket> activeTickets,
  required List<Ticket> historyItems,
  required TicketSession session,
}) {
  final missedInHistory = {
    for (final item in historyItems)
      if (item.status == TicketStatus.missed) item.ticketId,
  };
  return [
    for (final ticket in activeTickets)
      if (!session.endings.containsKey(ticket.ticketId) &&
          ticket.status == TicketStatus.called &&
          (session.calledAgain.contains(ticket.ticketId) ||
              missedInHistory.contains(ticket.ticketId)))
        ticket,
  ];
}

/// Applies live session knowledge onto loaded history pages: removes active
/// (including recalled) tickets immediately, merges in-session endings, and
/// reflects recall re-finalizations and in-session review submissions.
List<Ticket> mergeHistoryWithSession({
  required List<Ticket> loadedItems,
  required List<Ticket> activeTickets,
  required TicketSession session,
  required DateTime now,
}) {
  // session.endings wins over a stale activeTickets snapshot, matching Home
  // and Live Ticket.
  final activeIds = {
    for (final ticket in activeTickets)
      if (!session.endings.containsKey(ticket.ticketId)) ticket.ticketId,
    for (final ticketId in session.calledAgain)
      if (!session.endings.containsKey(ticketId)) ticketId,
    for (final ticketId in session.joined.keys)
      if (!session.endings.containsKey(ticketId)) ticketId,
  };
  final byId = <String, Ticket>{};
  for (final item in loadedItems) {
    if (activeIds.contains(item.ticketId)) continue;
    final reconciled = reconcileHistoryTicket(
      item,
      session.endings[item.ticketId]?.ticket,
      reviewedInSession: session.reviewedIds.contains(item.ticketId),
    );
    if (reconciled.finalizedAt == null) continue;
    byId[item.ticketId] = reconciled;
  }
  for (final entry in session.endings.values) {
    final ticket = entry.ticket;
    if (activeIds.contains(ticket.ticketId)) continue;
    if (ticket.finalizedAt == null || !isWithinHistoryRetention(ticket, now)) {
      continue;
    }
    final reconciled =
        session.reviewedIds.contains(ticket.ticketId) &&
            ticket.status == TicketStatus.completed &&
            !ticket.reviewed
        ? ticket.copyWith(status: ticket.status, reviewed: true)
        : ticket;
    byId.putIfAbsent(ticket.ticketId, () => reconciled);
  }
  final merged = byId.values.toList()
    ..sort((a, b) {
      final byDate = b.finalizedAt!.compareTo(a.finalizedAt!);
      return byDate != 0 ? byDate : b.ticketId.compareTo(a.ticketId);
    });
  return List.unmodifiable(merged);
}

/// Looks up one finalized visit by ID for deep links when it isn't already in
/// the loaded History pages. Reuses the existing API-28 cursor read.
final visitDetailLookupProvider = FutureProvider.autoDispose
    .family<Ticket?, ({CustomerTicketRepository repository, String ticketId})>((
      ref,
      key,
    ) async {
      final found = await findFinalizedTicket(
        key.repository,
        key.ticketId,
        readOn: () => ref.mounted,
      );
      return found?.ticket;
    }, retry: (_, _) => null);
