import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/desk_timing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = DateTime.utc(2026, 12, 20, 12, 0, 0);

  Ticket makeTicket({
    required TicketStatus status,
    DateTime? calledAt,
    DateTime? graceExpiresAt,
    DateTime? servingStartedAt,
  }) => Ticket(
    ticketId: 'tkt_1',
    queueId: 'que_1',
    orgId: 'org_1',
    sessionId: 'ses_1',
    orgNameAr: 'منشأة',
    orgNameEn: 'Venue',
    queueNameAr: 'طابور',
    queueNameEn: 'Queue',
    ticketNumber: 'A-001',
    sequenceNumber: 1,
    isWalkIn: false,
    customerUid: 'cust_1',
    displayLabel: 'Nour',
    status: status,
    joinedAt: base.subtract(const Duration(minutes: 10)),
    calledAt: calledAt,
    graceExpiresAt: graceExpiresAt,
    servingStartedAt: servingStartedAt,
  );

  group('graceRemaining and isGraceExpired', () {
    test('returns remaining clamped to zero for called tickets', () {
      final ticket = makeTicket(
        status: TicketStatus.called,
        calledAt: base,
        graceExpiresAt: base.add(const Duration(minutes: 3)),
      );
      expect(
        graceRemaining(ticket, base.add(const Duration(seconds: 30))),
        const Duration(minutes: 2, seconds: 30),
      );
      expect(
        isGraceExpired(ticket, base.add(const Duration(seconds: 30))),
        isFalse,
      );
      expect(
        graceRemaining(ticket, base.add(const Duration(minutes: 3))),
        Duration.zero,
      );
      expect(
        isGraceExpired(ticket, base.add(const Duration(minutes: 3))),
        isTrue,
      );
      expect(
        graceRemaining(ticket, base.add(const Duration(minutes: 4))),
        Duration.zero,
      );
      expect(
        isGraceExpired(ticket, base.add(const Duration(minutes: 4))),
        isTrue,
      );
    });

    test('returns null/false when ticket is not called or lacks expiry', () {
      final waiting = makeTicket(status: TicketStatus.waiting);
      final calledNoExpiry = makeTicket(
        status: TicketStatus.called,
        calledAt: base,
      );
      expect(graceRemaining(waiting, base), isNull);
      expect(isGraceExpired(waiting, base), isFalse);
      expect(graceRemaining(calledNoExpiry, base), isNull);
      expect(isGraceExpired(calledNoExpiry, base), isFalse);
    });
  });

  group('servingElapsed and isServingReminderDue', () {
    test('measures elapsed time and fires reminder at exactly 30 minutes', () {
      final ticket = makeTicket(
        status: TicketStatus.serving,
        calledAt: base.subtract(const Duration(minutes: 2)),
        servingStartedAt: base,
      );
      expect(
        servingElapsed(ticket, base.subtract(const Duration(seconds: 1))),
        Duration.zero,
      );
      expect(servingElapsed(ticket, base), Duration.zero);
      expect(
        isServingReminderDue(
          ticket,
          base.add(const Duration(minutes: 29, seconds: 59, milliseconds: 999)),
        ),
        isFalse,
      );
      expect(
        isServingReminderDue(ticket, base.add(const Duration(minutes: 30))),
        isTrue,
      );
      expect(
        servingElapsed(ticket, base.add(const Duration(minutes: 35))),
        const Duration(minutes: 35),
      );
    });

    test('returns null/false when not serving or missing servingStartedAt', () {
      final called = makeTicket(status: TicketStatus.called, calledAt: base);
      final servingNoStart = makeTicket(status: TicketStatus.serving);
      expect(servingElapsed(called, base), isNull);
      expect(isServingReminderDue(called, base), isFalse);
      expect(servingElapsed(servingNoStart, base), isNull);
      expect(isServingReminderDue(servingNoStart, base), isFalse);
    });
  });

  group('graceFraction', () {
    test('computes clamped progress fraction from remaining and window', () {
      final ticket = makeTicket(
        status: TicketStatus.called,
        calledAt: base,
        graceExpiresAt: base.add(const Duration(minutes: 3)),
      );
      expect(
        graceFraction(ticket, base, const Duration(minutes: 3)),
        closeTo(1.0, 0.001),
      );
      expect(
        graceFraction(
          ticket,
          base.add(const Duration(seconds: 90)),
          const Duration(minutes: 3),
        ),
        closeTo(0.5, 0.001),
      );
      expect(
        graceFraction(
          ticket,
          base.add(const Duration(minutes: 5)),
          const Duration(minutes: 3),
        ),
        0.0,
      );
      expect(graceFraction(ticket, base, Duration.zero), 0.0);
    });
  });

  group('desk failure classification', () {
    test('classifies state conflicts separately from unconfirmed outcomes', () {
      for (final code in const [
        'invalid_ticket_state',
        'active_slot_occupied',
        'invalid_queue_transition',
        'queue_empty',
        'recall_session_closed',
      ]) {
        final failure = ApiFailure(errorCode: code);
        expect(isDeskStateConflict(failure), isTrue, reason: code);
        expect(shouldReuseRequestId(failure), isFalse, reason: code);
      }

      for (final code in const ['internal_error', 'service_unavailable']) {
        final failure = ApiFailure(errorCode: code);
        expect(isDeskStateConflict(failure), isFalse, reason: code);
        expect(shouldReuseRequestId(failure), isTrue, reason: code);
      }

      const conflictRetry = ApiFailure(errorCode: 'conflict_retry');
      expect(isDeskStateConflict(conflictRetry), isFalse);
      expect(shouldReuseRequestId(conflictRetry), isTrue);

      final unexpected = StateError('boom');
      expect(isDeskStateConflict(unexpected), isFalse);
      expect(shouldReuseRequestId(unexpected), isTrue);
    });
  });

  group('resolveDeskPrimaryAction', () {
    test('matches every row of the desk state table', () {
      final called = makeTicket(status: TicketStatus.called, calledAt: base);
      final serving = makeTicket(
        status: TicketStatus.serving,
        calledAt: base,
        servingStartedAt: base,
      );

      expect(resolveDeskPrimaryAction(QueueStatus.closed, null, false), (
        kind: DeskPrimaryActionKind.startSession,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.open, null, false), (
        kind: DeskPrimaryActionKind.callNext,
        enabled: false,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.open, null, true), (
        kind: DeskPrimaryActionKind.callNext,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.open, called, true), (
        kind: DeskPrimaryActionKind.startServing,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.open, serving, false), (
        kind: DeskPrimaryActionKind.complete,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.paused, null, true), (
        kind: DeskPrimaryActionKind.callNext,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.paused, called, false), (
        kind: DeskPrimaryActionKind.startServing,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.draining, serving, false), (
        kind: DeskPrimaryActionKind.complete,
        enabled: true,
      ));
      expect(resolveDeskPrimaryAction(QueueStatus.draining, null, false), (
        kind: DeskPrimaryActionKind.callNext,
        enabled: false,
      ));
    });
  });

  group('resolveWalkInBlockReason', () {
    test('distinguishes paused, draining, closed and full states', () {
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.open,
          countedSessionTickets: 5,
          capacityCap: null,
        ),
        isNull,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.open,
          countedSessionTickets: 19,
          capacityCap: 20,
        ),
        isNull,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.open,
          countedSessionTickets: 20,
          capacityCap: 20,
        ),
        WalkInBlockReason.full,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.open,
          countedSessionTickets: 25,
          capacityCap: 20,
        ),
        WalkInBlockReason.full,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.paused,
          countedSessionTickets: 0,
          capacityCap: 20,
        ),
        WalkInBlockReason.paused,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.draining,
          countedSessionTickets: 0,
          capacityCap: 20,
        ),
        WalkInBlockReason.draining,
      );
      expect(
        resolveWalkInBlockReason(
          status: QueueStatus.closed,
          countedSessionTickets: 0,
          capacityCap: 20,
        ),
        WalkInBlockReason.closed,
      );
    });
  });
}
