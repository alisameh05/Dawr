import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/turn_alert_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Called again', () {
    test('is a call that follows a miss seen in this session', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      expect(engine.calledAgain('t1'), isFalse);

      engine.observeTicket(_missed(minute: 4));
      expect(engine.calledAgain('t1'), isFalse);

      engine.observeActive([_called(minute: 5)]);
      expect(engine.calledAgain('t1'), isTrue);
    });

    test('is not known for a Ticket first seen Missed or recalled', () {
      final engine = TurnAlertEngine();
      engine.observeTicket(_missed(minute: 4));
      engine.observeActive([_called(minute: 5)]);
      expect(engine.calledAgain('t1'), isFalse);
    });

    test('is not known for a miss and recall that nobody observed', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeActive([_called(minute: 9)]);
      expect(engine.calledAgain('t1'), isFalse);
    });
  });

  group('An ending waits to be acknowledged', () {
    List<String> unacknowledged(TurnAlertEngine engine) => [
      for (final ending in engine.unacknowledged) ending.ticket.ticketId,
    ];

    test('once per ending, newest first', () {
      final engine = TurnAlertEngine();
      engine.observeActive([
        _called(minute: 1),
        _called(minute: 1, id: 't2', queueId: 'q2'),
      ]);
      expect(unacknowledged(engine), isEmpty);

      engine.observeTicket(_missed(minute: 5, id: 't2', queueId: 'q2'));
      engine.observeTicket(_missed(minute: 4));
      expect(unacknowledged(engine), ['t2', 't1']);

      engine.acknowledge('t1');
      // The same answer, as History gives it again after an outage.
      engine.observeTicket(_missed(minute: 4));
      expect(unacknowledged(engine), ['t2']);
      expect(engine.ending('t1')?.ticket.status, TicketStatus.missed);
    });

    test('again when a recalled Ticket ends again, dismissed or not', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeTicket(_missed(minute: 4));
      engine.acknowledge('t1');
      engine.observeActive([_called(minute: 5)]);
      expect(unacknowledged(engine), isEmpty);
      expect(engine.ending('t1'), isNull);

      engine.observeTicket(_missed(minute: 8));
      expect(unacknowledged(engine), ['t1']);
      engine.observeActive([_called(minute: 9)]);
      expect(unacknowledged(engine), isEmpty);
    });

    test('whatever newer visit to the same Queue is active', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeTicket(_missed(minute: 4));
      engine.observeActive([_called(minute: 5, id: 't2')]);
      expect(unacknowledged(engine), ['t1']);

      engine.observeTicket(_missed(minute: 8, id: 't2'));
      expect(unacknowledged(engine), ['t2', 't1']);
    });

    test('even when its outcome arrives after a newer visit', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeActive([_called(minute: 5, id: 't2')]);
      expect(_ids(engine.unexplained), ['t1']);

      engine.observeTicket(_missed(minute: 4));
      expect(unacknowledged(engine), ['t1']);
    });

    test(
      'not for the Customer’s own cancellation, whichever is heard first',
      () {
        for (final heardFirst in [true, false]) {
          final engine = TurnAlertEngine();
          engine.observeActive([_called(minute: 1)]);
          if (heardFirst) engine.observeTicket(_canceled(minute: 2));
          engine.recordLeave('t1');
          if (!heardFirst) {
            engine.observeActive([]);
            expect(engine.unexplained, isEmpty);
            engine.observeTicket(_canceled(minute: 2));
          }
          expect(
            unacknowledged(engine),
            isEmpty,
            reason: 'heard first: $heardFirst',
          );
          expect(engine.ending('t1')?.ticket.status, TicketStatus.canceled);
        }
      },
    );

    test('once, in its order, when a leave turns out not to have happened', () {
      final engine = TurnAlertEngine();
      engine.observeActive([
        _called(minute: 1),
        _called(minute: 1, id: 't2', queueId: 'q2'),
      ]);
      engine.recordLeave('t1');
      engine.observeTicket(_missed(minute: 4));
      engine.observeTicket(_missed(minute: 5, id: 't2', queueId: 'q2'));
      expect(unacknowledged(engine), ['t2']);

      engine.withdrawLeave('t1');
      engine.withdrawLeave('t1');
      expect(unacknowledged(engine), ['t2', 't1']);

      engine.acknowledge('t1');
      engine.recordLeave('t1');
      engine.withdrawLeave('t1');
      expect(unacknowledged(engine), ['t2']);
    });

    test('when it is heard after the leave was withdrawn', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.recordLeave('t1');
      engine.observeActive([]);
      expect(engine.unexplained, isEmpty);

      engine.withdrawLeave('t1');
      expect(_ids(engine.unexplained), ['t1']);
      expect(unacknowledged(engine), isEmpty);
      engine.observeTicket(_missed(minute: 4));
      expect(unacknowledged(engine), ['t1']);
    });

    test('not for a miss that a recall undid while leaving', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.recordLeave('t1');
      engine.observeTicket(_missed(minute: 4));
      engine.observeActive([_called(minute: 5)]);
      engine.withdrawLeave('t1');
      expect(unacknowledged(engine), isEmpty);
    });

    test('a departure stays unexplained until something says how it ended', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeActive([]);
      expect(engine.departed, ['t1']);
      expect(_ids(engine.unexplained), ['t1']);
      expect(engine.ending('t1'), isNull);
      expect(unacknowledged(engine), isEmpty);

      // A History page read before the call cannot explain it.
      engine.observeTicket(_ticket(TicketStatus.waiting));
      expect(_ids(engine.unexplained), ['t1']);

      engine.observeTicket(_missed(minute: 4));
      expect(engine.departed, isEmpty);
      expect(unacknowledged(engine), ['t1']);
    });
  });

  group('Approaching-turn alert from projection threshold', () {
    test(
      'fires directly from projection alertThreshold without a separate read',
      () {
        final engine = TurnAlertEngine();
        engine.observeActive([_ticket(TicketStatus.waiting)]);

        // Three waiting ahead: above default threshold (2) -> no alert.
        expect(
          engine.observeProjection(
            _projection(
              minute: 1,
              waitingTicketIds: const ['a1', 'a2', 'a3', 't1'],
              alertThreshold: 2,
            ),
          ),
          isEmpty,
        );

        // Admin raises alertThreshold to 3 -> approaching alert fires directly.
        final alerts = engine
            .observeProjection(
              _projection(
                minute: 2,
                waitingTicketIds: const ['a1', 'a2', 'a3', 't1'],
                alertThreshold: 3,
              ),
            )
            .toList();
        expect(alerts.map((alert) => alert.kind), [TurnAlertKind.approaching]);
        expect(alerts.single.ticket.ticketId, 't1');
      },
    );

    test('does not fire when ahead exceeds projection alertThreshold', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);

      // Two ahead (one active + one waiting) with threshold 1 -> no alert.
      final alerts = engine
          .observeProjection(
            _projection(
              minute: 1,
              waitingTicketIds: const ['a1', 't1'],
              activeTicketStatus: ActiveTicketStatus.serving,
              alertThreshold: 1,
            ),
          )
          .toList();
      expect(alerts, isEmpty);
    });
  });
}

PublicQueueProjection _projection({
  required int minute,
  required List<String> waitingTicketIds,
  ActiveTicketStatus? activeTicketStatus,
  int alertThreshold = defaultAlertThreshold,
}) => PublicQueueProjection(
  queueId: 'q1',
  orgId: 'o1',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Queue',
  status: QueueStatus.open,
  sessionId: 's1',
  effectiveAvgServiceMinutes: 5,
  alertThreshold: alertThreshold,
  capacityCap: null,
  countedSessionTickets: waitingTicketIds.length,
  waitingTicketIds: waitingTicketIds,
  nowServingNumber: activeTicketStatus == null ? null : 'A-000',
  activeTicketStatus: activeTicketStatus,
  updatedAt: _at(minute),
);

List<String> _ids(Iterable<Ticket> tickets) => [
  for (final ticket in tickets) ticket.ticketId,
];

DateTime _at(int minute) => DateTime.utc(2026, 1, 1, 12, minute);

Ticket _ticket(
  TicketStatus status, {
  String id = 't1',
  String queueId = 'q1',
  DateTime? calledAt,
  DateTime? finalizedAt,
}) => Ticket(
  ticketId: id,
  queueId: queueId,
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
  joinedAt: _at(0),
  calledAt: calledAt,
  finalizedAt: finalizedAt,
);

Ticket _called({
  required int minute,
  String id = 't1',
  String queueId = 'q1',
}) => _ticket(
  TicketStatus.called,
  id: id,
  queueId: queueId,
  calledAt: _at(minute),
);

Ticket _canceled({required int minute}) =>
    _ticket(TicketStatus.canceled, finalizedAt: _at(minute));

Ticket _missed({
  required int minute,
  String id = 't1',
  String queueId = 'q1',
}) => _ticket(
  TicketStatus.missed,
  id: id,
  queueId: queueId,
  finalizedAt: _at(minute),
);
