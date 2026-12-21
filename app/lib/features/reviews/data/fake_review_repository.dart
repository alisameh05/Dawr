import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';

/// In-memory [ReviewRepository] backed by the shared [FakeBackend] (API-18, API-30).
final class FakeReviewRepository implements ReviewRepository {
  FakeReviewRepository({
    required this._backend,
    required this._callerUid,
    required this._callerRole,
  });

  final FakeBackend _backend;
  final String? _callerUid;
  final AccountRole? _callerRole;

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) async {
    if (_callerUid == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (_callerRole != AccountRole.customer) {
      throw const ApiFailure(errorCode: 'forbidden_role');
    }
    final review = _backend.submitReview(
      _callerUid,
      ticketId: ticketId,
      rating: rating,
      comment: comment,
    );
    return SubmitReviewResult(
      reviewId: review.reviewId,
      ticketId: review.ticketId,
      createdAt: review.createdAt,
    );
  }

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) async {
    if (_callerUid == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (_callerRole != AccountRole.serviceProvider) {
      throw const ApiFailure(errorCode: 'forbidden_role');
    }
    if (pageSize < 1 || pageSize > ReviewContractLimits.maxPageSize) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'pageSize'},
      );
    }
    final cursor = startAfterCursor;
    if (cursor != null &&
        (cursor is! _FakeReviewCursor ||
            cursor.backend != _backend ||
            cursor.orgId != orgId ||
            cursor.queueId != queueId ||
            cursor.rating != rating)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startAfterCursor'},
      );
    }
    final after = cursor is _FakeReviewCursor
        ? (createdAt: cursor.createdAt, reviewId: cursor.reviewId)
        : null;
    final page = _backend.listOrganizationReviews(
      _callerUid,
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
      after: after,
    );
    return ReviewPage(
      items: page.items,
      hasMore: page.hasMore,
      nextCursor: page.hasMore
          ? _FakeReviewCursor(
              backend: _backend,
              orgId: orgId,
              queueId: queueId,
              rating: rating,
              createdAt: page.items.last.createdAt,
              reviewId: page.items.last.reviewId,
            )
          : null,
    );
  }
}

final class _FakeReviewCursor implements ReviewCursor {
  const _FakeReviewCursor({
    required this.backend,
    required this.orgId,
    required this.queueId,
    required this.rating,
    required this.createdAt,
    required this.reviewId,
  });

  final FakeBackend backend;
  final String orgId;
  final String? queueId;
  final int? rating;
  final DateTime createdAt;
  final String reviewId;
}
