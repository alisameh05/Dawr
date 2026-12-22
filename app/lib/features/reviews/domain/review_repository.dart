import 'package:dawr/core/domain/analytics_review_models.dart';

/// Shared API-18 / API-30 validation limits (PRD R-21, API.md).
abstract final class ReviewContractLimits {
  static const int minRating = 1;
  static const int maxRating = 5;
  static const int maxCommentLength = 300;
  static const Duration eligibilityWindow = Duration(hours: 24);
  static const int defaultPageSize = 20;
  static const int maxPageSize = 20;
}

/// Response payload of API-18 `submitReview`.
final class SubmitReviewResult {
  SubmitReviewResult({
    required this.reviewId,
    required this.ticketId,
    required DateTime createdAt,
  }) : createdAt = createdAt.toUtc();

  final String reviewId;
  final String ticketId;
  final DateTime createdAt;
}

/// Opaque page boundary supplied by the repository that returned the page.
abstract interface class ReviewCursor {}

/// Cursor-paginated page of private Organization Reviews (API-30).
final class ReviewPage {
  ReviewPage({
    required List<Review> items,
    required this.hasMore,
    required this.nextCursor,
  }) : items = List.unmodifiable(items);

  final List<Review> items;
  final bool hasMore;
  final ReviewCursor? nextCursor;
}

/// Customer review submission (API-18) and Admin-only private review reads (API-30).
abstract interface class ReviewRepository {
  /// API-18: submit one immutable private review for a Completed Ticket within 24h.
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  });

  /// API-30: list private Organization Reviews newest first (Admin only).
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  });
}
