import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/push_messaging.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

enum TurnAlertKind { approaching, called, missed, paused, closed }

typedef TurnAlert = ({String id, TurnAlertKind kind, Ticket ticket});

/// Tracks the latest server snapshots within the signed-in Customer's session:
/// which alerts they raise, how Tickets ended and which endings the Customer has
/// yet to acknowledge.
/// Ticket and projection reads can arrive in either order.
final class TurnAlertEngine {
  final _events = <String>{};
  final _pushEventIds = <String>{};
  final _activeEpisodeAlerts = <String, Set<TurnAlertKind>>{};
  final _announcedCallExpirySec = <String, int>{};
  final _announcedCallAtSec = <String, int>{};
  final _announcedCallFromSnapshot = <String>{};
  final _closeReasons = <String, QueueCloseReason>{};
  final _tickets = <String, Ticket>{};
  final _queues = <String, PublicQueueProjection>{};
  final _pausedAt = <String, DateTime>{};
  final _listed = <String>{};
  final _departed = <String>{};
  final _missed = <String>{};
  final _closed = <String>{};
  final _unacknowledged = <String>[];
  final _left = <String>{};

  /// Endings kept from Home because the Customer is leaving.
  final _withheld = <String>{};

  /// The Tickets of the latest active list.
  Iterable<Ticket> get listed => [for (final id in _listed) _tickets[id]!];

  /// Tickets that left the active list without saying how they ended.
  Iterable<String> get departed => List.unmodifiable(_departed);

  /// The departures still worth reporting, as each Ticket was last seen: all but
  /// the Customer's own leaving.
  Iterable<Ticket> get unexplained => [
    for (final ticketId in _departed)
      if (!_left.contains(ticketId)) _tickets[ticketId]!,
  ];

  /// The endings the Customer has yet to acknowledge, newest first.
  List<TicketFinalization> get unacknowledged => [
    for (final ticketId in _unacknowledged) ending(ticketId)!,
  ];

  void acknowledge(String ticketId) => _unacknowledged.remove(ticketId);

  void markReviewed(String ticketId) {
    final ticket = _tickets[ticketId];
    if (ticket?.status == TicketStatus.completed) {
      _tickets[ticketId] = ticket!.copyWith(
        status: ticket.status,
        reviewed: true,
      );
    }
  }

  /// The Customer is canceling or canceled [ticketId] here, so its ending is no
  /// news to them.
  void recordLeave(String ticketId) {
    _left.add(ticketId);
    if (_unacknowledged.remove(ticketId)) _withheld.add(ticketId);
  }

  /// The leave of [ticketId] did not happen, or is not known to have. An ending
  /// heard in the meantime is news after all.
  void withdrawLeave(String ticketId) {
    _left.remove(ticketId);
    if (_withheld.remove(ticketId)) _owe(_tickets[ticketId]!);
  }

  /// Every ending this session saw, by Ticket ID.
  Map<String, TicketFinalization> get endings => {
    for (final ticketId in _tickets.keys) ticketId: ?ending(ticketId),
  };

  /// Server-supplied `EV-07` closure reason observed for [ticketId], if any.
  QueueCloseReason? closeReason(String ticketId) => _closeReasons[ticketId];

  /// All `EV-07` closure reasons recorded in this session, by Ticket ID.
  Map<String, QueueCloseReason> get closeReasons =>
      Map.unmodifiable(_closeReasons);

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
    _unacknowledged.remove(ticket.ticketId);
    _withheld.remove(ticket.ticketId);
    if (!ticket.status.isActive) {
      _listed.remove(ticket.ticketId);
      _departed.remove(ticket.ticketId);
      _owe(ticket);
    }
    if (canceledByClosure) _closed.add(ticket.ticketId);
    final isClosedByQueue = _closed.contains(ticket.ticketId);
    if (ticket.status == TicketStatus.missed &&
        previous?.status.isActive == true) {
      _missed.add(ticket.ticketId);
    }
    final episode = _episodeFor(ticket.ticketId);
    if (ticket.status == TicketStatus.called) {
      episode.remove(TurnAlertKind.missed);
    } else if (ticket.status == TicketStatus.missed) {
      episode.remove(TurnAlertKind.called);
      // Forget prior call timing so a recall with a shortened grace period
      // still alerts; ticket.finalizedAt remains the stale-push lower bound.
      _announcedCallExpirySec.remove(ticket.ticketId);
      _announcedCallAtSec.remove(ticket.ticketId);
      _announcedCallFromSnapshot.remove(ticket.ticketId);
    } else if (ticket.status == TicketStatus.waiting) {
      episode.remove(TurnAlertKind.called);
      episode.remove(TurnAlertKind.missed);
    }
    return [
      if (ticket.status == TicketStatus.called) ?_calledSnapshotEvent(ticket),
      if (ticket.status == TicketStatus.missed)
        ?_event(TurnAlertKind.missed, ticket, ticket.finalizedAt),
      if (ticket.status == TicketStatus.canceled && isClosedByQueue)
        ?_event(TurnAlertKind.closed, ticket, ticket.finalizedAt),
      ..._queueAlerts(ticket),
    ];
  }

  TurnAlert? _calledSnapshotEvent(Ticket ticket) {
    final expirySec = ticket.graceExpiresAt == null
        ? null
        : _epochSecond(ticket.graceExpiresAt!);
    final calledAtSec = ticket.calledAt == null
        ? null
        : _epochSecond(ticket.calledAt!);
    final prevExpiry = _announcedCallExpirySec[ticket.ticketId];
    final prevCalledAt = _announcedCallAtSec[ticket.ticketId];
    final sameCall =
        _announcedCallFromSnapshot.contains(ticket.ticketId) &&
            calledAtSec != null &&
            prevCalledAt != null
        ? calledAtSec <= prevCalledAt
        : expirySec != null && prevExpiry != null
        ? expirySec <= prevExpiry
        : calledAtSec != null && prevCalledAt != null
        ? calledAtSec <= prevCalledAt
        : _episodeFor(ticket.ticketId).contains(TurnAlertKind.called);

    final id =
        '${TurnAlertKind.called.name}:${ticket.ticketId}:${ticket.calledAt?.microsecondsSinceEpoch ?? ''}';
    if (!_events.add(id)) return null;
    if (sameCall) return null;

    if (expirySec != null) _announcedCallExpirySec[ticket.ticketId] = expirySec;
    if (calledAtSec != null) _announcedCallAtSec[ticket.ticketId] = calledAtSec;
    _announcedCallFromSnapshot.add(ticket.ticketId);
    _episodeFor(ticket.ticketId).add(TurnAlertKind.called);
    return (id: id, kind: TurnAlertKind.called, ticket: ticket);
  }

  /// Records a foreground FCM alert (`EV-03`–`EV-07`) and returns a [TurnAlert]
  /// only when neither [eventId] nor the same `(kind, ticketId)` transition
  /// episode has already been announced and the event fits the ticket's known
  /// state.
  ///
  /// For `EV-07` (`TurnAlertKind.closed`), a valid [closeReason] is required
  /// and recorded eagerly so subsequent History reads preserve the Queue-closed
  /// outcome and prior generic cancellations are upgraded immediately.
  ///
  /// Pass [sentAt] (`RemoteMessage.sentTime`) to drop delayed pushes sent
  /// before the known ticket/projection state, and [now] for `EV-04`
  /// (`TurnAlertKind.called`) so the banner computes the grace duration from
  /// this call rather than a stale or missing `calledAt`.
  TurnAlert? observePushEvent({
    required String eventId,
    required TurnAlertKind kind,
    required String ticketId,
    DateTime? graceExpiresAt,
    DateTime? sentAt,
    DateTime? now,
    QueueCloseReason? closeReason,
  }) {
    if (eventId.isEmpty || ticketId.isEmpty) return null;
    if (kind == TurnAlertKind.closed && closeReason == null) return null;
    if (!_pushEventIds.add(eventId)) return null;

    if (kind == TurnAlertKind.closed && closeReason != null) {
      _closed.add(ticketId);
      _closeReasons[ticketId] = closeReason;
    }

    final ticket = _tickets[ticketId];
    if (ticket == null) {
      // Defer the alert until the authoritative snapshot/history supplies
      // queue names and ticket metadata; closure metadata is already stored.
      return null;
    }

    final episode = _episodeFor(ticketId);
    final expiryUtc = graceExpiresAt?.toUtc();
    final expirySec = expiryUtc == null ? null : _epochSecond(expiryUtc);
    final sentSec = sentAt == null ? null : _epochSecond(sentAt);

    switch (kind) {
      case TurnAlertKind.approaching:
        if (ticket.status != TicketStatus.waiting) return null;
        if (!episode.add(kind)) return null;
      case TurnAlertKind.paused:
        if (ticket.status != TicketStatus.waiting) return null;
        final queue = _queues[ticket.queueId];
        if (queue != null &&
            queue.sessionId == ticket.sessionId &&
            queue.status != QueueStatus.paused &&
            sentSec != null &&
            sentSec <= _epochSecond(queue.updatedAt)) {
          return null;
        }
        if (!episode.add(kind)) return null;
      case TurnAlertKind.called:
        if (!_shouldAcceptCalledPush(ticket, expirySec, sentSec: sentSec)) {
          return null;
        }
        episode
          ..remove(TurnAlertKind.missed)
          ..add(TurnAlertKind.called);
        _announcedCallFromSnapshot.remove(ticketId);
        if (expirySec != null) _announcedCallExpirySec[ticketId] = expirySec;
        if (now != null) _announcedCallAtSec[ticketId] = _epochSecond(now);
      case TurnAlertKind.missed:
        if (ticket.status != TicketStatus.waiting &&
            ticket.status != TicketStatus.called) {
          return null;
        }
        if (ticket.status == TicketStatus.called &&
            ticket.calledAt != null &&
            sentSec != null &&
            sentSec < _epochSecond(ticket.calledAt!)) {
          return null;
        }
        episode.remove(TurnAlertKind.called);
        if (!episode.add(TurnAlertKind.missed)) return null;
      case TurnAlertKind.closed:
        if (ticket.status != TicketStatus.waiting &&
            ticket.status != TicketStatus.called &&
            ticket.status != TicketStatus.canceled) {
          return null;
        }
        if (!episode.add(TurnAlertKind.closed)) return null;
    }

    final alertTicket = kind == TurnAlertKind.called && expiryUtc != null
        ? ticket.copyWith(
            status: TicketStatus.called,
            calledAt: now?.toUtc() ?? ticket.calledAt,
            graceExpiresAt: expiryUtc,
          )
        : ticket;
    return (id: 'push:$eventId', kind: kind, ticket: alertTicket);
  }

  bool _shouldAcceptCalledPush(Ticket ticket, int? expirySec, {int? sentSec}) {
    final prevExpiry = _announcedCallExpirySec[ticket.ticketId];
    switch (ticket.status) {
      case TicketStatus.waiting:
        if (expirySec != null && prevExpiry != null) {
          return expirySec > prevExpiry;
        }
        return !_episodeFor(ticket.ticketId).contains(TurnAlertKind.called);
      case TicketStatus.called:
        if (expirySec != null) {
          final knownExpiry = ticket.graceExpiresAt == null
              ? null
              : _epochSecond(ticket.graceExpiresAt!);
          final baseline = _maxInt(prevExpiry, knownExpiry);
          if (baseline != null) return expirySec > baseline;
        }
        return false;
      case TicketStatus.missed:
        // Only a genuinely newer grace expiry / send time after the miss is a
        // recall; delayed pushes from the earlier call must be dropped.
        final finalizedSec = ticket.finalizedAt == null
            ? null
            : _epochSecond(ticket.finalizedAt!);
        if (finalizedSec == null) return false;
        if (sentSec != null && sentSec < finalizedSec) return false;
        if (expirySec == null) return false;
        if (expirySec <= finalizedSec) return false;
        return prevExpiry == null || expirySec > prevExpiry;
      case TicketStatus.serving:
      case TicketStatus.completed:
      case TicketStatus.completedAutoClosed:
      case TicketStatus.canceled:
        return false;
    }
  }

  static int _epochSecond(DateTime dt) =>
      dt.toUtc().millisecondsSinceEpoch ~/ 1000;

  static int? _maxInt(int? a, int? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a >= b ? a : b;
  }

  void _owe(Ticket ended) {
    if (_left.contains(ended.ticketId)) {
      _withheld.add(ended.ticketId);
      return;
    }
    final older = _unacknowledged.indexWhere(
      (ticketId) => !_version(_tickets[ticketId]!).isAfter(_version(ended)),
    );
    _unacknowledged.insert(
      older < 0 ? _unacknowledged.length : older,
      ended.ticketId,
    );
  }

  Iterable<TurnAlert> observeProjection(PublicQueueProjection queue) sync* {
    final previous = _queues[queue.queueId];
    if (previous != null && !queue.updatedAt.isAfter(previous.updatedAt)) {
      return;
    }
    _queues[queue.queueId] = queue;
    if (previous?.sessionId != queue.sessionId) {
      _pausedAt.remove(queue.queueId);
      _clearPausedEpisodes(queue.queueId);
    }
    if (queue.status == QueueStatus.paused) {
      _pausedAt.putIfAbsent(queue.queueId, () => queue.updatedAt);
    } else {
      _pausedAt.remove(queue.queueId);
      _clearPausedEpisodes(queue.queueId);
    }
    yield* _forQueue(queue.queueId);
  }

  void _clearPausedEpisodes(String queueId) {
    for (final entry in _tickets.entries) {
      if (entry.value.queueId == queueId) {
        _activeEpisodeAlerts[entry.key]?.remove(TurnAlertKind.paused);
      }
    }
  }

  Set<TurnAlertKind> _episodeFor(String ticketId) =>
      _activeEpisodeAlerts.putIfAbsent(ticketId, () => <TurnAlertKind>{});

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
    if (ticket.status == TicketStatus.waiting &&
        estimate != null &&
        !estimate.paused &&
        estimate.ahead <= queue.alertThreshold) {
      final alert = _event(TurnAlertKind.approaching, ticket);
      if (alert != null) yield alert;
    }
  }

  TurnAlert? _event(TurnAlertKind kind, Ticket ticket, [DateTime? transition]) {
    final id =
        '${kind.name}:${ticket.ticketId}:${transition?.microsecondsSinceEpoch ?? ''}';
    if (!_events.add(id)) return null;
    if (!_episodeFor(ticket.ticketId).add(kind)) return null;
    return (id: id, kind: kind, ticket: ticket);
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
