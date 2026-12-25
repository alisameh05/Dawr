import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:flutter_test/flutter_test.dart';

QueuePreview preview({
  required int waiting,
  required bool busy,
  required double average,
  QueueStatus status = QueueStatus.open,
}) => QueuePreview(
  queueId: 'que',
  orgId: 'org',
  orgNameAr: null,
  orgNameEn: 'Venue',
  queueNameAr: null,
  queueNameEn: 'Desk',
  status: status,
  waitingCount: waiting,
  hasActiveTicket: busy,
  effectiveAvgServiceMinutes: average,
  capacityCap: null,
  countedSessionTickets: waiting,
  existingTicketId: null,
);

void main() {
  test('R-16 a preview counts everyone waiting and the occupied desk', () {
    final result = previewEstimate(
      preview(waiting: 2, busy: true, average: 2.7),
    );
    expect((result.waitingAhead, result.deskBusy), (2, true));
    expect((result.ahead, result.position, result.minutes), (3, 4, 9));
  });

  test('a preview of an empty free desk is next up, never zero minutes', () {
    final empty = previewEstimate(preview(waiting: 0, busy: false, average: 4));
    expect((empty.nextUp, empty.minutes, empty.paused), (true, null, false));
    final quick = previewEstimate(
      preview(waiting: 0, busy: true, average: 0.2),
    );
    expect(quick.minutes, 1);
  });

  test('a paused preview holds the estimate', () {
    final paused = previewEstimate(
      preview(waiting: 2, busy: false, average: 5, status: QueueStatus.paused),
    );
    expect((paused.paused, paused.minutes, paused.nextUp), (true, null, false));
  });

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
