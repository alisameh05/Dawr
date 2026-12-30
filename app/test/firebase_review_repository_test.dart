import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/reviews/data/firebase_review_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final _createdAt = DateTime.utc(2026, 12, 20, 10, 15);

Map<String, Object?> _reviewJson({
  String reviewId = 'rev_001',
  String orgId = 'org_001',
  String queueId = 'que_001',
  String ticketId = 'tkt_001',
  String ticketNumber = 'A-001',
  Object? rating = 5,
  Object? comment = 'Fast and friendly.',
  Object? createdAt,
  Map<String, Object?> extra = const {},
}) => {
  'reviewId': reviewId,
  'orgId': orgId,
  'queueId': queueId,
  'ticketId': ticketId,
  'ticketNumber': ticketNumber,
  'rating': rating,
  'comment': comment,
  'createdAt': createdAt ?? Timestamp.fromDate(_createdAt),
  ...extra,
};

final class _FakeReviewReadGateway implements ReviewReadGateway {
  final List<
    ({OrganizationReviewsQuery query, int pageSize, Object? startAfterCursor})
  >
  calls = [];
  ReviewReadResult nextResult = (
    docs: const <ReviewReadDoc>[],
    isFromCache: false,
  );
  Object? error;

  @override
  Future<ReviewReadResult> listOrganizationReviews({
    required OrganizationReviewsQuery query,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    calls.add((
      query: query,
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    ));
    if (error != null) throw error!;
    return nextResult;
  }
}

void main() {
  late _FakeReviewReadGateway reads;
  late List<({String name, Map<String, Object?> data, Duration timeout})>
  callableCalls;
  late Future<Object?> Function(String, Map<String, Object?>, Duration)
  responder;
  String? currentUid;
  var offline = false;
  late FirebaseReviewRepository repo;

  setUp(() {
    reads = _FakeReviewReadGateway();
    callableCalls = [];
    currentUid = 'admin_1';
    offline = false;
    responder = (name, data, timeout) async => const <String, Object?>{};
    repo = FirebaseReviewRepository.fromGateways(
      reads: reads,
      callableClient: DawrCallableClient.fromInvoker((name, data, timeout) {
        callableCalls.add((name: name, data: data, timeout: timeout));
        return responder(name, data, timeout);
      }, isOffline: () => offline),
      currentUid: () => currentUid,
    );
  });

  group('parseReview', () {
    test(
      'decodes review fields, uses fallback ID, and ignores unknown/PII keys',
      () {
        final doc = _reviewJson(
          extra: {
            'customerUid': 'should_be_ignored',
            'email': 'secret@example.com',
            'futureField': 42,
          },
        )..remove('reviewId');
        final review = parseReview(doc, fallbackReviewId: 'rev_fallback');
        expect(review.reviewId, 'rev_fallback');
        expect(review.orgId, 'org_001');
        expect(review.queueId, 'que_001');
        expect(review.ticketId, 'tkt_001');
        expect(review.ticketNumber, 'A-001');
        expect(review.rating, 5);
        expect(review.comment, 'Fast and friendly.');
        expect(review.createdAt, _createdAt);
      },
    );

    test('accepts null comment and ISO timestamp string', () {
      final review = parseReview(
        _reviewJson(comment: null, createdAt: _createdAt.toIso8601String()),
      );
      expect(review.comment, isNull);
      expect(review.createdAt, _createdAt);
    });

    test('rejects invalid rating, non-string comment, or missing fields', () {
      final invalidDocs = [
        _reviewJson(rating: 0),
        _reviewJson(rating: 6),
        _reviewJson(rating: 4.5),
        _reviewJson(comment: 123),
        {..._reviewJson()}..remove('createdAt'),
        {..._reviewJson()}..remove('ticketNumber'),
      ];
      for (final doc in invalidDocs) {
        expect(() => parseReview(doc), throwsA(_failure('internal_error')));
      }
    });
  });

  group('submitReview (API-18)', () {
    test('routes through shared Callable client and decodes result', () async {
      responder = (_, _, _) async => {
        'reviewId': 'rev_999',
        'ticketId': 'tkt_123',
        'createdAt': _createdAt.toIso8601String(),
        'futureField': 'ignored',
      };
      final result = await repo.submitReview(
        ticketId: 'tkt_123',
        rating: 4,
        comment: 'Smooth visit',
      );
      expect(callableCalls.single.name, 'submitReview');
      expect(callableCalls.single.data, {
        'ticketId': 'tkt_123',
        'rating': 4,
        'comment': 'Smooth visit',
      });
      expect(callableCalls.single.timeout, DawrCallableClient.defaultTimeout);
      expect(result.reviewId, 'rev_999');
      expect(result.ticketId, 'tkt_123');
      expect(result.createdAt, _createdAt);
    });

    test(
      'maps backend domain errors cleanly and blocks offline calls',
      () async {
        for (final code in [
          'invalid_ticket_state',
          'review_already_submitted',
          'review_window_expired',
          'not_found',
          'invalid_input',
          'forbidden_role',
          'unauthenticated',
        ]) {
          responder = (_, _, _) async => throw ApiFailure(errorCode: code);
          await expectLater(
            repo.submitReview(ticketId: 'tkt_123', rating: 5),
            throwsA(_failure(code)),
          );
        }

        offline = true;
        callableCalls.clear();
        await expectLater(
          repo.submitReview(ticketId: 'tkt_123', rating: 5),
          throwsA(_failure('service_unavailable')),
        );
        expect(callableCalls, isEmpty);
      },
    );
  });

  group('listOrganizationReviews (API-30, QR-35..QR-38)', () {
    test(
      'routes all four filter combinations to exact query subtypes',
      () async {
        await repo.listOrganizationReviews(orgId: 'org_001');
        expect(
          reads.calls.last.query,
          const AllOrgReviewsQuery(orgId: 'org_001'),
        );

        await repo.listOrganizationReviews(
          orgId: 'org_001',
          queueId: 'que_002',
        );
        expect(
          reads.calls.last.query,
          const QueueReviewsQuery(orgId: 'org_001', queueId: 'que_002'),
        );

        await repo.listOrganizationReviews(orgId: 'org_001', rating: 4);
        expect(
          reads.calls.last.query,
          const RatingReviewsQuery(orgId: 'org_001', rating: 4),
        );

        await repo.listOrganizationReviews(
          orgId: 'org_001',
          queueId: 'que_002',
          rating: 4,
        );
        expect(
          reads.calls.last.query,
          const QueueRatingReviewsQuery(
            orgId: 'org_001',
            queueId: 'que_002',
            rating: 4,
          ),
        );
      },
    );

    test(
      'paginates with hasMore, opaque cursor, and rejects mismatched cursor',
      () async {
        reads.nextResult = (
          docs: [
            (review: parseReview(_reviewJson(reviewId: 'r3')), cursor: 'doc_3'),
            (review: parseReview(_reviewJson(reviewId: 'r2')), cursor: 'doc_2'),
            (review: parseReview(_reviewJson(reviewId: 'r1')), cursor: 'doc_1'),
          ],
          isFromCache: false,
        );
        final page1 = await repo.listOrganizationReviews(
          orgId: 'org_001',
          pageSize: 2,
        );
        expect(page1.items.map((r) => r.reviewId), ['r3', 'r2']);
        expect(page1.hasMore, isTrue);
        expect(page1.nextCursor, isNotNull);

        // Reusing cursor with a different filter is rejected before querying.
        final countBefore = reads.calls.length;
        await expectLater(
          repo.listOrganizationReviews(
            orgId: 'org_001',
            rating: 5,
            pageSize: 2,
            startAfterCursor: page1.nextCursor,
          ),
          throwsA(
            _failure('invalid_input')
                .having((e) => e.params['field'], 'field', 'startAfterCursor'),
          ),
        );
        expect(reads.calls.length, countBefore);

        // Same filter advances with exact cursor token.
        reads.nextResult = (
          docs: [
            (review: parseReview(_reviewJson(reviewId: 'r1')), cursor: 'doc_1'),
          ],
          isFromCache: false,
        );
        final page2 = await repo.listOrganizationReviews(
          orgId: 'org_001',
          pageSize: 2,
          startAfterCursor: page1.nextCursor,
        );
        expect(reads.calls.last.startAfterCursor, 'doc_2');
        expect(page2.items.single.reviewId, 'r1');
        expect(page2.hasMore, isFalse);
        expect(page2.nextCursor, isNull);
      },
    );

    test('validates auth, orgId, queueId, rating, pageSize, and rejects cached results', () async {
      currentUid = null;
      await expectLater(
        repo.listOrganizationReviews(orgId: 'org_001'),
        throwsA(_failure('unauthenticated')),
      );
      currentUid = 'admin_1';

      await expectLater(
        repo.listOrganizationReviews(orgId: 'org/bad'),
        throwsA(
          _failure('invalid_input')
              .having((e) => e.params['field'], 'field', 'orgId'),
        ),
      );
      await expectLater(
        repo.listOrganizationReviews(orgId: 'org_001', queueId: '..'),
        throwsA(
          _failure('invalid_input')
              .having((e) => e.params['field'], 'field', 'queueId'),
        ),
      );
      for (final badRating in [0, 6]) {
        await expectLater(
          repo.listOrganizationReviews(orgId: 'org_001', rating: badRating),
          throwsA(
            _failure('invalid_input')
                .having((e) => e.params['field'], 'field', 'rating'),
          ),
        );
      }
      for (final badSize in [0, 21]) {
        await expectLater(
          repo.listOrganizationReviews(orgId: 'org_001', pageSize: badSize),
          throwsA(
            _failure('invalid_input')
                .having((e) => e.params['field'], 'field', 'pageSize'),
          ),
        );
      }

      reads.nextResult = (docs: const [], isFromCache: true);
      await expectLater(
        repo.listOrganizationReviews(orgId: 'org_001'),
        throwsA(_failure('service_unavailable')),
      );
    });

    test('query value equality and hashCode hold across subtypes', () {
      const a = QueueRatingReviewsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        rating: 5,
      );
      const b = QueueRatingReviewsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        rating: 5,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(const QueueReviewsQuery(orgId: 'org_1', queueId: 'que_1')),
      );
    });
  });
}

TypeMatcher<ApiFailure> _failure(String code) =>
    isA<ApiFailure>().having((failure) => failure.errorCode, 'errorCode', code);
