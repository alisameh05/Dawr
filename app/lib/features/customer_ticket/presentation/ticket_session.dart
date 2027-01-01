import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:dawr/features/customer_ticket/domain/turn_alert_engine.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A Ticket that left the active list and whose outcome History has not said
/// yet: still being read, [error] if that failed, or [notFound]. The [ticket] is
/// as it was last seen.
typedef Departure = ({Ticket ticket, Object? error, bool notFound});

/// What this session knows of the Customer's Tickets.
typedef TicketSession = ({
  /// By Ticket ID, only from finalized data or a History answer.
  Map<String, TicketFinalization> endings,
  Set<String> calledAgain,

  /// The endings Home has yet to report, newest first.
  List<TicketFinalization> cards,

  /// The departures Home still reports.
  List<Departure> departures,

  /// The Customer's own requests to leave, by Ticket ID.
  Map<String, LeaveStatus> leaves,

  /// Confirmed joins that the active list has yet to name, by Ticket ID.
  Map<String, Ticket> joined,

  /// Ticket IDs reviewed during this session (covers older History visits
  /// that [TurnAlertEngine] never observed directly).
  Set<String> reviewedIds,
});

/// The one place that follows the Customer's Tickets, so that alerts, Home and
/// the Live Ticket agree on what happened. The alert display keeps it listened
/// to for the whole Customer session, whichever screen is on top. A link to a
/// Ticket this session never saw is still looked up by the Live Ticket.
final ticketSessionProvider = NotifierProvider.autoDispose
    .family<TicketSessionNotifier, TicketSession, CustomerTicketRepository>(
      TicketSessionNotifier.new,
    );

final class TicketSessionNotifier extends Notifier<TicketSession> {
  TicketSessionNotifier(this.repository);

  final CustomerTicketRepository repository;

  final _engine = TurnAlertEngine();
  final _reading = <String, Object>{};
  final _failures = <String, Object>{};
  final _notFound = <String>{};

  /// Missed endings to ask History about again: only a recall reverses an
  /// ending, only a Missed one, and an outage can hide it.
  final _recheck = <String>{};

  /// The endings already announced, by Ticket ID and when it ended, so that an
  /// ending after a recall speaks again.
  final _heard = <(String, DateTime?)>{};

  final _leaves = <String, LeaveStatus>{};

  /// The Tickets with a cancellation sent from here that was never answered. It
  /// may still take effect, whatever a check or another try says since.
  final _unanswered = <String>{};

  /// Set by the Live Ticket on screen: whether it shows this Ticket ID.
  bool Function(String ticketId)? isShowing;

  /// The reads that are to settle a leave, by Ticket ID. Completing one drops
  /// it.
  final _leaveReads = <String, Completer<void>>{};

  /// The setbacks already shown beside their Ticket.
  final _shown = <LeaveSetback>{};

  /// The completions whose check has been drawn.
  final _drawn = <String>{};

  /// Confirmed joins that no list has named and History has not ended. They are
  /// waiting for all this session knows, and History is asked until it knows.
  final _joined = <String, Ticket>{};

  /// The joins whose pass has yet to lift.
  final _reveals = <String>{};

  /// Ticket IDs marked reviewed in this session, even if loaded from History.
  final _reviewed = <String>{};
  final _subscriptions =
      <
        String,
        ProviderSubscription<AsyncValue<LiveSnapshot<PublicQueueProjection>>>
      >{};
  final _undelivered = <TurnAlert>[];
  MultiStreamController<TurnAlert>? _listener;
  bool _built = false;

  /// Each alert once. Those raised before anyone listens are kept until then.
  late final Stream<TurnAlert> alerts = Stream.multi((listener) {
    _listener = listener;
    _undelivered.forEach(listener.add);
    _undelivered.clear();
    listener.onCancel = () {
      if (_listener == listener) _listener = null;
    };
  });

  @override
  TicketSession build() {
    // This lasts as long as the sign-in, and so must its rate limits.
    ref.listen(joinRateLimitsProvider(repository), (_, _) {});
    ref.listen(activeTicketsProvider(repository), (_, next) {
      if (next case AsyncData(:final value) when !value.isFromCache) {
        _update(value);
      }
    }, fireImmediately: true);
    ref.listen(offlineGuardProvider.select((status) => status.isOffline), (
      before,
      offline,
    ) {
      if (before != true || offline) return;
      // Reads from before the outage may never answer, or answer from then.
      _reading.clear();
      _recheck.addAll([
        for (final (:ticket, canceledByClosure: _) in _engine.endings.values)
          if (ticket.status.canBeRecalled) ticket.ticketId,
      ]);
      _abandonLeaves();
      _readUnsettled();
    });
    // Signing out must not leave a read listening.
    ref.onDispose(() {
      for (final read in _leaveReads.values) {
        read.complete();
      }
    });
    _built = true;
    return _view();
  }

  TicketSession _view() {
    return (
      endings: _engine.endings,
      calledAgain: {
        for (final ticket in _engine.listed)
          if (_engine.calledAgain(ticket.ticketId)) ticket.ticketId,
      },
      cards: _engine.unacknowledged,
      joined: Map.unmodifiable(_joined),
      reviewedIds: Set.unmodifiable(_reviewed),
      departures: [
        for (final ticket in _engine.unexplained)
          (
            ticket: ticket,
            error: _failures[ticket.ticketId],
            notFound: _notFound.contains(ticket.ticketId),
          ),
      ],
      leaves: Map.unmodifiable(_leaves),
    );
  }

  void _publish() {
    _settleLeaves();
    if (_built) state = _view();
  }

  /// The Customer has seen or waved away the Home card.
  void dismissCard(String ticketId) {
    _engine.acknowledge(ticketId);
    _publish();
  }

  /// Whether a screen has already announced how [ticket] ended.
  bool wasHeard(Ticket ticket) =>
      _heard.contains((ticket.ticketId, ticket.finalizedAt));

  /// Records that [ticket]'s ending has been announced. The caller may be
  /// building, so the screens learn of it afterwards.
  void hear(Ticket ticket) {
    if (!_heard.add((ticket.ticketId, ticket.finalizedAt))) return;
    scheduleMicrotask(() {
      if (ref.mounted) _publish();
    });
  }

  /// Cancels [ticket] at the Customer's request, once. The screen that asked may
  /// be gone by the time the answer arrives.
  Future<void> leave(Ticket ticket) async {
    final ticketId = ticket.ticketId;
    final before = _leaves[ticketId];
    if (before is Leaving ||
        before is LeftQueue ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final leaving = Leaving(ticket);
    _setLeave(ticketId, leaving);
    _publish();
    try {
      final result = await repository.cancelTicket(ticketId);
      if (!ref.mounted) return;
      // Known to have ended from here on, however late the active list is.
      _observe((ticket: result.ticket, canceledByClosure: false));
      _setLeave(
        ticketId,
        LeftQueue(result.ticket, cooldownUntil: result.cooldownUntil),
      );
      _publish();
    } catch (error) {
      // Service may have started or an outage passed, which a late refusal
      // cannot undo.
      if (!ref.mounted || !identical(_leaves[ticketId], leaving)) return;
      if (error case ApiFailure(errorCode: 'invalid_ticket_state')) {
        return _readLeave(ticket, refused: true);
      }
      if (isUnconfirmed(error)) _unanswered.add(ticketId);
      _setLeave(ticketId, switch (error) {
        ApiFailure(errorCode: 'ticket_already_serving') => ServiceStartedFirst(
          ticket,
        ),
        _ when isUnconfirmed(error) => LeaveUnconfirmed(ticket),
        _ => LeaveRefused(ticket, error),
      });
      _publish();
    }
  }

  /// Reads what became of an unconfirmed cancellation, without sending it again.
  Future<void> checkLeave(String ticketId) async {
    final status = _leaves[ticketId];
    if (status is! LeaveUnconfirmed ||
        status.checking ||
        ref.read(offlineGuardProvider).isOffline) {
      return;
    }
    final ticket = status.ticket;
    _setLeave(ticketId, LeaveUnconfirmed(ticket, checking: true));
    _publish();
    await _readLeave(ticket, refused: false);
  }

  /// Settles a leave by the Ticket's current state. History comes first, as the
  /// active list can still name a Ticket that has ended. [refused] says that the
  /// server just called it ended.
  Future<void> _readLeave(Ticket ticket, {required bool refused}) async {
    final ticketId = ticket.ticketId;
    Object? failure;
    if (_engine.ending(ticketId) == null) {
      final token = _leaveReads[ticketId] = Completer<void>();
      bool superseded() => !ref.mounted || _leaveReads[ticketId] != token;
      try {
        // A Ticket that ended just now is on the newest page.
        final ended = await findFinalizedTicket(
          repository,
          ticketId,
          readOn: () => false,
        );
        if (superseded()) return;
        if (ended != null) _observe(ended);
        // Also asked when that visit was Missed before a recall.
        if (_engine.ending(ticketId) == null) {
          final active = await readActiveTickets(
            repository,
            abandoned: token.future,
          );
          if (superseded()) return;
          final current = active
              .where((ticket) => ticket.ticketId == ticketId)
              .firstOrNull;
          current == null
              ? failure = const ApiFailure(errorCode: 'not_found')
              : _emit(_engine.observeTicket(current));
        }
      } catch (error) {
        // Errors too: nothing thrown here says that the Ticket was kept.
        if (superseded()) return;
        failure = error;
      }
    }
    final settled = _settled(
      ticketId,
      LeaveUnconfirmed(ticket, failure: failure),
    );
    // A list that contradicts the refusal is behind, and says nothing.
    final kept = settled is LeaveUnconfirmed && failure == null && !refused;
    _setLeave(ticketId, kept ? StillInQueue(ticket) : settled);
    _publish();
  }

  /// Requests and reads from before an outage may never answer. The Customer can
  /// check, and an answer that comes after all still counts.
  void _abandonLeaves() {
    for (final status in _leaves.values.toList()) {
      final ticketId = status.ticket.ticketId;
      final reading = _leaveReads.containsKey(ticketId);
      if (status is! Leaving && !reading) continue;
      if (!reading) _unanswered.add(ticketId);
      _setLeave(ticketId, LeaveUnconfirmed(status.ticket));
    }
    _publish();
  }

  /// The Customer has read that service started first.
  void acknowledgeLeave(String ticketId) {
    _setLeave(ticketId, null);
    _publish();
  }

  /// True once for each [setback], so that a later visit to the Ticket does not
  /// repeat it.
  bool takeSetback(LeaveSetback setback) => _shown.add(setback);

  /// Only the Customer's own cancellation, asked for or confirmed, is no news.
  void _setLeave(String ticketId, LeaveStatus? status) {
    _leaveReads.remove(ticketId)?.complete();
    if (status == null) {
      _leaves.remove(ticketId);
    } else {
      _leaves[ticketId] = status;
    }
    if (status == null || status is LeftQueue) _unanswered.remove(ticketId);
    status is Leaving || status is LeftQueue
        ? _engine.recordLeave(ticketId)
        : _engine.withdrawLeave(ticketId);
  }

  LeaveStatus? _settled(String ticketId, LeaveStatus status) => settleLeave(
    status,
    ending: _engine.ending(ticketId),
    serving: _engine.activeTicket(ticketId)?.status == TicketStatus.serving,
    canceledHere: _unanswered.contains(ticketId),
  );

  /// Applies whatever was heard of the Tickets since, in this one place.
  void _settleLeaves() {
    for (final MapEntry(key: ticketId, value: status)
        in _leaves.entries.toList()) {
      final settled = _settled(ticketId, status);
      if (!identical(settled, status)) _setLeave(ticketId, settled);
    }
  }

  /// The server confirmed a join. The active list may not name the Ticket yet,
  /// and must not make it look gone. The reply can also be older than the last
  /// list, so History is asked whether it has ended already.
  void recordJoin(Ticket ticket) {
    if (!ref.mounted) return;
    final ticketId = ticket.ticketId;
    if (_engine.ending(ticketId) != null ||
        _engine.listed.any((listed) => listed.ticketId == ticketId)) {
      return;
    }
    _joined[ticketId] = ticket;
    _publish();
    retry(ticketId);
  }

  /// The pass of a join just confirmed is about to show.
  void prepareReveal(String ticketId) => _reveals.add(ticketId);

  /// True once after [prepareReveal], so that the pass lifts once.
  bool takeReveal(String ticketId) => _reveals.remove(ticketId);

  void markReviewed(String ticketId) {
    if (!ref.mounted) return;
    final added = _reviewed.add(ticketId);
    _engine.markReviewed(ticketId);
    if (added || _engine.ending(ticketId) != null) _publish();
  }

  /// True once for each completion this session saw, so that it is drawn once.
  bool takeCompletion(String ticketId) =>
      (_engine.ending(ticketId)?.ticket.status.isCompleted ?? false) &&
      _drawn.add(ticketId);

  /// Server-supplied `EV-07` closure reason observed for [ticketId], if any.
  QueueCloseReason? closeReason(String ticketId) =>
      _engine.closeReason(ticketId);

  /// Feeds a validated foreground `EV-03`–`EV-07` push payload into
  /// [TurnAlertEngine] so banners/chimes deduplicate with live snapshots and
  /// `EV-07` closure reasons propagate to the Customer's Ticket outcome.
  void handleForegroundPush(PushAlertPayload payload) {
    if (!ref.mounted) return;
    final kind = switch (payload.eventType) {
      PushAlertEventType.turnApproaching => TurnAlertKind.approaching,
      PushAlertEventType.turnCalled => TurnAlertKind.called,
      PushAlertEventType.ticketMissed => TurnAlertKind.missed,
      PushAlertEventType.queuePaused => TurnAlertKind.paused,
      PushAlertEventType.queueClosedCanceled => TurnAlertKind.closed,
    };
    final hadCloseReason = _engine.closeReason(payload.ticketId) != null;
    final alert = _engine.observePushEvent(
      eventId: payload.eventId,
      kind: kind,
      ticketId: payload.ticketId,
      graceExpiresAt: payload.graceExpiresAt,
      sentAt: payload.sentAt,
      now: ref.read(clockProvider).now(),
      closeReason: payload.closeReason,
    );
    if (alert != null) _emit([alert]);
    if (kind == TurnAlertKind.closed &&
        payload.closeReason != null &&
        !hadCloseReason) {
      _publish();
    }
  }

  void _emit(Iterable<TurnAlert> alerts) {
    for (final alert in alerts) {
      final listener = _listener;
      listener == null ? _undelivered.add(alert) : listener.add(alert);
    }
  }

  void _observe(TicketFinalization ending) {
    _joined.remove(ending.ticket.ticketId);
    _emit(
      _engine.observeTicket(
        ending.ticket,
        canceledByClosure: ending.canceledByClosure,
      ),
    );
  }

  void _update(LiveSnapshot<List<Ticket>> snapshot) {
    if (snapshot case CustomerTicketSnapshot(:final finalized)) {
      finalized.forEach(_observe);
    }
    _emit(_engine.observeActive(snapshot.data));
    for (final ticket in _engine.listed) {
      _joined.remove(ticket.ticketId);
      // Whatever was being asked about it is out of date.
      _reading.remove(ticket.ticketId);
      _failures.remove(ticket.ticketId);
      _notFound.remove(ticket.ticketId);
      _recheck.remove(ticket.ticketId);
    }
    _syncSubscriptions();
    _publish();
    // A read begun before this list may answer with old news.
    _joined.keys.forEach(_reading.remove);
    _readUnsettled();
  }

  /// Asks History about everything it has yet to settle. A failure is asked
  /// again by the next fresh snapshot or reconnection.
  void _readUnsettled() {
    for (final ticketId in {
      ..._engine.departed,
      ..._recheck,
      ..._joined.keys,
    }) {
      retry(ticketId);
    }
  }

  void retry(String ticketId) {
    if (_reading.containsKey(ticketId)) return;
    final token = Object();
    _reading[ticketId] = token;
    unawaited(_read(ticketId, token));
  }

  Future<void> _read(String ticketId, Object token) async {
    bool superseded() => !ref.mounted || _reading[ticketId] != token;
    // A Ticket that ended just after joining is on the newest page.
    final justJoined = _joined.containsKey(ticketId);
    try {
      final result = await findFinalizedTicket(
        repository,
        ticketId,
        readOn: () => !justJoined && !superseded(),
      );
      if (superseded()) return;
      _failures.remove(ticketId);
      _recheck.remove(ticketId);
      if (result != null) _observe(result);
      // A missing Ticket says nothing about which terminal status it reached.
      _engine.ending(ticketId) == null
          ? _notFound.add(ticketId)
          : _notFound.remove(ticketId);
    } on Exception catch (error) {
      if (superseded()) return;
      _failures[ticketId] = error;
    }
    _reading.remove(ticketId);
    _publish();
  }

  void _syncSubscriptions() {
    final queueIds = _engine.listed.map((ticket) => ticket.queueId).toSet();
    for (final queueId in queueIds) {
      if (_subscriptions.containsKey(queueId)) continue;
      final key = (repository: repository, queueId: queueId);
      _subscriptions[queueId] = ref.listen(projectionProvider(key), (_, next) {
        if (next case AsyncData(:final value) when !value.isFromCache) {
          _emit(_engine.observeProjection(value.data));
        }
      }, fireImmediately: true);
    }
    for (final queueId in _subscriptions.keys.toList()) {
      if (!queueIds.contains(queueId)) {
        _subscriptions.remove(queueId)!.close();
      }
    }
  }
}
