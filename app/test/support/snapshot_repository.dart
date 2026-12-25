import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';

/// The signed-in demo Customer whose Tickets these tests drive.
FakeAuthRepository customerAuth(Clock clock, {String? email}) =>
    FakeAuthRepository(
      clock: clock,
      initialUser: AuthUser(uid: 'c1', email: email, lastAuthAt: clock.now()),
      initialProfile: UserAccount(
        uid: 'c1',
        role: AccountRole.customer,
        displayName: 'Nour',
        language: 'en',
        orgId: null,
        memberRole: null,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: clock.now(),
        updatedAt: clock.now(),
      ),
    );

/// An open Queue with three visitors ahead of [ticket].
PublicQueueProjection projectionFor(Ticket ticket) => PublicQueueProjection(
  queueId: ticket.queueId,
  orgId: ticket.orgId,
  orgNameAr: ticket.orgNameAr,
  orgNameEn: ticket.orgNameEn,
  queueNameAr: ticket.queueNameAr,
  queueNameEn: ticket.queueNameEn,
  status: QueueStatus.open,
  sessionId: ticket.sessionId,
  effectiveAvgServiceMinutes: 5,
  capacityCap: 100,
  countedSessionTickets: 4,
  waitingTicketIds: [
    'ahead_1',
    'ahead_2',
    'ahead_3',
    if (ticket.status == TicketStatus.waiting) ticket.ticketId,
  ],
  nowServingNumber: ticket.status == TicketStatus.called
      ? ticket.ticketNumber
      : null,
  activeTicketStatus: ticket.status == TicketStatus.called
      ? ActiveTicketStatus.called
      : null,
  updatedAt: ticket.calledAt ?? ticket.joinedAt,
);

/// Serves hand-written snapshots over a fake, so a test can dictate what each
/// live read reports and when.
final class SnapshotRepository implements CustomerTicketRepository {
  SnapshotRepository(
    this._delegate, {
    required LiveSnapshot<List<Ticket>> tickets,
    required LiveSnapshot<PublicQueueProjection> projection,
    this.delegateTickets = false,
    this.silentTickets = false,
    this.silentProjection = false,
    this.historyGate,
    this.cancelGate,
  }) : tickets = Replay(tickets),
       projection = Replay(projection);

  final CustomerTicketRepository _delegate;
  final bool delegateTickets;

  /// The active read never answers, as with nothing cached and no network.
  final bool silentTickets;

  /// The same for every Queue projection.
  final bool silentProjection;
  Future<void>? historyGate;
  final Future<void>? cancelGate;
  final Replay<LiveSnapshot<List<Ticket>>> tickets;
  final Replay<LiveSnapshot<PublicQueueProjection>> projection;
  int joins = 0;
  int historyReads = 0;

  /// Thrown by History reads while set.
  ApiFailure? historyFailure;

  /// Served instead of the fake's History while set, for endings it cannot
  /// produce.
  TicketHistoryPage? history;
  int cancels = 0;
  int? threshold;
  bool failNextThreshold = false;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      silentTickets
      ? StreamController<LiveSnapshot<List<Ticket>>>().stream
      : delegateTickets
      ? _delegate.watchCustomerActiveTickets()
      : tickets.watch();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => silentProjection
      ? StreamController<LiveSnapshot<PublicQueueProjection>>().stream
      : projection.watch();

  @override
  Future<Ticket> joinQueue(String codeOrUrl) {
    joins++;
    return _delegate.joinQueue(codeOrUrl);
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) async {
    cancels++;
    await cancelGate;
    return _delegate.cancelTicket(ticketId);
  }

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    historyReads++;
    await historyGate;
    if (historyFailure case final failure?) throw failure;
    if (history case final page?) return page;
    return _delegate.listCustomerTicketHistory(
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    );
  }

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _delegate.lookupQueue(codeOrUrl);

  @override
  Future<int> readAlertThreshold(String queueId) async {
    if (failNextThreshold) {
      failNextThreshold = false;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    return threshold ?? await _delegate.readAlertThreshold(queueId);
  }

  Future<void> close() async {
    await Future.wait([tickets.close(), projection.close()]);
  }
}

final class Replay<T> {
  Replay(this._value);

  T _value;
  var _changes = StreamController<T>.broadcast();
  int subscriptions = 0;

  /// The listeners that have not canceled.
  int listening = 0;
  bool failNextSubscription = false;

  /// Thrown by every new subscription while set.
  ApiFailure? subscriptionFailure;
  bool closeNextSubscription = false;

  void disconnect() {
    unawaited(_changes.close());
    _changes = StreamController<T>.broadcast();
  }

  void fail(Object failure) => _changes.addError(failure);

  /// What the next subscription starts with. Those already open hear nothing,
  /// as when a live read is behind the server.
  void seed(T value) => _value = value;

  void set(T value) {
    _value = value;
    _changes.add(value);
  }

  Stream<T> watch() => Stream.multi((listener) {
    listening++;
    final source = _events().listen(
      listener.addSync,
      onError: listener.addErrorSync,
      onDone: listener.closeSync,
    );
    listener.onCancel = () {
      listening--;
      // Not handed on: under fake async it can hold back the done event.
      unawaited(source.cancel());
    };
  });

  Stream<T> _events() async* {
    subscriptions++;
    if (subscriptionFailure case final failure?) throw failure;
    if (failNextSubscription) {
      failNextSubscription = false;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    if (closeNextSubscription) {
      closeNextSubscription = false;
      return;
    }
    final changes = _changes.stream;
    yield _value;
    yield* changes;
  }

  Future<void> close() => _changes.close();
}

final class TestConnectivity implements ConnectivitySource {
  final _changes = StreamController<bool>.broadcast();
  bool _online = true;

  set online(bool value) {
    _online = value;
    _changes.add(value);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
    controller.add(_online);
  });

  Future<void> close() => _changes.close();
}

/// Gives every active Ticket the same [number], as two Queues with one prefix
/// would.
final class RenumberedRepository implements CustomerTicketRepository {
  RenumberedRepository(this._delegate, this.number);

  final CustomerTicketRepository _delegate;
  final String number;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _delegate.watchCustomerActiveTickets().map(
        (snapshot) => LiveSnapshot.server([
          for (final ticket in snapshot.data) _renumbered(ticket),
        ]),
      );

  Ticket _renumbered(Ticket ticket) => Ticket(
    ticketId: ticket.ticketId,
    queueId: ticket.queueId,
    orgId: ticket.orgId,
    sessionId: ticket.sessionId,
    orgNameAr: ticket.orgNameAr,
    orgNameEn: ticket.orgNameEn,
    queueNameAr: ticket.queueNameAr,
    queueNameEn: ticket.queueNameEn,
    ticketNumber: number,
    sequenceNumber: ticket.sequenceNumber,
    isWalkIn: ticket.isWalkIn,
    customerUid: ticket.customerUid,
    displayLabel: ticket.displayLabel,
    status: ticket.status,
    joinedAt: ticket.joinedAt,
    calledAt: ticket.calledAt,
    graceExpiresAt: ticket.graceExpiresAt,
  );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _delegate.watchPublicQueueProjection(queueId);

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _delegate.lookupQueue(codeOrUrl);

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => _delegate.joinQueue(codeOrUrl);

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      _delegate.cancelTicket(ticketId);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _delegate.readAlertThreshold(queueId);

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) => _delegate.listCustomerTicketHistory(
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );
}
