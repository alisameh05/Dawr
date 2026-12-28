import 'package:dawr/core/core.dart';
import 'package:dawr/features/queue_ops/domain/desk_session_state.dart';
import 'package:flutter_test/flutter_test.dart';

Ticket _ticket(
  String id,
  int seq,
  TicketStatus status, {
  bool isWalkIn = false,
  String? label,
}) => Ticket(
  ticketId: id,
  queueId: 'que_1',
  orgId: 'org_1',
  sessionId: 'ses_1',
  orgNameAr: 'الجامعة',
  orgNameEn: 'University',
  queueNameAr: 'الشباك',
  queueNameEn: 'Window',
  ticketNumber: 'A-${seq.toString().padLeft(3, '0')}',
  sequenceNumber: seq,
  isWalkIn: isWalkIn,
  customerUid: isWalkIn ? null : 'cust_$id',
  displayLabel: label,
  status: status,
  joinedAt: DateTime.utc(2026, 12, 20, 12, seq),
);

void main() {
  group('resolveCloseSheetMode (closing table in #116)', () {
    test('returns empty when nobody is in line and queue is not draining', () {
      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.open,
          active: null,
          waiting: const [],
        ),
        CloseSheetMode.empty,
      );
      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.paused,
          active: null,
          waiting: const [],
        ),
        CloseSheetMode.empty,
      );
    });

    test(
      'returns waitingOrCalled when only waiting or called Tickets exist',
      () {
        final waiting = [_ticket('t1', 1, TicketStatus.waiting)];
        final called = _ticket('t2', 2, TicketStatus.called);

        expect(
          resolveCloseSheetMode(
            queueStatus: QueueStatus.open,
            active: null,
            waiting: waiting,
          ),
          CloseSheetMode.waitingOrCalled,
        );
        expect(
          resolveCloseSheetMode(
            queueStatus: QueueStatus.open,
            active: called,
            waiting: const [],
          ),
          CloseSheetMode.waitingOrCalled,
        );
        expect(
          resolveCloseSheetMode(
            queueStatus: QueueStatus.paused,
            active: called,
            waiting: waiting,
          ),
          CloseSheetMode.waitingOrCalled,
        );
      },
    );

    test('returns serving when a Ticket is currently Serving', () {
      final serving = _ticket('t1', 1, TicketStatus.serving);

      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.open,
          active: serving,
          waiting: const [],
        ),
        CloseSheetMode.serving,
      );
      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.paused,
          active: serving,
          waiting: [_ticket('t2', 2, TicketStatus.waiting)],
        ),
        CloseSheetMode.serving,
      );
    });

    test('returns draining whenever the Queue is already draining', () {
      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.draining,
          active: null,
          waiting: [_ticket('t1', 1, TicketStatus.waiting)],
        ),
        CloseSheetMode.draining,
      );
      expect(
        resolveCloseSheetMode(
          queueStatus: QueueStatus.draining,
          active: _ticket('t1', 1, TicketStatus.serving),
          waiting: const [],
        ),
        CloseSheetMode.draining,
      );
    });
  });

  group('affectedTicketsForCancel', () {
    test('lists Called first, then Waiting in sequence order, excluding Missed and Serving', () {
      final tickets = [
        _ticket('w2', 4, TicketStatus.waiting, label: 'Second'),
        _ticket('m1', 1, TicketStatus.missed),
        _ticket('c1', 2, TicketStatus.called, isWalkIn: true, label: 'Called'),
        _ticket('w1', 3, TicketStatus.waiting),
        _ticket('s1', 5, TicketStatus.serving),
      ];

      expect(affectedTicketsForCancel(tickets).map((t) => t.ticketId), [
        'c1',
        'w1',
        'w2',
      ]);
    });
  });

  group('cancelLineSignature', () {
    test(
      'changes when tickets join, leave, change status, or change label/type',
      () {
        final base = [
          _ticket('c1', 1, TicketStatus.called, isWalkIn: true, label: 'Mona'),
          _ticket('w1', 2, TicketStatus.waiting),
        ];
        final same = [
          _ticket('c1', 1, TicketStatus.called, isWalkIn: true, label: 'Mona'),
          _ticket('w1', 2, TicketStatus.waiting),
        ];
        final joined = [...base, _ticket('w2', 3, TicketStatus.waiting)];
        final left = [base.first];
        final statusChanged = [
          _ticket('c1', 1, TicketStatus.waiting, isWalkIn: true, label: 'Mona'),
          _ticket('w1', 2, TicketStatus.waiting),
        ];
        final labelChanged = [
          _ticket('c1', 1, TicketStatus.called, isWalkIn: true, label: 'Sara'),
          _ticket('w1', 2, TicketStatus.waiting),
        ];

        expect(cancelLineSignature(base), cancelLineSignature(same));
        expect(cancelLineSignature(joined), isNot(cancelLineSignature(base)));
        expect(cancelLineSignature(left), isNot(cancelLineSignature(base)));
        expect(
          cancelLineSignature(statusChanged),
          isNot(cancelLineSignature(base)),
        );
        expect(
          cancelLineSignature(labelChanged),
          isNot(cancelLineSignature(base)),
        );
      },
    );
  });

  group('remainingInLineCount', () {
    test('counts active Ticket plus Waiting Tickets', () {
      expect(remainingInLineCount(null, const []), 0);
      expect(
        remainingInLineCount(null, [_ticket('w1', 1, TicketStatus.waiting)]),
        1,
      );
      expect(
        remainingInLineCount(_ticket('s1', 1, TicketStatus.serving), [
          _ticket('w1', 2, TicketStatus.waiting),
        ]),
        2,
      );
    });
  });

  group('isSessionStateConflict', () {
    test('matches invalid_queue_transition and serving_ticket_active only', () {
      expect(
        isSessionStateConflict(
          const ApiFailure(errorCode: 'invalid_queue_transition'),
        ),
        isTrue,
      );
      expect(
        isSessionStateConflict(
          const ApiFailure(errorCode: 'serving_ticket_active'),
        ),
        isTrue,
      );
      expect(
        isSessionStateConflict(const ApiFailure(errorCode: 'queue_empty')),
        isFalse,
      );
      expect(
        isSessionStateConflict(
          const ApiFailure(errorCode: 'service_unavailable'),
        ),
        isFalse,
      );
      expect(isSessionStateConflict(StateError('boom')), isFalse);
    });
  });
}
