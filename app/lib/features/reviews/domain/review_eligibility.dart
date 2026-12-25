import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';

/// Review state shown for a finalized visit (PRD R-21, #88 table).
enum VisitReviewStatus { eligible, reviewed, windowClosed, none }

/// Returns the Review state for [ticket] at [now] (PRD R-21).
VisitReviewStatus visitReviewStatus(Ticket ticket, DateTime now) {
  if (ticket.status != TicketStatus.completed) return VisitReviewStatus.none;
  if (ticket.reviewed) return VisitReviewStatus.reviewed;
  final completedAt = ticket.completedAt;
  if (completedAt == null) return VisitReviewStatus.none;
  return now.isAfter(completedAt.add(ReviewContractLimits.eligibilityWindow))
      ? VisitReviewStatus.windowClosed
      : VisitReviewStatus.eligible;
}

/// Returns the UTC deadline for submitting a private Review on [ticket], or
/// `null` when the visit is not awaiting a review.
DateTime? reviewDeadline(Ticket ticket) {
  if (ticket.status != TicketStatus.completed || ticket.reviewed) return null;
  return ticket.completedAt?.add(ReviewContractLimits.eligibilityWindow);
}

/// Whether an ended Ticket still invites a review (PRD R-21).
bool isAwaitingReview(Ticket ticket, DateTime now) =>
    visitReviewStatus(ticket, now) == VisitReviewStatus.eligible;

/// Trims an optional Review comment and converts blank input to `null` (API-18).
String? normalizeReviewComment(String comment) {
  final trimmed = comment.trim();
  return trimmed.isEmpty ? null : trimmed;
}
