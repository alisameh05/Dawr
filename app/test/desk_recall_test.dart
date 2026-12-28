import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/desk_recall.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = DateTime.utc(2026, 12, 20, 12, 0, 0);

  Ticket makeTicket({
    required String id,
    required String number,
    required int seq,
    required TicketStatus status,
    DateTime? finalizedAt,
  }) => Ticket(
    ticketId: id,
    queueId: 'que_1',
    orgId: 'org_1',
    sessionId: 'ses_1',
    orgNameAr: 'منشأة',
    orgNameEn: 'Venue',
    queueNameAr: 'طابور',
    queueNameEn: 'Queue',
    ticketNumber: number,
    sequenceNumber: seq,
    isWalkIn: false,
    customerUid: 'cust_$seq',
    displayLabel: 'Label $seq',
    status: status,
    joinedAt: base.subtract(const Duration(minutes: 30)),
    finalizedAt: finalizedAt,
  );

  group('sortMissedTickets', () {
    test('returns only missed tickets sorted newest first', () {
      final oldest = makeTicket(
        id: 't1',
        number: 'A-001',
        seq: 1,
        status: TicketStatus.missed,
        finalizedAt: base.add(const Duration(minutes: 1)),
      );
      final tieLowerSeq = makeTicket(
        id: 't2',
        number: 'A-002',
        seq: 2,
        status: TicketStatus.missed,
        finalizedAt: base.add(const Duration(minutes: 5)),
      );
      final tieHigherSeq = makeTicket(
        id: 't3',
        number: 'A-003',
        seq: 3,
        status: TicketStatus.missed,
        finalizedAt: base.add(const Duration(minutes: 5)),
      );
      final noTimestamp = makeTicket(
        id: 't4',
        number: 'A-004',
        seq: 4,
        status: TicketStatus.missed,
      );
      final waiting = makeTicket(
        id: 't5',
        number: 'A-005',
        seq: 5,
        status: TicketStatus.waiting,
      );
      final called = makeTicket(
        id: 't6',
        number: 'A-006',
        seq: 6,
        status: TicketStatus.called,
      );

      final result = sortMissedTickets([
        noTimestamp,
        waiting,
        oldest,
        tieLowerSeq,
        called,
        tieHigherSeq,
      ]);

      expect(result.map((t) => t.ticketId).toList(), ['t3', 't2', 't1', 't4']);
    });

    test('returns an empty unmodifiable list when none are missed', () {
      final result = sortMissedTickets([
        makeTicket(
          id: 't1',
          number: 'A-001',
          seq: 1,
          status: TicketStatus.waiting,
        ),
      ]);
      final missed = makeTicket(
        id: 't2',
        number: 'A-002',
        seq: 2,
        status: TicketStatus.missed,
      );
      expect(result, isEmpty);
      expect(() => result.add(missed), throwsUnsupportedError);
    });
  });

  group('resolveRecallBlockReason', () {
    final active = makeTicket(
      id: 't1',
      number: 'A-001',
      seq: 1,
      status: TicketStatus.called,
    );

    test('allows recall when online, free, and open or draining', () {
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.open,
          activeTicket: null,
        ),
        isNull,
      );
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.draining,
          activeTicket: null,
        ),
        isNull,
      );
    });

    test('prioritizes offline, closed, paused, then busy', () {
      expect(
        resolveRecallBlockReason(
          isOffline: true,
          status: QueueStatus.closed,
          activeTicket: active,
        ),
        const RecallOffline(),
      );
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.closed,
          activeTicket: active,
        ),
        const RecallClosed(),
      );
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.paused,
          activeTicket: active,
        ),
        const RecallPaused(),
      );
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.open,
          activeTicket: active,
        ),
        const RecallBusy('A-001'),
      );
      expect(
        resolveRecallBlockReason(
          isOffline: false,
          status: QueueStatus.draining,
          activeTicket: active,
        ),
        const RecallBusy('A-001'),
      );
    });
  });
}
