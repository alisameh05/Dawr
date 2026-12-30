@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/analytics/data/firebase_analytics_repository.dart';
import 'package:dawr/features/reviews/data/firebase_review_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/analytics_repository_contract.dart';
import 'support/emulator_analytics_review_target.dart';
import 'support/emulator_auth_target.dart';
import 'support/emulator_organization_target.dart';
import 'support/provider_fixture.dart';
import 'support/review_repository_contract.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Exercises [FirebaseAnalyticsRepository] (`API-29`, `QR-29`–`QR-31`) and
/// [FirebaseReviewRepository] (`API-18`, `API-30`, `QR-35`–`QR-38`) against
/// the local Firebase Emulator Suite (Auth `9099`, Firestore `8080` with live
/// Access Rules and all 16 composite indexes, Functions `5001` in
/// `europe-west3`).
///
/// The production [FirestoreAnalyticsReadGateway] and
/// [FirestoreReviewReadGateway] use the Android `FirebaseFirestore` SDK, which
/// cannot run on the host Dart VM; real SDK verification belongs to the Android
/// integration test before the production provider swap (#169).
///
/// Run via:
/// `npx firebase-tools emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/firebase_analytics_review_emulator_test.dart"`
void main() {
  if (!_runEmulatorTests) {
    test(
      'skipped without DAWR_RUN_EMULATOR_TESTS=true',
      () {},
      skip: 'Run inside firebase emulators:exec with DAWR_RUN_EMULATOR_TESTS=true',
    );
    return;
  }

  late EmulatorMockSmtpServer smtp;

  setUpAll(() async {
    smtp = await EmulatorMockSmtpServer.start();
  });

  tearDownAll(() async {
    await smtp.close();
  });

  defineAnalyticsRepositoryContract(
    name: 'Firebase Emulator',
    createFixture: () => createEmulatorAnalyticsFixture(smtp),
    todayCairoOverride: CairoTime.dateString(DateTime.now().toUtc()),
  );

  defineReviewRepositoryContract(
    name: 'Firebase Emulator',
    createFixture: () => createEmulatorReviewFixture(smtp),
    // Real wall-clock Functions HTTP round-trip can take >0ms; leave 2s inside
    // the 24h window while still verifying 24h+1s is strictly rejected.
    exactWindowSlack: const Duration(seconds: 2),
  );

  group('Emulator-specific Analytics & Reviews checks', () {
    late EmulatorAnalyticsReviewEnvironment env;

    setUp(() async {
      env = await EmulatorAnalyticsReviewEnvironment.create(smtp);
      addTearDown(env.dispose);
    });

    test('Staff QR-29 handles empty day, reads Today stats, and is denied on existing prior-day doc', () async {
      final today = CairoTime.dateString(DateTime.now().toUtc());
      final yesterday = CairoTime.addDays(today, -1);

      // Empty day (resource == null): allowed for assigned Staff, returns [].
      final empty = await env.staffAnalytics.queryDailyQueueStats(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        startDateCairo: today,
        endDateCairo: today,
      );
      expect(empty, isEmpty);
      expect(
        env.staffAnalyticsReads.observedQueries.last,
        SingleDayQueueStatsQuery(
          orgId: env.orgId,
          queueId: env.primary.queueId,
          dateCairo: today,
        ),
      );

      // Existing prior-day stats doc (staffReadableUntil < request.time).
      await _writeDailyStatsDoc(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        dateCairo: yesterday,
        completedCount: 3,
      );

      // Staff direct QR-29 get on prior day must be denied by Access Rules.
      await expectLater(
        env.staffAnalytics.queryDailyQueueStats(
          orgId: env.orgId,
          queueId: env.primary.queueId,
          startDateCairo: yesterday,
          endDateCairo: yesterday,
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_org_access',
          ),
        ),
      );

      // Admin direct QR-29 get on prior day succeeds and strips internal fields.
      final adminYesterday = await env.ownerAnalytics.queryDailyQueueStats(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        startDateCairo: yesterday,
        endDateCairo: yesterday,
      );
      expect(adminYesterday.single.completedCount, 3);
      expect(adminYesterday.single.hourlyCounts, {'10': 3});

      // Populate Today via real Callables.
      await env.ownerQueueOps.addWalkInTicket(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        requestId: requestId(901),
      );
      final called = await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        action: AdvanceAction.callNext,
        requestId: requestId(902),
      );
      await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        action: AdvanceAction.startServing,
        ticketId: called.ticket.ticketId,
      );
      await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        action: AdvanceAction.complete,
        ticketId: called.ticket.ticketId,
      );

      final todayRows = await env.staffAnalytics.queryDailyQueueStats(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        startDateCairo: today,
        endDateCairo: today,
      );
      expect(todayRows.single.completedCount, 1);
      expect(todayRows.single.hourlyCounts.values.fold(0, (a, b) => a + b), 1);

      // Customer denied by Access Rules -> forbidden_role.
      await expectLater(
        env.customerAnalytics.queryDailyQueueStats(
          orgId: env.orgId,
          queueId: env.primary.queueId,
          startDateCairo: today,
          endDateCairo: today,
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_role',
          ),
        ),
      );
    });

    test('API-30 executes all four composite-indexed queries (QR-35..QR-38) and paginates 23 reviews with timestamp ties', () async {
      final baseTime = DateTime.utc(2026, 12, 20, 12, 0);
      for (var i = 0; i < 23; i++) {
        // Deliberate createdAt ties across the 20-item page boundary.
        final secondsAgo = i >= 18 && i <= 21 ? 20 : i;
        await _writeReviewDoc(
          reviewId: 'rev_emu_${i.toString().padLeft(2, '0')}',
          orgId: env.orgId,
          queueId: i.isEven ? env.primary.queueId : env.secondary.queueId,
          ticketId: 'tkt_emu_$i',
          ticketNumber: 'A-${(i + 1).toString().padLeft(3, '0')}',
          rating: (i % 5) + 1,
          comment: i % 4 == 0 ? null : 'Feedback $i',
          createdAt: baseTime.subtract(Duration(seconds: secondsAgo)),
        );
      }

      // QR-35: all Org reviews, 20/page + limit(21) + startAfter cursor.
      final page1 = await env.ownerReviews.listOrganizationReviews(
        orgId: env.orgId,
      );
      expect(page1.items, hasLength(20));
      expect(page1.hasMore, isTrue);
      expect(page1.nextCursor, isNotNull);
      expect(
        env.ownerReviewReads.observedQueries.last.query,
        AllOrgReviewsQuery(orgId: env.orgId),
      );
      expect(env.ownerReviewReads.observedQueries.last.limit, 21);
      expect(
        env.ownerReviewReads.observedQueries.last.hasStartAfterCursor,
        isFalse,
      );

      final page2 = await env.ownerReviews.listOrganizationReviews(
        orgId: env.orgId,
        startAfterCursor: page1.nextCursor,
      );
      expect(page2.items, hasLength(3));
      expect(page2.hasMore, isFalse);
      expect(page2.nextCursor, isNull);
      expect(
        env.ownerReviewReads.observedQueries.last.hasStartAfterCursor,
        isTrue,
      );

      final allIds = [
        ...page1.items.map((r) => r.reviewId),
        ...page2.items.map((r) => r.reviewId),
      ];
      expect(allIds.toSet(), hasLength(23));

      // QR-36: filter by queueId.
      final byQueue = await env.ownerReviews.listOrganizationReviews(
        orgId: env.orgId,
        queueId: env.secondary.queueId,
      );
      expect(byQueue.items, hasLength(11));
      expect(
        byQueue.items.every((r) => r.queueId == env.secondary.queueId),
        isTrue,
      );
      expect(
        env.ownerReviewReads.observedQueries.last.query,
        QueueReviewsQuery(orgId: env.orgId, queueId: env.secondary.queueId),
      );

      // QR-37: filter by rating.
      final byRating = await env.ownerReviews.listOrganizationReviews(
        orgId: env.orgId,
        rating: 5,
      );
      expect(byRating.items, hasLength(4));
      expect(byRating.items.every((r) => r.rating == 5), isTrue);
      expect(
        env.ownerReviewReads.observedQueries.last.query,
        RatingReviewsQuery(orgId: env.orgId, rating: 5),
      );

      // QR-38: filter by queueId + rating.
      final combined = await env.ownerReviews.listOrganizationReviews(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        rating: 5,
      );
      expect(combined.items, hasLength(2));
      expect(
        combined.items.every(
          (r) => r.queueId == env.primary.queueId && r.rating == 5,
        ),
        isTrue,
      );
      expect(
        env.ownerReviewReads.observedQueries.last.query,
        QueueRatingReviewsQuery(
          orgId: env.orgId,
          queueId: env.primary.queueId,
          rating: 5,
        ),
      );

      // Staff and Customer denials enforced by live Access Rules.
      await expectLater(
        env.staffReviews.listOrganizationReviews(orgId: env.orgId),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_org_access',
          ),
        ),
      );
      await expectLater(
        env.customerReviews.listOrganizationReviews(orgId: env.orgId),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_role',
          ),
        ),
      );
    });
  });
}

Future<void> _writeDailyStatsDoc({
  required String orgId,
  required String queueId,
  required String dateCairo,
  required int completedCount,
}) async {
  final dayEnd = CairoTime.staffReadableUntil(dateCairo);
  final purgeAt = dayEnd.add(const Duration(days: 365));
  await _patchOwnerDoc('dailyQueueStats/${queueId}_$dateCairo', {
    'orgId': {'stringValue': orgId},
    'queueId': {'stringValue': queueId},
    'dateCairo': {'stringValue': dateCairo},
    'completedCount': {'integerValue': completedCount.toString()},
    'autoClosedCount': {'integerValue': '0'},
    'missedCount': {'integerValue': '0'},
    'canceledCount': {'integerValue': '0'},
    'totalWaitSeconds': {'integerValue': '900'},
    'waitSampleCount': {'integerValue': completedCount.toString()},
    'totalValidServiceSeconds': {'integerValue': '600'},
    'validServiceSampleCount': {'integerValue': completedCount.toString()},
    'hourlyCounts': {
      'mapValue': {
        'fields': {
          '10': {'integerValue': completedCount.toString()},
        },
      },
    },
    'staffReadableUntil': {'timestampValue': dayEnd.toIso8601String()},
    'purgeAt': {'timestampValue': purgeAt.toIso8601String()},
    'updatedAt': {
      'timestampValue': dayEnd
          .subtract(const Duration(hours: 2))
          .toIso8601String(),
    },
  });
}

Future<void> _writeReviewDoc({
  required String reviewId,
  required String orgId,
  required String queueId,
  required String ticketId,
  required String ticketNumber,
  required int rating,
  required String? comment,
  required DateTime createdAt,
}) => _patchOwnerDoc('reviews/$reviewId', {
  'reviewId': {'stringValue': reviewId},
  'orgId': {'stringValue': orgId},
  'queueId': {'stringValue': queueId},
  'ticketId': {'stringValue': ticketId},
  'ticketNumber': {'stringValue': ticketNumber},
  'rating': {'integerValue': rating.toString()},
  'comment': comment == null
      ? const {'nullValue': null}
      : {'stringValue': comment},
  'createdAt': {'timestampValue': createdAt.toUtc().toIso8601String()},
});

Future<void> _patchOwnerDoc(String path, Map<String, Object?> fields) async {
  final http = HttpClient();
  try {
    final uri = Uri.parse(
      '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/$path',
    );
    final req = await http.patchUrl(uri);
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
    req.write(jsonEncode({'fields': fields}));
    final res = await req.close();
    final body = await utf8.decoder.bind(res).join();
    if (res.statusCode >= 400) {
      throw StateError(
        'Admin REST patch $path failed (${res.statusCode}): $body',
      );
    }
  } finally {
    http.close(force: true);
  }
}
