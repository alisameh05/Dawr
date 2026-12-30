import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test fixture supplied by each [ReviewRepository] implementation (fake or
/// SPEC-4.1 FlutterFire) so contract tests stay backend-agnostic.
typedef ReviewRepositoryFixture = ({
  String orgId,
  String primaryQueueId,
  String secondaryQueueId,
  String secondaryQueueCode,
  ReviewRepository customer,
  ReviewRepository otherCustomer,
  ReviewRepository admin,
  ReviewRepository otherOrgAdmin,
  ReviewRepository staff,
  ReviewRepository unauthenticated,
  Future<Ticket> Function(String customerUid, String code) joinQueue,
  Future<Ticket> Function(String queueId) addWalkIn,
  Future<Ticket> Function(String queueId) callNext,
  Future<Ticket> Function(String queueId) startServing,
  Future<Ticket> Function(String queueId) complete,
  Future<Ticket> Function(String queueId) skip,
  Future<Ticket> Function(String queueId) autoCloseServing,
  Future<void> Function(String customerUid, String ticketId) cancelTicket,
  Future<Ticket?> Function(String customerUid, String ticketId) readTicket,
  Future<void> Function(Duration delta) advanceClock,
  Future<void> Function() dispose,
});

void defineReviewRepositoryContract({
  required String name,
  required Future<ReviewRepositoryFixture> Function() createFixture,
  Duration exactWindowSlack = Duration.zero,
}) {
  group('$name ReviewRepository contract (API-18, API-30)', () {
    late ReviewRepositoryFixture fixture;

    setUp(() async {
      fixture = await createFixture();
      addTearDown(fixture.dispose);
    });

    Future<Ticket> completeTicket(String customerUid, String code) async {
      final ticket = await fixture.joinQueue(customerUid, code);
      await fixture.callNext(ticket.queueId);
      await fixture.startServing(ticket.queueId);
      await fixture.advanceClock(const Duration(minutes: 2));
      return fixture.complete(ticket.queueId);
    }

    test(
      'submits a trimmed review once and exposes it to Org Admin without PII',
      () async {
        final ticket = await completeTicket('cust_1', 'K7M4P9');

        final result = await fixture.customer.submitReview(
          ticketId: ticket.ticketId,
          rating: 5,
          comment: '  Fast and organized desk.  ',
        );
        expect(result.ticketId, ticket.ticketId);
        expect(result.reviewId, isNotEmpty);

        // API-18 flips Ticket.reviewed to true atomically with the Review.
        final updatedTicket = await fixture.readTicket(
          'cust_1',
          ticket.ticketId,
        );
        expect(updatedTicket, isNotNull);
        expect(updatedTicket!.reviewed, isTrue);

        // One review per Completed Ticket.
        await expectLater(
          fixture.customer.submitReview(
            ticketId: ticket.ticketId,
            rating: 4,
            comment: 'Duplicate attempt',
          ),
          throwsA(_failure('review_already_submitted')),
        );

        final page = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
        );
        final created = page.items.singleWhere(
          (review) => review.reviewId == result.reviewId,
        );
        expect(created.ticketId, ticket.ticketId);
        expect(created.ticketNumber, ticket.ticketNumber);
        expect(created.queueId, ticket.queueId);
        expect(created.rating, 5);
        expect(created.comment, 'Fast and organized desk.');
      },
    );

    test('accepts null comment and enforces exact 24-hour window', () async {
      final onTime = await completeTicket('cust_1', 'K7M4P9');
      await fixture.advanceClock(const Duration(hours: 24) - exactWindowSlack);
      final saved = await fixture.customer.submitReview(
        ticketId: onTime.ticketId,
        rating: 3,
      );
      expect(saved.ticketId, onTime.ticketId);

      final expired = await completeTicket('cust_1', 'K7M4P9');
      await fixture.advanceClock(const Duration(hours: 24, seconds: 1));
      await expectLater(
        fixture.customer.submitReview(ticketId: expired.ticketId, rating: 4),
        throwsA(_failure('review_window_expired')),
      );
    });

    test(
      'rejects ineligible ticket states, non-owners, and invalid inputs',
      () async {
        // Waiting
        final waiting = await fixture.joinQueue('cust_1', 'K7M4P9');
        await expectLater(
          fixture.customer.submitReview(ticketId: waiting.ticketId, rating: 5),
          throwsA(_failure('invalid_ticket_state')),
        );
        // Canceled (triggers 5-minute rejoin cooldown for cust_1).
        await fixture.cancelTicket('cust_1', waiting.ticketId);
        await expectLater(
          fixture.customer.submitReview(ticketId: waiting.ticketId, rating: 5),
          throwsA(_failure('invalid_ticket_state')),
        );
        await fixture.advanceClock(const Duration(minutes: 5));
        // Missed
        final missed = await fixture.joinQueue('cust_1', 'K7M4P9');
        await fixture.callNext(missed.queueId);
        await fixture.skip(missed.queueId);
        await expectLater(
          fixture.customer.submitReview(ticketId: missed.ticketId, rating: 5),
          throwsA(_failure('invalid_ticket_state')),
        );
        // Completed (auto-closed)
        final autoTicket = await fixture.joinQueue('cust_1', 'K7M4P9');
        await fixture.callNext(autoTicket.queueId);
        await fixture.startServing(autoTicket.queueId);
        await fixture.autoCloseServing(autoTicket.queueId);
        await expectLater(
          fixture.customer.submitReview(
            ticketId: autoTicket.ticketId,
            rating: 5,
          ),
          throwsA(_failure('invalid_ticket_state')),
        );

        // Non-owner Customer receives not_found
        final owned = await completeTicket('cust_1', 'K7M4P9');
        await expectLater(
          fixture.otherCustomer.submitReview(
            ticketId: owned.ticketId,
            rating: 5,
          ),
          throwsA(_failure('not_found')),
        );

        // Completed Walk-in Ticket receives not_found
        final walkIn = await fixture.addWalkIn(fixture.primaryQueueId);
        await fixture.callNext(walkIn.queueId);
        await fixture.startServing(walkIn.queueId);
        await fixture.advanceClock(const Duration(minutes: 2));
        final completedWalkIn = await fixture.complete(walkIn.queueId);
        await expectLater(
          fixture.customer.submitReview(
            ticketId: completedWalkIn.ticketId,
            rating: 5,
          ),
          throwsA(_failure('not_found')),
        );

        // Invalid ticketId values rejected
        for (final badId in ['.', '..', 'tkt_\x00bad']) {
          await expectLater(
            fixture.customer.submitReview(ticketId: badId, rating: 5),
            throwsA(_failure('invalid_input')),
          );
        }

        // Validation
        await expectLater(
          fixture.customer.submitReview(ticketId: owned.ticketId, rating: 0),
          throwsA(_failure('invalid_input')),
        );
        await expectLater(
          fixture.customer.submitReview(ticketId: owned.ticketId, rating: 6),
          throwsA(_failure('invalid_input')),
        );
        await expectLater(
          fixture.customer.submitReview(
            ticketId: owned.ticketId,
            rating: 5,
            comment: '   ',
          ),
          throwsA(_failure('invalid_input')),
        );
        await expectLater(
          fixture.customer.submitReview(
            ticketId: owned.ticketId,
            rating: 5,
            comment: 'a' * 301,
          ),
          throwsA(_failure('invalid_input')),
        );
        // Exact 300-character comment boundary accepted after trimming.
        final boundaryComment = '  ${'b' * 300}  ';
        final boundaryResult = await fixture.customer.submitReview(
          ticketId: owned.ticketId,
          rating: 5,
          comment: boundaryComment,
        );
        expect(boundaryResult.ticketId, owned.ticketId);
        // Non-Customer callers cannot submit reviews.
        await expectLater(
          fixture.staff.submitReview(ticketId: owned.ticketId, rating: 5),
          throwsA(_failure('forbidden_role')),
        );
        await expectLater(
          fixture.unauthenticated.submitReview(
            ticketId: owned.ticketId,
            rating: 5,
          ),
          throwsA(_failure('unauthenticated')),
        );
      },
    );

    test(
      'filters by queueId and rating with newest-first cursor pagination',
      () async {
        final t1 = await completeTicket('cust_1', 'K7M4P9');
        final r1 = await fixture.customer.submitReview(
          ticketId: t1.ticketId,
          rating: 4,
          comment: 'First',
        );
        await fixture.advanceClock(const Duration(seconds: 5));

        final t2 = await completeTicket('cust_1', fixture.secondaryQueueCode);
        final r2 = await fixture.customer.submitReview(
          ticketId: t2.ticketId,
          rating: 4,
          comment: 'Second',
        );
        await fixture.advanceClock(const Duration(seconds: 5));

        final t3 = await completeTicket('cust_1', 'K7M4P9');
        final r3 = await fixture.customer.submitReview(
          ticketId: t3.ticketId,
          rating: 5,
          comment: 'Third',
        );

        final firstPage = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
          pageSize: 2,
        );
        expect(firstPage.items.map((r) => r.reviewId).toList(), [
          r3.reviewId,
          r2.reviewId,
        ]);
        expect(firstPage.hasMore, isTrue);
        expect(firstPage.nextCursor, isNotNull);

        final secondPage = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
          pageSize: 2,
          startAfterCursor: firstPage.nextCursor,
        );
        expect(secondPage.items.single.reviewId, r1.reviewId);
        expect(secondPage.hasMore, isFalse);
        expect(secondPage.nextCursor, isNull);

        final byQueue = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
          queueId: fixture.secondaryQueueId,
        );
        expect(byQueue.items.single.reviewId, r2.reviewId);

        final byRating = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
          rating: 4,
        );
        expect(byRating.items.map((r) => r.reviewId).toList(), [
          r2.reviewId,
          r1.reviewId,
        ]);

        final combined = await fixture.admin.listOrganizationReviews(
          orgId: fixture.orgId,
          queueId: fixture.primaryQueueId,
          rating: 4,
        );
        expect(combined.items.single.reviewId, r1.reviewId);

        // Reject cursor reused with different filter.
        await expectLater(
          fixture.admin.listOrganizationReviews(
            orgId: fixture.orgId,
            rating: 4,
            startAfterCursor: firstPage.nextCursor,
          ),
          throwsA(_failure('invalid_input')),
        );
      },
    );

    test(
      'keeps Organization Reviews strictly private to active Org Admin',
      () async {
        await expectLater(
          fixture.staff.listOrganizationReviews(orgId: fixture.orgId),
          throwsA(_failure('forbidden_org_access')),
        );
        await expectLater(
          fixture.otherOrgAdmin.listOrganizationReviews(orgId: fixture.orgId),
          throwsA(_failure('forbidden_org_access')),
        );
        await expectLater(
          fixture.customer.listOrganizationReviews(orgId: fixture.orgId),
          throwsA(_failure('forbidden_role')),
        );
        await expectLater(
          fixture.unauthenticated.listOrganizationReviews(orgId: fixture.orgId),
          throwsA(_failure('unauthenticated')),
        );
      },
    );
  });
}

TypeMatcher<ApiFailure> _failure(String code) =>
    isA<ApiFailure>().having((failure) => failure.errorCode, 'errorCode', code);
