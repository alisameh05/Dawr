import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final waiting = _ticket(TicketStatus.waiting);
  final canceled = _ticket(TicketStatus.canceled);
  final TicketFinalization own = (ticket: canceled, canceledByClosure: false);
  final TicketFinalization closed = (ticket: canceled, canceledByClosure: true);
  final TicketFinalization missed = (
    ticket: _ticket(TicketStatus.missed),
    canceledByClosure: false,
  );

  LeaveStatus? settle(
    LeaveStatus status, {
    TicketFinalization? ending,
    bool serving = false,
    bool canceledHere = true,
  }) => settleLeave(
    status,
    ending: ending,
    serving: serving,
    canceledHere: canceledHere,
  );

  test('nothing heard changes nothing', () {
    for (final status in [
      Leaving(waiting),
      LeaveUnconfirmed(waiting),
      ServiceStartedFirst(waiting),
      StillInQueue(waiting),
      LeaveRefused(waiting, const ApiFailure(errorCode: 'conflict_retry')),
    ]) {
      expect(settle(status), same(status));
    }
  });

  test('service that started replaces a leave not yet answered', () {
    for (final status in [Leaving(waiting), LeaveUnconfirmed(waiting)]) {
      expect(settle(status, serving: true), isA<ServiceStartedFirst>());
    }
    // The Ticket already says it to a Customer told they are in the Queue.
    for (final status in [
      StillInQueue(waiting),
      LeaveRefused(waiting, const ApiFailure(errorCode: 'conflict_retry')),
    ]) {
      expect(settle(status, serving: true), isNull);
    }
  });

  test('a cancellation the venue did not make completes an unanswered one', () {
    for (final status in [
      LeaveUnconfirmed(waiting),
      StillInQueue(waiting),
      LeaveRefused(waiting, const ApiFailure(errorCode: 'conflict_retry')),
    ]) {
      expect(
        settle(status, ending: own),
        isA<LeftQueue>().having(
          (left) => left.cooldownUntil,
          'cooldownUntil',
          DateTime.utc(2026, 1, 1, 12, 15),
        ),
      );
      expect(settle(status, ending: closed), isNull);
      expect(settle(status, ending: missed), isNull);
      // Every request was answered, so this one was made elsewhere.
      expect(settle(status, ending: own, canceledHere: false), isNull);
    }
  });

  test('an ending waits for the reply of a pending one', () {
    final leaving = Leaving(waiting);
    for (final ending in [own, closed, missed]) {
      expect(settle(leaving, ending: ending), same(leaving));
    }
  });

  test('an ending speaks for itself once service started', () {
    expect(settle(ServiceStartedFirst(waiting), ending: own), isNull);
  });

  test('a receipt stays', () {
    final left = LeftQueue(canceled, cooldownUntil: DateTime.utc(2026));
    expect(settle(left, ending: own), same(left));
  });
}

Ticket _ticket(TicketStatus status) => Ticket(
  ticketId: 't1',
  queueId: 'q1',
  orgId: 'o1',
  sessionId: 's1',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Queue',
  ticketNumber: 'A-001',
  sequenceNumber: 1,
  isWalkIn: false,
  customerUid: 'c1',
  displayLabel: 'Nour',
  status: status,
  joinedAt: DateTime.utc(2026, 1, 1, 12),
  finalizedAt: status.isActive ? null : DateTime.utc(2026, 1, 1, 12, 10),
);
