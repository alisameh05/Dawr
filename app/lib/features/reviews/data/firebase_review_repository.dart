import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';

final RegExp _invalidResourceIdChars = RegExp(r'[\s/\x00-\x1f\x7f]');

/// Exact Firestore query variants matching `DATABASE.md` `QR-35`–`QR-38` and
/// the four composite indexes on `reviews` in `firebase/firestore.indexes.json`.
sealed class OrganizationReviewsQuery {
  const OrganizationReviewsQuery({required this.orgId});

  final String orgId;

  String? get queueId => null;
  int? get rating => null;
}

/// `QR-35`: All Organization Reviews ordered by `createdAt DESC`.
final class AllOrgReviewsQuery extends OrganizationReviewsQuery {
  const AllOrgReviewsQuery({required super.orgId});

  @override
  bool operator ==(Object other) =>
      other is AllOrgReviewsQuery && other.orgId == orgId;

  @override
  int get hashCode => Object.hash(AllOrgReviewsQuery, orgId);
}

/// `QR-36`: Organization Reviews filtered by `queueId`, ordered by
/// `createdAt DESC`.
final class QueueReviewsQuery extends OrganizationReviewsQuery {
  const QueueReviewsQuery({required super.orgId, required this._queueId});

  final String _queueId;

  @override
  String get queueId => _queueId;

  @override
  bool operator ==(Object other) =>
      other is QueueReviewsQuery &&
      other.orgId == orgId &&
      other._queueId == _queueId;

  @override
  int get hashCode => Object.hash(QueueReviewsQuery, orgId, _queueId);
}

/// `QR-37`: Organization Reviews filtered by exact `rating`, ordered by
/// `createdAt DESC`.
final class RatingReviewsQuery extends OrganizationReviewsQuery {
  const RatingReviewsQuery({required super.orgId, required this._rating});

  final int _rating;

  @override
  int get rating => _rating;

  @override
  bool operator ==(Object other) =>
      other is RatingReviewsQuery &&
      other.orgId == orgId &&
      other._rating == _rating;

  @override
  int get hashCode => Object.hash(RatingReviewsQuery, orgId, _rating);
}

/// `QR-38`: Organization Reviews filtered by `queueId` and exact `rating`,
/// ordered by `createdAt DESC`.
final class QueueRatingReviewsQuery extends OrganizationReviewsQuery {
  const QueueRatingReviewsQuery({
    required super.orgId,
    required this._queueId,
    required this._rating,
  });

  final String _queueId;
  final int _rating;

  @override
  String get queueId => _queueId;

  @override
  int get rating => _rating;

  @override
  bool operator ==(Object other) =>
      other is QueueRatingReviewsQuery &&
      other.orgId == orgId &&
      other._queueId == _queueId &&
      other._rating == _rating;

  @override
  int get hashCode =>
      Object.hash(QueueRatingReviewsQuery, orgId, _queueId, _rating);
}

/// Decoded Review row paired with its opaque pagination cursor token
/// (a Firestore `DocumentSnapshot` in production).
typedef ReviewReadDoc = ({Review review, Object cursor});

/// One-shot `API-30` query result paired with cache metadata so callers never
/// treat an offline cold or partial cache as an authoritative review page.
typedef ReviewReadResult = ({List<ReviewReadDoc> docs, bool isFromCache});

/// Narrow seam over read-only Cloud Firestore `reviews` queries
/// (`QR-35`–`QR-38`) so [FirebaseReviewRepository] can be tested verbatim
/// against both the Android Firestore SDK and the local Firebase Emulator Suite.
abstract interface class ReviewReadGateway {
  /// Executes a `QR-35`–`QR-38` cursor-paginated query ordered by
  /// `createdAt DESC` with `limit(pageSize + 1)` and `startAfterDocument`.
  Future<ReviewReadResult> listOrganizationReviews({
    required OrganizationReviewsQuery query,
    required int pageSize,
    Object? startAfterCursor,
  });
}

/// Production [ReviewReadGateway] backed by read-only Cloud Firestore server
/// queries (`AD-01`, `SC-05`, `SC-06`, `TR-14`).
final class FirestoreReviewReadGateway implements ReviewReadGateway {
  FirestoreReviewReadGateway(this._firestore, {this.isCustomer});

  final FirebaseFirestore _firestore;
  final bool Function()? isCustomer;

  @override
  Future<ReviewReadResult> listOrganizationReviews({
    required OrganizationReviewsQuery query,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    final collection = _firestore.collection('reviews');
    Query<Map<String, dynamic>> firestoreQuery = switch (query) {
      // QR-35: (orgId ASC, createdAt DESC)
      AllOrgReviewsQuery() => collection.where('orgId', isEqualTo: query.orgId),
      // QR-36: (orgId ASC, queueId ASC, createdAt DESC)
      QueueReviewsQuery() =>
        collection
            .where('orgId', isEqualTo: query.orgId)
            .where('queueId', isEqualTo: query.queueId),
      // QR-37: (orgId ASC, rating ASC, createdAt DESC)
      RatingReviewsQuery() =>
        collection
            .where('orgId', isEqualTo: query.orgId)
            .where('rating', isEqualTo: query.rating),
      // QR-38: (orgId ASC, queueId ASC, rating ASC, createdAt DESC)
      QueueRatingReviewsQuery() =>
        collection
            .where('orgId', isEqualTo: query.orgId)
            .where('queueId', isEqualTo: query.queueId)
            .where('rating', isEqualTo: query.rating),
    };
    firestoreQuery = firestoreQuery
        .orderBy('createdAt', descending: true)
        .limit(pageSize + 1);
    if (startAfterCursor != null) {
      if (startAfterCursor is! DocumentSnapshot<Map<String, dynamic>>) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'startAfterCursor'},
        );
      }
      firestoreQuery = firestoreQuery.startAfterDocument(startAfterCursor);
    }
    try {
      final snapshot = await firestoreQuery.get(
        const GetOptions(source: Source.server),
      );
      return (
        docs: List<ReviewReadDoc>.unmodifiable(
          snapshot.docs.map(
            (doc) => (
              review: parseReview(
                normalizeWireMap(doc.data()),
                fallbackReviewId: doc.id,
              ),
              cursor: doc,
            ),
          ),
        ),
        isFromCache: snapshot.metadata.isFromCache,
      );
    } catch (error) {
      throw mapFirestoreStreamError(error, isCustomer: isCustomer);
    }
  }
}

/// Decodes a `DB-13` `reviews` document into [Review], ignoring any unknown
/// future keys and never reading Customer identity fields (`TR-14`, `SC-06`).
Review parseReview(Map<String, Object?> map, {String? fallbackReviewId}) {
  final rawReviewId = map['reviewId'];
  final reviewId = rawReviewId is String && rawReviewId.isNotEmpty
      ? rawReviewId
      : fallbackReviewId;
  if (reviewId == null || reviewId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final rating = map['rating'];
  if (rating is! int ||
      rating < ReviewContractLimits.minRating ||
      rating > ReviewContractLimits.maxRating) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final rawComment = map['comment'];
  if (rawComment != null && rawComment is! String) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return Review(
    reviewId: reviewId,
    orgId: requireNonEmptyString(map, 'orgId'),
    queueId: requireNonEmptyString(map, 'queueId'),
    ticketId: requireNonEmptyString(map, 'ticketId'),
    ticketNumber: requireNonEmptyString(map, 'ticketNumber'),
    rating: rating,
    comment: rawComment as String?,
    createdAt: requireUtcDateTime(map, 'createdAt'),
  );
}

/// Live Firebase implementation of [ReviewRepository] (`API-18`, `API-30`,
/// `AD-01`, `SC-05`, `SC-06`, `DR-17`, `TR-14`).
///
/// Routes `submitReview` exclusively through the shared `europe-west3`
/// [DawrCallableClient] with zero direct Cloud Firestore writes, and executes
/// Admin-only `QR-35`–`QR-38` cursor-paginated queries against `reviews`.
final class FirebaseReviewRepository implements ReviewRepository {
  FirebaseReviewRepository({
    required FirebaseFunctions functions,
    required FirebaseFirestore firestore,
    String? Function()? currentUid,
    bool Function()? isCustomer,
    bool Function()? isOffline,
  }) : this.fromGateways(
         reads: FirestoreReviewReadGateway(firestore, isCustomer: isCustomer),
         callableClient: DawrCallableClient(
           functions: functions,
           isOffline: isOffline,
         ),
         currentUid: currentUid,
       );

  FirebaseReviewRepository.fromGateways({
    required this._reads,
    required DawrCallableClient callableClient,
    String? Function()? currentUid,
  }) : _callable = callableClient,
       _currentUid = currentUid ?? (() => null);

  final ReviewReadGateway _reads;
  final DawrCallableClient _callable;
  final String? Function() _currentUid;

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) async {
    final response = await _callable.call(
      'submitReview',
      data: {'ticketId': ticketId, 'rating': rating, 'comment': comment},
    );
    return SubmitReviewResult(
      reviewId: requireNonEmptyString(response, 'reviewId'),
      ticketId: requireNonEmptyString(response, 'ticketId'),
      createdAt: requireUtcDateTime(response, 'createdAt'),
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
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final validOrgId = _requireResourceId(orgId, 'orgId');
    final validQueueId = queueId == null
        ? null
        : _requireResourceId(queueId, 'queueId');
    if (rating != null &&
        (rating < ReviewContractLimits.minRating ||
            rating > ReviewContractLimits.maxRating)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'rating'},
      );
    }
    if (pageSize < 1 || pageSize > ReviewContractLimits.maxPageSize) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'pageSize'},
      );
    }

    final OrganizationReviewsQuery query = switch ((validQueueId, rating)) {
      (null, null) => AllOrgReviewsQuery(orgId: validOrgId),
      (final q?, null) => QueueReviewsQuery(orgId: validOrgId, queueId: q),
      (null, final r?) => RatingReviewsQuery(orgId: validOrgId, rating: r),
      (final q?, final r?) => QueueRatingReviewsQuery(
        orgId: validOrgId,
        queueId: q,
        rating: r,
      ),
    };

    final cursor = startAfterCursor;
    if (cursor != null &&
        (cursor is! _FirebaseReviewCursor ||
            !identical(cursor.owner, this) ||
            cursor.callerUid != callerUid ||
            cursor.query != query)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startAfterCursor'},
      );
    }

    final result = await _reads.listOrganizationReviews(
      query: query,
      pageSize: pageSize,
      startAfterCursor: cursor is _FirebaseReviewCursor ? cursor.token : null,
    );
    if (result.isFromCache) {
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    final docs = result.docs;
    final hasMore = docs.length > pageSize;
    final pageDocs = hasMore ? docs.sublist(0, pageSize) : docs;
    return ReviewPage(
      items: pageDocs.map((doc) => doc.review).toList(growable: false),
      hasMore: hasMore,
      nextCursor: hasMore
          ? _FirebaseReviewCursor(this, callerUid, query, pageDocs.last.cursor)
          : null,
    );
  }
}

String _requireResourceId(String raw, String field) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty ||
      trimmed.length > 128 ||
      trimmed == '.' ||
      trimmed == '..' ||
      _invalidResourceIdChars.hasMatch(trimmed)) {
    throw ApiFailure(errorCode: 'invalid_input', params: {'field': field});
  }
  return trimmed;
}

final class _FirebaseReviewCursor implements ReviewCursor {
  const _FirebaseReviewCursor(
    this.owner,
    this.callerUid,
    this.query,
    this.token,
  );

  final FirebaseReviewRepository owner;
  final String callerUid;
  final OrganizationReviewsQuery query;
  final Object token;
}
