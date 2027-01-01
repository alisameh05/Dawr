import 'package:dawr/core/domain/push_messaging.dart';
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

  group('Foreground push deduplication and EV-07 closure reason', () {
    test('deduplicates called alert when snapshot arrives first', () {
      final engine = TurnAlertEngine();
      final snapAlerts = engine.observeActive([_called(minute: 1)]).toList();
      expect(snapAlerts.map((a) => a.kind), [TurnAlertKind.called]);

      expect(
        engine.observePushEvent(
          eventId: 'evt-call-1',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(6),
        ),
        isNull,
      );
    });

    test('deduplicates called alert when push arrives first', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);

      final pushAlert = engine.observePushEvent(
        eventId: 'evt-call-1',
        kind: TurnAlertKind.called,
        ticketId: 't1',
        graceExpiresAt: _at(6),
      );
      expect(pushAlert?.kind, TurnAlertKind.called);
      expect(pushAlert?.id, 'push:evt-call-1');
      expect(pushAlert?.ticket.graceExpiresAt, _at(6));

      // Same eventId redelivered.
      expect(
        engine.observePushEvent(
          eventId: 'evt-call-1',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(6),
        ),
        isNull,
      );

      // Matching snapshot arrives after push -> suppressed.
      expect(engine.observeActive([_called(minute: 1)]), isEmpty);
    });

    test('allows a second called alert after a miss and recall', () {
      final engine = TurnAlertEngine();
      expect(engine.observeActive([_called(minute: 1)]), hasLength(1));
      expect(
        engine.observePushEvent(
          eventId: 'evt-call-1',
          kind: TurnAlertKind.called,
          ticketId: 't1',
        ),
        isNull,
      );

      expect(engine.observeTicket(_missed(minute: 4)), hasLength(1));
      expect(
        engine.observePushEvent(
          eventId: 'evt-miss-1',
          kind: TurnAlertKind.missed,
          ticketId: 't1',
        ),
        isNull,
      );

      // Recalled and called a second time.
      expect(engine.observeActive([_called(minute: 5)]), hasLength(1));
      expect(
        engine.observePushEvent(
          eventId: 'evt-call-2',
          kind: TurnAlertKind.called,
          ticketId: 't1',
        ),
        isNull,
      );
    });

    test('re-arms paused dedup after the Queue resumes', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);
      const waitingWithBuffer = ['a1', 'a2', 'a3', 'a4', 't1'];
      expect(
        engine.observeProjection(
          _projection(
            minute: 1,
            waitingTicketIds: waitingWithBuffer,
            status: QueueStatus.paused,
          ),
        ),
        hasLength(1),
      );
      expect(
        engine.observePushEvent(
          eventId: 'evt-pause-1',
          kind: TurnAlertKind.paused,
          ticketId: 't1',
        ),
        isNull,
      );

      // Resume then pause again.
      expect(
        engine.observeProjection(
          _projection(minute: 2, waitingTicketIds: waitingWithBuffer),
        ),
        isEmpty,
      );
      expect(
        engine.observePushEvent(
          eventId: 'evt-pause-2',
          kind: TurnAlertKind.paused,
          ticketId: 't1',
        ),
        isNotNull,
      );
      expect(
        engine.observeProjection(
          _projection(
            minute: 3,
            waitingTicketIds: waitingWithBuffer,
            status: QueueStatus.paused,
          ),
        ),
        isEmpty,
      );
    });

    test('EV-07 push before canceled history preserves closure reason and fires once', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);

      final alert = engine.observePushEvent(
        eventId: 'evt-close-1',
        kind: TurnAlertKind.closed,
        ticketId: 't1',
        closeReason: QueueCloseReason.manualClose,
      );
      expect(alert?.kind, TurnAlertKind.closed);
      expect(engine.closeReason('t1'), QueueCloseReason.manualClose);

      // History returns canceled without closure metadata.
      final snapAlerts = engine
          .observeTicket(_canceled(minute: 2), canceledByClosure: false)
          .toList();
      expect(snapAlerts, isEmpty);
      expect(engine.ending('t1')?.canceledByClosure, isTrue);
      expect(engine.closeReason('t1'), QueueCloseReason.manualClose);
    });

    test('EV-07 push after canceled history upgrades generic cancellation to closed', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);
      expect(
        engine.observeTicket(_canceled(minute: 2), canceledByClosure: false),
        isEmpty,
      );
      expect(engine.ending('t1')?.canceledByClosure, isFalse);

      final alert = engine.observePushEvent(
        eventId: 'evt-close-2',
        kind: TurnAlertKind.closed,
        ticketId: 't1',
        closeReason: QueueCloseReason.midnightReset,
      );
      expect(alert?.kind, TurnAlertKind.closed);
      expect(engine.ending('t1')?.canceledByClosure, isTrue);
      expect(engine.closeReason('t1'), QueueCloseReason.midnightReset);

      // Duplicate EV-07 with another eventId fires nothing.
      expect(
        engine.observePushEvent(
          eventId: 'evt-close-2-dup',
          kind: TurnAlertKind.closed,
          ticketId: 't1',
          closeReason: QueueCloseReason.midnightReset,
        ),
        isNull,
      );
    });

    test(
      'EV-07 push before ticket is loaded defers alert until ticket arrives',
      () {
        final engine = TurnAlertEngine();
        expect(
          engine.observePushEvent(
            eventId: 'evt-close-early',
            kind: TurnAlertKind.closed,
            ticketId: 't1',
            closeReason: QueueCloseReason.midnightReset,
          ),
          isNull,
        );
        expect(engine.closeReason('t1'), QueueCloseReason.midnightReset);

        final snapAlerts = engine
            .observeTicket(_canceled(minute: 2), canceledByClosure: false)
            .toList();
        expect(snapAlerts.map((a) => a.kind), [TurnAlertKind.closed]);
        expect(engine.ending('t1')?.canceledByClosure, isTrue);
      },
    );

    test('deduplicates approaching alert across snapshot and push', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);
      expect(
        engine.observePushEvent(
          eventId: 'evt-approach-1',
          kind: TurnAlertKind.approaching,
          ticketId: 't1',
        ),
        isNotNull,
      );
      expect(
        engine.observeProjection(
          _projection(minute: 1, waitingTicketIds: const ['t1']),
        ),
        isEmpty,
      );
    });

    test('alerts again when a recalled turn arrives without an observed missed state', () {
      final engine = TurnAlertEngine();
      expect(engine.observeActive([_called(minute: 1)]), hasLength(1));

      // Offline during miss + recall: jumps straight to a later calledAt.
      expect(engine.observeActive([_called(minute: 5)]), hasLength(1));

      // Push for the minute-5 call raises no third alert.
      expect(
        engine.observePushEvent(
          eventId: 'evt-call-5',
          kind: TurnAlertKind.called,
          ticketId: 't1',
        ),
        isNull,
      );

      // Same scenario when the second call arrives first by push.
      final engine2 = TurnAlertEngine();
      expect(
        engine2.observeActive([_called(minute: 1, graceExpiresAt: _at(4))]),
        hasLength(1),
      );
      expect(
        engine2.observePushEvent(
          eventId: 'evt-recall-push',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(8),
          now: _at(5),
        ),
        isNotNull,
      );
      expect(
        engine2.observeActive([_called(minute: 5, graceExpiresAt: _at(8))]),
        isEmpty,
      );
    });

    test('drops delayed pushes for states the ticket has already left', () {
      final engine = TurnAlertEngine();
      engine.observeActive([_ticket(TicketStatus.waiting)]);
      expect(engine.observeTicket(_missed(minute: 4)), hasLength(1));

      // Delayed called and missed pushes from before the miss are ignored.
      expect(
        engine.observePushEvent(
          eventId: 'evt-stale-call',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(3),
        ),
        isNull,
      );
      expect(
        engine.observePushEvent(
          eventId: 'evt-stale-miss',
          kind: TurnAlertKind.missed,
          ticketId: 't1',
        ),
        isNull,
      );

      // A genuine recall push (grace expiry strictly after missedAt) still alerts.
      final recall = engine.observePushEvent(
        eventId: 'evt-genuine-recall',
        kind: TurnAlertKind.called,
        ticketId: 't1',
        graceExpiresAt: _at(15),
        now: _at(12),
      );
      expect(recall?.kind, TurnAlertKind.called);
      expect(recall?.ticket.calledAt, _at(12));
      expect(recall?.ticket.graceExpiresAt, _at(15));

      // Serving ticket drops approaching, paused, and called pushes.
      final servingEngine = TurnAlertEngine();
      servingEngine.observeActive([_ticket(TicketStatus.serving)]);
      expect(
        servingEngine.observePushEvent(
          eventId: 'evt-srv-call',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(10),
        ),
        isNull,
      );
      expect(
        servingEngine.observePushEvent(
          eventId: 'evt-srv-approach',
          kind: TurnAlertKind.approaching,
          ticketId: 't1',
        ),
        isNull,
      );
      expect(
        servingEngine.observePushEvent(
          eventId: 'evt-srv-pause',
          kind: TurnAlertKind.paused,
          ticketId: 't1',
        ),
        isNull,
      );
    });

    test('uses sentAt to drop delayed missed, called, and paused pushes', () {
      // Recalled ticket drops a delayed missed push sent before the recall,
      // and still alerts when the recalled call is actually missed later.
      final recallEngine = TurnAlertEngine();
      expect(recallEngine.observeActive([_called(minute: 1)]), hasLength(1));
      expect(recallEngine.observeActive([_called(minute: 5)]), hasLength(1));
      expect(
        recallEngine.observePushEvent(
          eventId: 'evt-old-miss',
          kind: TurnAlertKind.missed,
          ticketId: 't1',
          sentAt: _at(4),
        ),
        isNull,
      );
      expect(recallEngine.observeTicket(_missed(minute: 8)), hasLength(1));

      // Manually skipped ticket known only from History (no graceExpiresAt)
      // drops a delayed called push sent before the skip even if expiry > skip.
      final skipEngine = TurnAlertEngine();
      expect(skipEngine.observeTicket(_missed(minute: 2)), hasLength(1));
      expect(
        skipEngine.observePushEvent(
          eventId: 'evt-old-call',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(10),
          sentAt: _at(1),
        ),
        isNull,
      );

      // Open projection drops a delayed paused push sent before updatedAt.
      final pauseEngine = TurnAlertEngine();
      pauseEngine.observeActive([_ticket(TicketStatus.waiting)]);
      pauseEngine
          .observeProjection(
            _projection(
              minute: 5,
              waitingTicketIds: const ['a1', 'a2', 'a3', 't1'],
            ),
          )
          .toList();
      expect(
        pauseEngine.observePushEvent(
          eventId: 'evt-old-pause',
          kind: TurnAlertKind.paused,
          ticketId: 't1',
          sentAt: _at(3),
        ),
        isNull,
      );
    });

    test(
      'alerts on recall even when grace period was shortened after first call',
      () {
        // Snapshot path.
        final snapEngine = TurnAlertEngine();
        expect(
          snapEngine.observeActive([
            _called(minute: 0, graceExpiresAt: _at(10)),
          ]),
          hasLength(1),
        );
        expect(snapEngine.observeTicket(_missed(minute: 1)), hasLength(1));
        expect(
          snapEngine.observeActive([
            _called(minute: 2, graceExpiresAt: _at(5)),
          ]),
          hasLength(1),
        );

        // Push path.
        final pushEngine = TurnAlertEngine();
        expect(
          pushEngine.observeActive([
            _called(minute: 0, graceExpiresAt: _at(10)),
          ]),
          hasLength(1),
        );
        expect(pushEngine.observeTicket(_missed(minute: 1)), hasLength(1));
        final recallPush = pushEngine.observePushEvent(
          eventId: 'evt-short-recall',
          kind: TurnAlertKind.called,
          ticketId: 't1',
          graceExpiresAt: _at(5),
          sentAt: _at(2),
          now: _at(2),
        );
        expect(recallPush?.kind, TurnAlertKind.called);
      },
    );
  });
}

PublicQueueProjection _projection({
  required int minute,
  required List<String> waitingTicketIds,
  ActiveTicketStatus? activeTicketStatus,
  QueueStatus status = QueueStatus.open,
  int alertThreshold = defaultAlertThreshold,
}) => PublicQueueProjection(
  queueId: 'q1',
  orgId: 'o1',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Queue',
  status: status,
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
  DateTime? graceExpiresAt,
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
  graceExpiresAt: graceExpiresAt,
  finalizedAt: finalizedAt,
);

Ticket _called({
  required int minute,
  DateTime? graceExpiresAt,
  String id = 't1',
  String queueId = 'q1',
}) => _ticket(
  TicketStatus.called,
  id: id,
  queueId: queueId,
  calledAt: _at(minute),
  graceExpiresAt: graceExpiresAt,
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
