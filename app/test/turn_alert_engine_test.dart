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

  group('An ending owes Home a card', () {
    List<String> cards(TurnAlertEngine engine) => [
      for (final card in engine.cards) card.ticket.ticketId,
    ];

    test('once per ending, newest first', () {
      final engine = TurnAlertEngine();
      engine.observeActive([
        _called(minute: 1),
        _called(minute: 1, id: 't2', queueId: 'q2'),
      ]);
      expect(cards(engine), isEmpty);

      engine.observeTicket(_missed(minute: 5, id: 't2', queueId: 'q2'));
      engine.observeTicket(_missed(minute: 4));
      expect(cards(engine), ['t2', 't1']);

      engine.dismissCard('t1');
      // The same answer, as History gives it again after an outage.
      engine.observeTicket(_missed(minute: 4));
      expect(cards(engine), ['t2']);
      expect(engine.ending('t1')?.ticket.status, TicketStatus.missed);
    });

    test('again when a recalled Ticket ends again, dismissed or not', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeTicket(_missed(minute: 4));
      engine.dismissCard('t1');
      engine.observeActive([_called(minute: 5)]);
      expect(cards(engine), isEmpty);
      expect(engine.ending('t1'), isNull);

      engine.observeTicket(_missed(minute: 8));
      expect(cards(engine), ['t1']);
      engine.observeActive([_called(minute: 9)]);
      expect(cards(engine), isEmpty);
    });

    test('until a newer visit to the same Queue is active', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeTicket(_missed(minute: 4));
      engine.observeActive([_called(minute: 5, id: 't2')]);
      expect(cards(engine), isEmpty);

      // Still not once that newer visit has ended.
      engine.observeTicket(_missed(minute: 8, id: 't2'));
      expect(cards(engine), ['t2']);
    });

    test('not for an outcome that arrives after a newer visit', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeActive([_called(minute: 5, id: 't2')]);
      expect(engine.departed, ['t1']);
      expect(engine.unexplained, isEmpty);

      engine.observeActive([]);
      engine.observeTicket(_missed(minute: 4));
      expect(cards(engine), isEmpty);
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
          expect(cards(engine), isEmpty, reason: 'heard first: $heardFirst');
          expect(engine.ending('t1')?.ticket.status, TicketStatus.canceled);
        }
      },
    );

    test('a departure stays unexplained until something says how it ended', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_called(minute: 1)]);
      engine.observeActive([]);
      expect(engine.departed, ['t1']);
      expect(engine.unexplained, ['t1']);
      expect(engine.ending('t1'), isNull);
      expect(cards(engine), isEmpty);

      // A History page read before the call cannot explain it.
      engine.observeTicket(_ticket(TicketStatus.waiting));
      expect(engine.unexplained, ['t1']);

      engine.observeTicket(_missed(minute: 4));
      expect(engine.departed, isEmpty);
      expect(cards(engine), ['t1']);
    });
  });

  test('A completion is drawn once, and only if this session saw it', () {
    final engine = TurnAlertEngine();
    engine.observeActive([_called(minute: 1)]);
    expect(engine.takeCompletion('t1'), isFalse);
    engine.observeTicket(_ticket(TicketStatus.completed, finalizedAt: _at(6)));
    expect(engine.takeCompletion('t1'), isTrue);
    expect(engine.takeCompletion('t1'), isFalse);
    expect(engine.takeCompletion('unseen'), isFalse);
  });
}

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
