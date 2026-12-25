import 'package:dawr/core/core.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final completedAt = DateTime.utc(2026, 12, 20, 12);

  Ticket ended(TicketStatus status, {bool reviewed = false}) => Ticket(
    ticketId: 'tkt_1',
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
    joinedAt: completedAt,
    completedAt: status == TicketStatus.missed ? null : completedAt,
    reviewed: reviewed,
  );

  test('R-21 a Completed Ticket may be reviewed for exactly 24 hours', () {
    final ticket = ended(TicketStatus.completed);
    final deadline = completedAt.add(const Duration(hours: 24));
    expect(isAwaitingReview(ticket, completedAt), isTrue);
    expect(isAwaitingReview(ticket, deadline), isTrue);
    expect(
      isAwaitingReview(ticket, deadline.add(const Duration(microseconds: 1))),
      isFalse,
    );
  });

  test('R-21 only an unreviewed Completed Ticket invites a review', () {
    for (final ticket in [
      ended(TicketStatus.completed, reviewed: true),
      ended(TicketStatus.completedAutoClosed),
      ended(TicketStatus.missed),
    ]) {
      expect(isAwaitingReview(ticket, completedAt), isFalse);
    }
  });

  test('visitReviewStatus and reviewDeadline cover every Review table row', () {
    final deadline = completedAt.add(const Duration(hours: 24));
    final eligible = ended(TicketStatus.completed);
    expect(
      visitReviewStatus(eligible, completedAt),
      VisitReviewStatus.eligible,
    );
    expect(visitReviewStatus(eligible, deadline), VisitReviewStatus.eligible);
    expect(reviewDeadline(eligible), deadline);

    expect(
      visitReviewStatus(
        eligible,
        deadline.add(const Duration(microseconds: 1)),
      ),
      VisitReviewStatus.windowClosed,
    );

    final reviewed = ended(TicketStatus.completed, reviewed: true);
    expect(
      visitReviewStatus(reviewed, completedAt),
      VisitReviewStatus.reviewed,
    );
    expect(reviewDeadline(reviewed), isNull);

    for (final status in [
      TicketStatus.completedAutoClosed,
      TicketStatus.missed,
      TicketStatus.canceled,
    ]) {
      final other = ended(status);
      expect(visitReviewStatus(other, completedAt), VisitReviewStatus.none);
      expect(reviewDeadline(other), isNull);
    }

    final noCompletion = Ticket(
      ticketId: 'tkt_no_time',
      queueId: 'que_1',
      orgId: 'org_1',
      sessionId: 'ses_1',
      orgNameAr: null,
      orgNameEn: 'Venue',
      queueNameAr: null,
      queueNameEn: 'Desk',
      ticketNumber: 'A-002',
      sequenceNumber: 2,
      isWalkIn: false,
      customerUid: 'c1',
      displayLabel: 'Nour',
      status: TicketStatus.completed,
      joinedAt: completedAt,
    );
    expect(
      visitReviewStatus(noCompletion, completedAt),
      VisitReviewStatus.none,
    );
    expect(reviewDeadline(noCompletion), isNull);
  });

  test('normalizeReviewComment trims blanks to null and preserves text', () {
    expect(normalizeReviewComment(''), isNull);
    expect(normalizeReviewComment('   \n\t  '), isNull);
    expect(normalizeReviewComment('  Great desk.  '), 'Great desk.');
    final max = 'a' * ReviewContractLimits.maxCommentLength;
    expect(normalizeReviewComment('  $max  '), max);
  });
}
