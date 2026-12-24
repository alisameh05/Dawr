import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

enum TurnAlertKind { approaching, called, missed, paused, closed }

typedef TurnAlert = ({String id, TurnAlertKind kind, Ticket ticket});

/// Tracks the latest server snapshots within the signed-in Customer's session:
/// which alerts they raise, how Tickets ended and what Home has yet to report.
/// Ticket and projection reads can arrive in either order.
final class TurnAlertEngine {
  final _events = <String>{};
  final _tickets = <String, Ticket>{};
  final _queues = <String, PublicQueueProjection>{};
  final _thresholds = <String, int>{};
  final _pausedAt = <String, DateTime>{};
  final _listed = <String>{};
  final _departed = <String>{};
  final _missed = <String>{};
  final _closed = <String>{};
  final _cards = <String>[];
  final _left = <String>{};
  final _superseded = <String>{};
  final _drawn = <String>{};

  /// The Tickets of the latest active list.
  Iterable<Ticket> get listed => [for (final id in _listed) _tickets[id]!];

  /// Tickets that left the active list without saying how they ended.
  Iterable<String> get departed => List.unmodifiable(_departed);

  /// The departures still worth reporting: not the Customer's own leaving, and
  /// not followed by a newer visit to the same Queue.
  Iterable<String> get unexplained => [
    for (final ticketId in _departed)
      if (!_left.contains(ticketId) && !_superseded.contains(ticketId))
        ticketId,
  ];

  /// The endings Home has yet to report, newest first.
  List<TicketFinalization> get cards => [
    for (final ticketId in _cards) ending(ticketId)!,
  ];

  void dismissCard(String ticketId) => _cards.remove(ticketId);

  void markReviewed(String ticketId) {
    final ticket = _tickets[ticketId];
    if (ticket?.status == TicketStatus.completed) {
      _tickets[ticketId] = ticket!.copyWith(
        status: ticket.status,
        reviewed: true,
      );
    }
  }

  /// The Customer canceled [ticketId] here, so its ending is no news to them.
  void recordLeave(String ticketId) {
    _left.add(ticketId);
    _cards.remove(ticketId);
  }

  /// True once for each completion this session saw, so that it is drawn once.
  bool takeCompletion(String ticketId) =>
      switch (ending(ticketId)?.ticket.status) {
        TicketStatus.completed ||
        TicketStatus.completedAutoClosed => _drawn.add(ticketId),
        _ => false,
      };

  /// Every ending this session saw, by Ticket ID.
  Map<String, TicketFinalization> get endings => {
    for (final ticketId in _tickets.keys) ticketId: ?ending(ticketId),
  };

  /// Whether this session saw [ticketId] become Missed and it is now Called.
  bool calledAgain(String ticketId) =>
      _missed.contains(ticketId) &&
      _tickets[ticketId]?.status == TicketStatus.called;

  /// How [ticketId] ended, if that is the last this session heard of it.
  TicketFinalization? ending(String ticketId) {
    final ticket = _tickets[ticketId];
    if (ticket == null || ticket.status.isActive) return null;
    return (ticket: ticket, canceledByClosure: _closed.contains(ticketId));
  }

  Ticket? activeTicket(String ticketId) {
    final ticket = _tickets[ticketId];
    return ticket?.status.isActive == true ? ticket : null;
  }

  /// A fresh server list of the active Tickets.
  Iterable<TurnAlert> observeActive(List<Ticket> tickets) {
    final alerts = <TurnAlert>[];
    final before = _listed.toList();
    _listed.clear();
    for (final ticket in tickets) {
      alerts.addAll(observeTicket(ticket));
      // A reordered list may still name a Ticket that has ended since.
      if (activeTicket(ticket.ticketId) != null) _listed.add(ticket.ticketId);
      _departed.remove(ticket.ticketId);
    }
    _departed.addAll([
      for (final ticketId in before)
        if (!_listed.contains(ticketId) && activeTicket(ticketId) != null)
          ticketId,
    ]);
    listed.forEach(_supersede);
    return alerts;
  }

  /// One state of one Ticket. States older than the latest are ignored.
  Iterable<TurnAlert> observeTicket(
    Ticket ticket, {
    bool canceledByClosure = false,
  }) {
    final previous = _tickets[ticket.ticketId];
    if (previous != null && !_isNewer(ticket, previous)) return const [];
    _tickets[ticket.ticketId] = ticket;
    _cards.remove(ticket.ticketId);
    if (!ticket.status.isActive) {
      _listed.remove(ticket.ticketId);
      _departed.remove(ticket.ticketId);
      _owe(ticket);
    }
    if (canceledByClosure) _closed.add(ticket.ticketId);
    if (ticket.status == TicketStatus.missed &&
        previous?.status.isActive == true) {
      _missed.add(ticket.ticketId);
    }
    return [
      if (ticket.status == TicketStatus.called)
        ?_event(TurnAlertKind.called, ticket, ticket.calledAt),
      if (ticket.status == TicketStatus.missed)
        ?_event(TurnAlertKind.missed, ticket, ticket.finalizedAt),
      if (ticket.status == TicketStatus.canceled && canceledByClosure)
        ?_event(TurnAlertKind.closed, ticket, ticket.finalizedAt),
      ..._queueAlerts(ticket),
    ];
  }

  /// An active visit to a Queue makes the earlier ones there old news.
  void _supersede(Ticket current) {
    _superseded.remove(current.ticketId);
    _cards.remove(current.ticketId);
    for (final ticketId in [..._departed, ..._cards]) {
      if (_tickets[ticketId]!.queueId != current.queueId) continue;
      _superseded.add(ticketId);
      _cards.remove(ticketId);
    }
  }

  void _owe(Ticket ended) {
    if (_left.contains(ended.ticketId) ||
        _superseded.contains(ended.ticketId) ||
        listed.any((ticket) => ticket.queueId == ended.queueId)) {
      return;
    }
    final older = _cards.indexWhere(
      (ticketId) => !_version(_tickets[ticketId]!).isAfter(_version(ended)),
    );
    _cards.insert(older < 0 ? _cards.length : older, ended.ticketId);
  }

  Iterable<TurnAlert> observeProjection(PublicQueueProjection queue) sync* {
    final previous = _queues[queue.queueId];
    if (previous != null && !queue.updatedAt.isAfter(previous.updatedAt)) {
      return;
    }
    _queues[queue.queueId] = queue;
    _thresholds.remove(queue.queueId);
    if (previous?.sessionId != queue.sessionId) {
      _pausedAt.remove(queue.queueId);
    }
    if (queue.status == QueueStatus.paused) {
      _pausedAt.putIfAbsent(queue.queueId, () => queue.updatedAt);
    } else {
      _pausedAt.remove(queue.queueId);
    }
    yield* _forQueue(queue.queueId);
  }

  Iterable<TurnAlert> observeThreshold(
    PublicQueueProjection queue,
    int threshold,
  ) {
    if (_queues[queue.queueId]?.updatedAt != queue.updatedAt) return const [];
    _thresholds[queue.queueId] = threshold;
    return _forQueue(queue.queueId);
  }

  Iterable<TurnAlert> _forQueue(String queueId) sync* {
    for (final ticket in _tickets.values) {
      if (ticket.queueId == queueId) yield* _queueAlerts(ticket);
    }
  }

  Iterable<TurnAlert> _queueAlerts(Ticket ticket) sync* {
    final queue = _queues[ticket.queueId];
    if (queue == null || queue.sessionId != ticket.sessionId) return;
    if (!ticket.status.isActive) return;
    final estimate = ticketEstimate(ticket, queue);
    final pausedAt = _pausedAt[ticket.queueId];
    if (pausedAt != null &&
        ticket.status == TicketStatus.waiting &&
        estimate != null) {
      final alert = _event(TurnAlertKind.paused, ticket, pausedAt);
      if (alert != null) yield alert;
    }
    final threshold = _thresholds[ticket.queueId];
    if (ticket.status == TicketStatus.waiting &&
        estimate != null &&
        !estimate.paused &&
        threshold != null &&
        estimate.ahead <= threshold) {
      final alert = _event(TurnAlertKind.approaching, ticket);
      if (alert != null) yield alert;
    }
  }

  TurnAlert? _event(TurnAlertKind kind, Ticket ticket, [DateTime? transition]) {
    final id =
        '${kind.name}:${ticket.ticketId}:${transition?.microsecondsSinceEpoch ?? ''}';
    return _events.add(id) ? (id: id, kind: kind, ticket: ticket) : null;
  }

  static DateTime _version(Ticket ticket) =>
      ticket.finalizedAt ??
      ticket.servingStartedAt ??
      ticket.calledAt ??
      ticket.joinedAt;

  static bool _isNewer(Ticket next, Ticket previous) {
    final order = _version(next).compareTo(_version(previous));
    return order > 0 ||
        (order == 0 && next.status.index > previous.status.index);
  }
}
