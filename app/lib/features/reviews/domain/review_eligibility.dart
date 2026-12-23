import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';

/// Whether an ended Ticket still invites a review (PRD R-21).
bool isAwaitingReview(Ticket ticket, DateTime now) {
  final completedAt = ticket.completedAt;
  return ticket.status == TicketStatus.completed &&
      !ticket.reviewed &&
      completedAt != null &&
      !now.isAfter(completedAt.add(ReviewContractLimits.eligibilityWindow));
}
