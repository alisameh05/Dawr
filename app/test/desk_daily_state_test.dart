import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/desk_daily_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = DateTime.utc(2026, 12, 20, 12, 0, 0);

  QueueConfig makeQueue({
    String queueId = 'que_1',
    QueueStatus status = QueueStatus.open,
    DateTime? updatedAt,
  }) => QueueConfig(
    queueId: queueId,
    orgId: 'org_1',
    nameAr: 'شباك',
    nameEn: 'Desk',
    prefix: 'A',
    fallbackCode: 'ABC234',
    qrUrl: 'https://dawr.app/q/ABC234',
    status: status,
    archived: false,
    defaultServiceMinutes: 5,
    alertThreshold: 3,
    graceTimerMinutes: 3,
    capacityCap: null,
    effectiveAvgServiceMinutes: 5,
    currentSessionId: 'ses_1',
    createdAt: base,
    updatedAt: updatedAt ?? base,
  );

  Ticket makeTicket({
    required String id,
    required String number,
    required TicketStatus status,
    DateTime? calledAt,
    DateTime? graceExpiresAt,
    DateTime? servingStartedAt,
    DateTime? finalizedAt,
  }) => Ticket(
    ticketId: id,
    queueId: 'que_1',
    orgId: 'org_1',
    sessionId: 'ses_1',
    orgNameAr: 'منشأة',
    orgNameEn: 'Venue',
    queueNameAr: 'شباك',
    queueNameEn: 'Desk',
    ticketNumber: number,
    sequenceNumber: 1,
    isWalkIn: false,
    customerUid: 'cust_1',
    displayLabel: 'Nour',
    status: status,
    joinedAt: base.subtract(const Duration(minutes: 10)),
    calledAt: calledAt,
    graceExpiresAt: graceExpiresAt,
    servingStartedAt: servingStartedAt,
    finalizedAt: finalizedAt,
  );

  group('detectTicketLeftDesk', () {
    test('row 1: Called ticket now Missed reports graceExpiredMissed', () {
      final called = makeTicket(
        id: 'tkt_1',
        number: 'A-001',
        status: TicketStatus.called,
        calledAt: base,
      );
      final missed = makeTicket(
        id: 'tkt_1',
        number: 'A-001',
        status: TicketStatus.missed,
        calledAt: base,
        finalizedAt: base.add(const Duration(minutes: 3)),
      );
      final event = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: called,
          waitingCount: 1,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: [missed],
        todayCairo: '2026-12-20',
        now: base.add(const Duration(minutes: 3)),
        locallyActedTicketIds: const {},
      );
      expect(
        event,
        TicketLeftDeskEvent(
          eventKey: 'missed:tkt_1:${base.microsecondsSinceEpoch}',
          reason: TicketLeftDeskReason.graceExpiredMissed,
          ticketNumber: 'A-001',
        ),
      );
    });

    test('early Skip before Grace expiry reports markedMissedElsewhere instead of Grace expiry', () {
      final called = makeTicket(
        id: 'tkt_early',
        number: 'A-001',
        status: TicketStatus.called,
        calledAt: base,
        graceExpiresAt: base.add(const Duration(minutes: 3)),
      );
      final missedEarly = makeTicket(
        id: 'tkt_early',
        number: 'A-001',
        status: TicketStatus.missed,
        calledAt: base,
        finalizedAt: base.add(const Duration(seconds: 30)),
      );
      final event = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: called,
          waitingCount: 1,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: [missedEarly],
        todayCairo: '2026-12-20',
        now: base.add(const Duration(seconds: 30)),
        locallyActedTicketIds: const {},
      );
      expect(
        event,
        TicketLeftDeskEvent(
          eventKey: 'missed_early:tkt_early:${base.microsecondsSinceEpoch}',
          reason: TicketLeftDeskReason.markedMissedElsewhere,
          ticketNumber: 'A-001',
        ),
      );
    });

    test('second Grace expiry after recall produces a new eventKey', () {
      final firstCallAt = base;
      final secondCallAt = base.add(const Duration(minutes: 5));
      final firstEvent = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: makeTicket(
            id: 'tkt_r',
            number: 'A-001',
            status: TicketStatus.called,
            calledAt: firstCallAt,
            graceExpiresAt: firstCallAt.add(const Duration(minutes: 3)),
          ),
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: [
          makeTicket(
            id: 'tkt_r',
            number: 'A-001',
            status: TicketStatus.missed,
            calledAt: firstCallAt,
            finalizedAt: firstCallAt.add(const Duration(minutes: 3)),
          ),
        ],
        todayCairo: '2026-12-20',
        now: firstCallAt.add(const Duration(minutes: 3)),
        locallyActedTicketIds: const {},
      );
      final secondEvent = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: makeTicket(
            id: 'tkt_r',
            number: 'A-001',
            status: TicketStatus.called,
            calledAt: secondCallAt,
            graceExpiresAt: secondCallAt.add(const Duration(minutes: 3)),
          ),
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: [
          makeTicket(
            id: 'tkt_r',
            number: 'A-001',
            status: TicketStatus.missed,
            calledAt: secondCallAt,
            finalizedAt: secondCallAt.add(const Duration(minutes: 3)),
          ),
        ],
        todayCairo: '2026-12-20',
        now: secondCallAt.add(const Duration(minutes: 3)),
        locallyActedTicketIds: const {},
      );
      expect(secondEvent?.eventKey, isNot(firstEvent?.eventKey));
    });

    test('row 2: Called ticket gone reports calledGone', () {
      final called = makeTicket(
        id: 'tkt_2',
        number: 'A-002',
        status: TicketStatus.called,
        calledAt: base,
      );
      final event = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: called,
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: const [],
        todayCairo: '2026-12-20',
        now: base.add(const Duration(minutes: 1)),
        locallyActedTicketIds: const {},
      );
      expect(
        event,
        TicketLeftDeskEvent(
          eventKey: 'called_gone:tkt_2:${base.microsecondsSinceEpoch}',
          reason: TicketLeftDeskReason.calledGone,
          ticketNumber: 'A-002',
        ),
      );
    });

    test('row 3: Serving ticket gone at or after 4 hours reports autoClosedFourHourLimit', () {
      final serving = makeTicket(
        id: 'tkt_3',
        number: 'A-003',
        status: TicketStatus.serving,
        calledAt: base.subtract(const Duration(minutes: 1)),
        servingStartedAt: base,
      );
      final exactBoundary = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: serving,
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: const [],
        todayCairo: '2026-12-20',
        now: base.add(const Duration(hours: 4)),
        locallyActedTicketIds: const {},
      );
      expect(
        exactBoundary,
        TicketLeftDeskEvent(
          eventKey: 'auto_closed:tkt_3:${base.microsecondsSinceEpoch}',
          reason: TicketLeftDeskReason.autoClosedFourHourLimit,
          ticketNumber: 'A-003',
        ),
      );
    });

    test('row 4: Closed Queue with changed Cairo date reports dailyReset (ahead of auto-close)', () {
      final serving = makeTicket(
        id: 'tkt_4',
        number: 'A-004',
        status: TicketStatus.serving,
        calledAt: base,
        servingStartedAt: base,
      );
      final fromServing = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: serving,
          waitingCount: 2,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(status: QueueStatus.closed),
        currentTickets: const [],
        todayCairo: '2026-12-21',
        now: base.add(const Duration(hours: 10)),
        locallyActedTicketIds: const {},
      );
      expect(
        fromServing,
        const TicketLeftDeskEvent(
          eventKey: 'daily_reset:que_1:2026-12-21',
          reason: TicketLeftDeskReason.dailyReset,
        ),
      );

      final fromEmptyOpen = detectTicketLeftDesk(
        previous: const DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: null,
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(status: QueueStatus.closed),
        currentTickets: const [],
        todayCairo: '2026-12-21',
        now: base.add(const Duration(hours: 10)),
        locallyActedTicketIds: const {},
      );
      expect(fromEmptyOpen?.reason, TicketLeftDeskReason.dailyReset);

      final alreadyClosedYesterday = detectTicketLeftDesk(
        previous: const DeskTicketSnapshot(
          queueStatus: QueueStatus.closed,
          active: null,
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(status: QueueStatus.closed),
        currentTickets: const [],
        todayCairo: '2026-12-21',
        now: base.add(const Duration(hours: 10)),
        locallyActedTicketIds: const {},
      );
      expect(alreadyClosedYesterday, isNull);
    });

    test('row 4: Closed Queue with updatedAt past Cairo midnight reports dailyReset even with slow phone clock (AIR-154-010)', () {
      final serverAfterMidnight = DateTime.utc(2026, 12, 20, 22, 1);
      final closedQueue = makeQueue(
        status: QueueStatus.closed,
        updatedAt: serverAfterMidnight,
      );
      final called = makeTicket(
        id: 'tkt_slow_called',
        number: 'A-001',
        status: TicketStatus.called,
        calledAt: base,
        graceExpiresAt: base.add(const Duration(minutes: 3)),
      );
      final serving = makeTicket(
        id: 'tkt_slow_serving',
        number: 'A-002',
        status: TicketStatus.serving,
        calledAt: base,
        servingStartedAt: base,
      );
      for (final snapshot in [
        const DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: null,
          waitingCount: 0,
          cairoDate: '2026-12-20',
          sessionId: 'ses_1',
        ),
        DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: called,
          waitingCount: 0,
          cairoDate: '2026-12-20',
          sessionId: 'ses_1',
        ),
        DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: serving,
          waitingCount: 0,
          cairoDate: '2026-12-20',
          sessionId: 'ses_1',
        ),
      ]) {
        final event = detectTicketLeftDesk(
          previous: snapshot,
          queue: closedQueue,
          currentTickets: const [],
          todayCairo: '2026-12-20',
          now: DateTime.utc(2026, 12, 20, 21, 55),
          locallyActedTicketIds: const {},
        );
        expect(
          event,
          const TicketLeftDeskEvent(
            eventKey: 'daily_reset:que_1:2026-12-21',
            reason: TicketLeftDeskReason.dailyReset,
          ),
        );
      }
    });

    test('row 5: Serving ticket gone before 4 hours reports servingFinishedElsewhere', () {
      final serving = makeTicket(
        id: 'tkt_5',
        number: 'A-005',
        status: TicketStatus.serving,
        calledAt: base,
        servingStartedAt: base,
      );
      final event = detectTicketLeftDesk(
        previous: DeskTicketSnapshot(
          queueStatus: QueueStatus.open,
          active: serving,
          waitingCount: 0,
          cairoDate: '2026-12-20',
        ),
        queue: makeQueue(),
        currentTickets: const [],
        todayCairo: '2026-12-20',
        now: base.add(const Duration(hours: 3, minutes: 59, seconds: 59)),
        locallyActedTicketIds: const {},
      );
      expect(
        event,
        TicketLeftDeskEvent(
          eventKey: 'finished_elsewhere:tkt_5:${base.microsecondsSinceEpoch}',
          reason: TicketLeftDeskReason.servingFinishedElsewhere,
          ticketNumber: 'A-005',
        ),
      );
    });

    test('suppresses local actions and same-ticket status transitions', () {
      final called = makeTicket(
        id: 'tkt_6',
        number: 'A-006',
        status: TicketStatus.called,
        calledAt: base,
      );
      final serving = makeTicket(
        id: 'tkt_6',
        number: 'A-006',
        status: TicketStatus.serving,
        calledAt: base,
        servingStartedAt: base.add(const Duration(seconds: 20)),
      );
      expect(
        detectTicketLeftDesk(
          previous: DeskTicketSnapshot(
            queueStatus: QueueStatus.open,
            active: called,
            waitingCount: 0,
            cairoDate: '2026-12-20',
          ),
          queue: makeQueue(),
          currentTickets: [serving],
          todayCairo: '2026-12-20',
          now: base.add(const Duration(seconds: 20)),
          locallyActedTicketIds: const {},
        ),
        isNull,
      );
      expect(
        detectTicketLeftDesk(
          previous: DeskTicketSnapshot(
            queueStatus: QueueStatus.open,
            active: called,
            waitingCount: 0,
            cairoDate: '2026-12-20',
          ),
          queue: makeQueue(),
          currentTickets: const [],
          todayCairo: '2026-12-20',
          now: base.add(const Duration(minutes: 1)),
          locallyActedTicketIds: const {'tkt_6'},
        ),
        isNull,
      );
    });
  });

  group('findActiveTicket', () {
    test(
      'returns the called or serving ticket, ignoring waiting and missed',
      () {
        final waiting = makeTicket(
          id: 'tkt_w',
          number: 'A-001',
          status: TicketStatus.waiting,
        );
        final missed = makeTicket(
          id: 'tkt_m',
          number: 'A-002',
          status: TicketStatus.missed,
          calledAt: base,
        );
        final called = makeTicket(
          id: 'tkt_c',
          number: 'A-003',
          status: TicketStatus.called,
          calledAt: base,
        );
        expect(findActiveTicket([waiting, missed]), isNull);
        expect(findActiveTicket([waiting, missed, called]), called);
      },
    );
  });
}
