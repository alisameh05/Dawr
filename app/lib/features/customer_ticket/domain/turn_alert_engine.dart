import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/ticket_models.dart';

enum TurnAlertKind { approaching, called, missed, paused, closed }

typedef TurnAlert = ({String id, TurnAlertKind kind, Ticket ticket});

/// Tracks the latest server snapshots within the signed-in Customer's session.
/// Ticket and projection reads can arrive in either order.
final class TurnAlertEngine {
  final _events = <String>{};
  final _tickets = <String, Ticket>{};
  final _queues = <String, PublicQueueProjection>{};
  final _thresholds = <String, int>{};
  final _pausedAt = <String, DateTime>{};

  Ticket? activeTicket(String ticketId) {
    final ticket = _tickets[ticketId];
    return ticket?.status.isActive == true ? ticket : null;
  }

  Iterable<TurnAlert> observeTicket(
    Ticket ticket, {
    bool canceledByClosure = false,
  }) sync* {
    final previous = _tickets[ticket.ticketId];
    if (previous != null && !_isNewer(ticket, previous)) return;
    _tickets[ticket.ticketId] = ticket;
    if (ticket.status == TicketStatus.called) {
      final alert = _event(TurnAlertKind.called, ticket, ticket.calledAt);
      if (alert != null) yield alert;
    }
    if (ticket.status == TicketStatus.missed) {
      final alert = _event(TurnAlertKind.missed, ticket, ticket.finalizedAt);
      if (alert != null) yield alert;
    }
    if (ticket.status == TicketStatus.canceled && canceledByClosure) {
      final alert = _event(TurnAlertKind.closed, ticket, ticket.finalizedAt);
      if (alert != null) yield alert;
    }
    yield* _queueAlerts(ticket);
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
