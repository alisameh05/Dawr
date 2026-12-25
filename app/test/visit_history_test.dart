import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/visit_history.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/features/customer_ticket/presentation/visit_history_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Ticket visit(
    String id, {
    required TicketStatus status,
    required DateTime finalizedAt,
    int? waitDurationSeconds,
  }) => Ticket(
    ticketId: id,
    queueId: 'que_1',
    orgId: 'org_1',
    sessionId: 'ses_1',
    orgNameAr: null,
    orgNameEn: 'Venue',
    queueNameAr: null,
    queueNameEn: 'Desk',
    ticketNumber: 'A-001',
    sequenceNumber: 1,
    isWalkIn: false,
    customerUid: 'c1',
    displayLabel: 'Nour',
    status: status,
    joinedAt: finalizedAt.subtract(const Duration(minutes: 10)),
    completedAt: status.isCompleted ? finalizedAt : null,
    finalizedAt: finalizedAt,
    waitDurationSeconds: waitDurationSeconds,
  );

  group('visitWaitMinutes', () {
    test('returns whole minutes with minimum 1 only when served', () {
      final at = DateTime.utc(2026, 12, 20, 12);
      expect(
        visitWaitMinutes(
          visit(
            't1',
            status: TicketStatus.completed,
            finalizedAt: at,
            waitDurationSeconds: 0,
          ),
        ),
        1,
      );
      expect(
        visitWaitMinutes(
          visit(
            't2',
            status: TicketStatus.completed,
            finalizedAt: at,
            waitDurationSeconds: 20,
          ),
        ),
        1,
      );
      expect(
        visitWaitMinutes(
          visit(
            't3',
            status: TicketStatus.completed,
            finalizedAt: at,
            waitDurationSeconds: 90,
          ),
        ),
        2,
      );
      expect(
        visitWaitMinutes(
          visit(
            't4',
            status: TicketStatus.completedAutoClosed,
            finalizedAt: at,
            waitDurationSeconds: 480,
          ),
        ),
        8,
      );
      expect(
        visitWaitMinutes(
          visit('t5', status: TicketStatus.completed, finalizedAt: at),
        ),
        isNull,
      );
      expect(
        visitWaitMinutes(
          visit(
            't6',
            status: TicketStatus.missed,
            finalizedAt: at,
            waitDurationSeconds: 300,
          ),
        ),
        isNull,
      );
      expect(
        visitWaitMinutes(
          visit(
            't7',
            status: TicketStatus.canceled,
            finalizedAt: at,
            waitDurationSeconds: 300,
          ),
        ),
        isNull,
      );
    });
  });

  group('12-month retention cutoff', () {
    test('excludes visits finalized at or before 365 days ago', () {
      final now = DateTime.utc(2026, 12, 20, 12);
      final cutoff = now.subtract(const Duration(days: 365));

      expect(
        isWithinHistoryRetention(
          visit('exact', status: TicketStatus.completed, finalizedAt: cutoff),
          now,
        ),
        isFalse,
      );
      expect(
        isWithinHistoryRetention(
          visit(
            'inside',
            status: TicketStatus.completed,
            finalizedAt: cutoff.add(const Duration(seconds: 1)),
          ),
          now,
        ),
        isTrue,
      );
    });
  });

  group('groupVisitsByCairoDate', () {
    test('groups by Africa/Cairo date including just after Cairo midnight', () {
      // 2026-12-20 22:15 UTC = 2026-12-21 00:15 EET (Africa/Cairo winter).
      // 2026-12-20 21:45 UTC = 2026-12-20 23:45 EET.
      final now = DateTime.utc(2026, 12, 21, 10);
      final afterMidnightCairo = visit(
        'after_midnight',
        status: TicketStatus.completed,
        finalizedAt: DateTime.utc(2026, 12, 20, 22, 15),
      );
      final beforeMidnightCairo = visit(
        'before_midnight',
        status: TicketStatus.completed,
        finalizedAt: DateTime.utc(2026, 12, 20, 21, 45),
      );
      final tooOld = visit(
        'too_old',
        status: TicketStatus.completed,
        finalizedAt: now.subtract(const Duration(days: 366)),
      );

      final groups = groupVisitsByCairoDate([
        afterMidnightCairo,
        beforeMidnightCairo,
        tooOld,
      ], now: now);

      expect(groups.map((g) => (g.dateCairo, g.isToday)).toList(), [
        ('2026-12-21', true),
        ('2026-12-20', false),
      ]);
      expect(groups[0].visits.map((t) => t.ticketId), ['after_midnight']);
      expect(groups[1].visits.map((t) => t.ticketId), ['before_midnight']);
    });

    test('handles summer EEST (UTC+3) just after Cairo midnight', () {
      // 2026-07-15 21:15 UTC = 2026-07-16 00:15 EEST.
      final now = DateTime.utc(2026, 7, 16, 8);
      final summerAfterMidnight = visit(
        'summer',
        status: TicketStatus.completed,
        finalizedAt: DateTime.utc(2026, 7, 15, 21, 15),
      );

      final groups = groupVisitsByCairoDate([summerAfterMidnight], now: now);
      expect(groups.single.dateCairo, '2026-07-16');
      expect(groups.single.isToday, isTrue);
    });
  });

  group('session.endings precedence over stale activeTickets', () {
    test('mergeHistoryWithSession includes ending and findRecalledTickets suppresses banner', () {
      final now = DateTime.utc(2026, 12, 20, 12);
      final missedTicket = visit(
        't_recalled',
        status: TicketStatus.missed,
        finalizedAt: now.subtract(const Duration(minutes: 10)),
      );
      final calledTicket = visit(
        't_recalled',
        status: TicketStatus.called,
        finalizedAt: now.subtract(const Duration(minutes: 2)),
      );
      final completedTicket = visit(
        't_recalled',
        status: TicketStatus.completed,
        finalizedAt: now.subtract(const Duration(minutes: 1)),
        waitDurationSeconds: 120,
      );
      final TicketSession session = (
        endings: {
          't_recalled': (ticket: completedTicket, canceledByClosure: false),
        },
        calledAgain: const {'t_recalled'},
        cards: const [],
        departures: const [],
        leaves: const {},
        joined: {'t_recalled': calledTicket},
        reviewedIds: const {},
      );

      final recalled = findRecalledTickets(
        activeTickets: [calledTicket],
        historyItems: [missedTicket],
        session: session,
      );
      final merged = mergeHistoryWithSession(
        loadedItems: [missedTicket],
        activeTickets: [calledTicket],
        session: session,
        now: now,
      );

      expect(recalled, isEmpty);
      expect(merged.map((t) => (t.ticketId, t.status)).toList(), [
        ('t_recalled', TicketStatus.completed),
      ]);
    });
  });
}
