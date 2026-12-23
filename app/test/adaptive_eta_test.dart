import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('R-16 includes the occupied desk and rounds the total up once', () {
    final result = waitingEstimate(
      ticketId: 'mine',
      waitingTicketIds: const ['one', 'mine', 'three'],
      hasActiveTicket: true,
      effectiveAvgServiceMinutes: 2.2,
      paused: false,
    )!;
    expect(result.ahead, 2);
    expect(result.position, 3);
    expect(result.minutes, 5);
    // What the pass explains the total with.
    expect(result.waitingAhead, 1);
    expect(result.deskBusy, isTrue);
  });

  test('R-16 a free desk adds nobody to the people ahead', () {
    final result = waitingEstimate(
      ticketId: 'mine',
      waitingTicketIds: const ['one', 'two', 'mine'],
      hasActiveTicket: false,
      effectiveAvgServiceMinutes: 3.4,
      paused: false,
    )!;
    expect((result.waitingAhead, result.deskBusy), (2, false));
    expect((result.ahead, result.minutes), (2, 7));
  });

  for (final active in [null, ...ActiveTicketStatus.values]) {
    test('first waiting ticket with desk $active', () {
      final estimate = ticketEstimate(ticket(), projection(active: active))!;
      expect(estimate.nextUp, active == null);
      expect(estimate.minutes, active == null ? null : 1);
      expect(estimate.position, active == null ? 1 : 2);
    });
  }
  test('pause keeps position and suppresses the estimate', () {
    final estimate = ticketEstimate(
      ticket(),
      projection(paused: true, active: ActiveTicketStatus.serving),
    )!;
    expect(estimate.paused, isTrue);
    expect(estimate.nextUp, isFalse);
    expect(estimate.minutes, isNull);
    expect(estimate.ahead, 1);
  });
  test('Called is next up and a missing waiting ticket is never next', () {
    final current = projection(
      active: ActiveTicketStatus.called,
      ids: const [],
    );
    expect(ticketEstimate(ticket(called: true), current)!.nextUp, isTrue);
    expect(ticketEstimate(ticket(), current), isNull);
  });
}

Ticket ticket({bool called = false}) => Ticket(
  ticketId: 'mine',
  queueId: 'q',
  orgId: 'o',
  sessionId: 's',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Desk',
  ticketNumber: 'A-002',
  sequenceNumber: 2,
  isWalkIn: false,
  customerUid: 'customer',
  displayLabel: 'Nour',
  status: called ? TicketStatus.called : TicketStatus.waiting,
  joinedAt: DateTime.utc(2026),
);
PublicQueueProjection projection({
  ActiveTicketStatus? active,
  bool paused = false,
  List<String> ids = const ['mine'],
}) => PublicQueueProjection(
  queueId: 'q',
  orgId: 'o',
  sessionId: 's',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Desk',
  status: paused ? QueueStatus.paused : QueueStatus.open,
  effectiveAvgServiceMinutes: 0.01,
  capacityCap: null,
  countedSessionTickets: 2,
  waitingTicketIds: ids,
  nowServingNumber: active == null ? null : 'A-002',
  activeTicketStatus: active,
  updatedAt: DateTime.utc(2026),
);
