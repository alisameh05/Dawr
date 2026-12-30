import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test fixture supplied by each [AnalyticsRepository] implementation (fake or
/// SPEC-4.1 FlutterFire) so contract tests stay backend-agnostic.
typedef AnalyticsRepositoryFixture = ({
  String orgId,
  String otherOrgId,
  String primaryQueueId,
  String secondaryQueueId,
  String secondaryQueueCode,
  String archivedQueueId,
  String archivedQueueCode,
  AnalyticsRepository admin,
  AnalyticsRepository otherOrgAdmin,
  AnalyticsRepository staff,
  AnalyticsRepository customer,
  AnalyticsRepository unauthenticated,
  Future<void> Function(DateTime utcInstant) setClock,
  Future<Ticket> Function(String customerUid, String code) joinQueue,
  Future<Ticket> Function(String queueId) callNext,
  Future<Ticket> Function(String queueId) startServing,
  Future<Ticket> Function(String queueId) complete,
  Future<Ticket> Function(String queueId) skip,
  Future<Ticket> Function(String queueId) autoCloseServing,
  Future<void> Function(String customerUid, String ticketId) cancelTicket,
  Future<void> Function(String queueId, QueueStatus status) setQueueStatus,
  Future<void> Function(String queueId) archiveQueue,
  Future<void> Function(String orgId) revokeStaff,
  Future<void> Function() dispose,
});

void defineAnalyticsRepositoryContract({
  required String name,
  required Future<AnalyticsRepositoryFixture> Function() createFixture,
  String? todayCairoOverride,
}) {
  group('$name AnalyticsRepository contract (API-29)', () {
    late AnalyticsRepositoryFixture fixture;

    setUp(() async {
      fixture = await createFixture();
      addTearDown(fixture.dispose);
    });

    test(
      'orders multi-day results ascending by dateCairo and omits empty dates',
      () async {
        // Day 1: 2026-12-18 10:00 Cairo (08:00 UTC)
        await fixture.setClock(DateTime.utc(2026, 12, 18, 8, 0));
        await fixture.joinQueue('c1', 'K7M4P9');
        await fixture.callNext(fixture.primaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 18, 8, 2));
        await fixture.startServing(fixture.primaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 18, 8, 7));
        await fixture.complete(fixture.primaryQueueId);

        // Day 2 (2026-12-19) intentionally has zero activity.

        // Day 3: 2026-12-20 14:00 Cairo (12:00 UTC)
        await fixture.setClock(DateTime.utc(2026, 12, 20, 12, 0));
        await fixture.joinQueue('c2', 'K7M4P9');
        await fixture.callNext(fixture.primaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 20, 12, 2));
        await fixture.startServing(fixture.primaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 20, 12, 7));
        await fixture.complete(fixture.primaryQueueId);

        final rows = await fixture.admin.queryDailyQueueStats(
          orgId: fixture.orgId,
          queueId: fixture.primaryQueueId,
          startDateCairo: '2026-12-18',
          endDateCairo: '2026-12-20',
        );

        expect(rows.map((r) => r.dateCairo).toList(), [
          '2026-12-18',
          '2026-12-20',
        ]);
        expect(rows[0].hourlyCounts['10'], 1);
        expect(rows[1].hourlyCounts['14'], 1);
      },
    );

    test('buckets winter (UTC+2) and DST summer (UTC+3) by joinedAt date and servingStartedAt hour', () async {
      // Winter: 2026-12-20 21:50 UTC = 2026-12-20 23:50 Cairo.
      // Called and served after midnight at 22:10 UTC = 2026-12-21 00:10 Cairo.
      await fixture.setClock(DateTime.utc(2026, 12, 20, 21, 50));
      await fixture.joinQueue('w1', 'K7M4P9');
      await fixture.setClock(DateTime.utc(2026, 12, 20, 22, 9));
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 22, 10));
      await fixture.startServing(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 22, 15));
      await fixture.complete(fixture.primaryQueueId);

      final winterRows = await fixture.admin.queryDailyQueueStats(
        orgId: fixture.orgId,
        queueId: fixture.primaryQueueId,
        startDateCairo: '2026-12-20',
        endDateCairo: '2026-12-21',
      );
      expect(winterRows.single.dateCairo, '2026-12-20');
      expect(winterRows.single.hourlyCounts['00'], 1);

      // Summer DST: 2026-07-15 21:15 UTC = 2026-07-16 00:15 Cairo (EEST UTC+3).
      await fixture.setClock(DateTime.utc(2026, 7, 15, 21, 15));
      await fixture.joinQueue('s1', 'K7M4P9');
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 7, 15, 21, 17));
      await fixture.startServing(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 7, 15, 21, 22));
      await fixture.complete(fixture.primaryQueueId);

      final summerRows = await fixture.admin.queryDailyQueueStats(
        orgId: fixture.orgId,
        queueId: fixture.primaryQueueId,
        startDateCairo: '2026-07-15',
        endDateCairo: '2026-07-16',
      );
      expect(summerRows.single.dateCairo, '2026-07-16');
      expect(summerRows.single.hourlyCounts['00'], 1);
    });

    test('aggregates completed, auto-closed, missed, canceled, and excludes invalid durations', () async {
      // 1. Valid completed (wait 60s, service 300s)
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 0));
      await fixture.joinQueue('t1', 'K7M4P9');
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 1));
      await fixture.startServing(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 6));
      await fixture.complete(fixture.primaryQueueId);

      // 2. Too-short completed (10s < 15s -> excluded from valid service stats)
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 10));
      await fixture.joinQueue('t2', 'K7M4P9');
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 11));
      await fixture.startServing(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 11, 10));
      await fixture.complete(fixture.primaryQueueId);

      // 3. Auto-closed (excluded from valid service stats, included in wait & hourly)
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 20));
      await fixture.joinQueue('t3', 'K7M4P9');
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 7, 22));
      await fixture.startServing(fixture.primaryQueueId);
      await fixture.setClock(DateTime.utc(2026, 12, 20, 11, 25));
      await fixture.autoCloseServing(fixture.primaryQueueId);

      // 4. Missed
      await fixture.setClock(DateTime.utc(2026, 12, 20, 11, 30));
      await fixture.joinQueue('t4', 'K7M4P9');
      await fixture.callNext(fixture.primaryQueueId);
      await fixture.skip(fixture.primaryQueueId);

      // 5. Canceled
      await fixture.setClock(DateTime.utc(2026, 12, 20, 11, 35));
      final canceledTicket = await fixture.joinQueue('t5', 'K7M4P9');
      await fixture.cancelTicket('t5', canceledTicket.ticketId);

      final row = (await fixture.admin.queryDailyQueueStats(
        orgId: fixture.orgId,
        queueId: fixture.primaryQueueId,
        startDateCairo: '2026-12-20',
        endDateCairo: '2026-12-20',
      )).single;

      expect(row.completedCount, 2);
      expect(row.autoClosedCount, 1);
      expect(row.missedCount, 1);
      expect(row.canceledCount, 1);
      expect(row.waitSampleCount, 3);
      expect(row.totalWaitSeconds, 60 + 60 + 120);
      expect(row.validServiceSampleCount, 1);
      expect(row.totalValidServiceSeconds, 300);
      expect(row.hourlyCounts['09'], 3);
    });

    test(
      'Admin filters by specific queueId or all Org queues including archived',
      () async {
        await fixture.setClock(DateTime.utc(2026, 12, 20, 8, 0));
        await fixture.joinQueue('q1_u', 'K7M4P9');
        await fixture.callNext(fixture.primaryQueueId);
        await fixture.startServing(fixture.primaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 20, 8, 5));
        await fixture.complete(fixture.primaryQueueId);

        await fixture.joinQueue('q2_u', fixture.secondaryQueueCode);
        await fixture.callNext(fixture.secondaryQueueId);
        await fixture.startServing(fixture.secondaryQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 20, 8, 10));
        await fixture.complete(fixture.secondaryQueueId);

        await fixture.joinQueue('qa_u', fixture.archivedQueueCode);
        await fixture.callNext(fixture.archivedQueueId);
        await fixture.startServing(fixture.archivedQueueId);
        await fixture.setClock(DateTime.utc(2026, 12, 20, 8, 15));
        await fixture.complete(fixture.archivedQueueId);
        await fixture.setQueueStatus(
          fixture.archivedQueueId,
          QueueStatus.closed,
        );
        await fixture.archiveQueue(fixture.archivedQueueId);

        final allRows = await fixture.admin.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        );
        expect(allRows.map((r) => r.queueId).toSet(), {
          fixture.primaryQueueId,
          fixture.secondaryQueueId,
          fixture.archivedQueueId,
        });

        final archivedOnly = await fixture.admin.queryDailyQueueStats(
          orgId: fixture.orgId,
          queueId: fixture.archivedQueueId,
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        );
        expect(archivedOnly.single.queueId, fixture.archivedQueueId);
        expect(archivedOnly.single.completedCount, 1);
      },
    );

    test(
      'Staff can read only Today for assigned Queue and fails after revocation',
      () async {
        final today = todayCairoOverride ?? '2026-12-20';
        final yesterday = CairoTime.addDays(today, -1);
        final todayStart = todayCairoOverride == null
            ? DateTime.utc(2026, 12, 20, 8, 0)
            : CairoTime.staffReadableUntil(today)
                  .subtract(const Duration(hours: 14));
        await fixture.setClock(todayStart);
        final emptyToday = await fixture.staff.queryDailyQueueStats(
          orgId: fixture.orgId,
          queueId: fixture.primaryQueueId,
          startDateCairo: today,
          endDateCairo: today,
        );
        expect(emptyToday, isEmpty);

        await fixture.joinQueue('s1', 'K7M4P9');
        await fixture.callNext(fixture.primaryQueueId);
        await fixture.startServing(fixture.primaryQueueId);
        await fixture.setClock(todayStart.add(const Duration(minutes: 5)));
        await fixture.complete(fixture.primaryQueueId);

        final todayRows = await fixture.staff.queryDailyQueueStats(
          orgId: fixture.orgId,
          queueId: fixture.primaryQueueId,
          startDateCairo: today,
          endDateCairo: today,
        );
        expect(todayRows.single.completedCount, 1);

        // Yesterday / multi-day denied for Staff.
        await expectLater(
          fixture.staff.queryDailyQueueStats(
            orgId: fixture.orgId,
            queueId: fixture.primaryQueueId,
            startDateCairo: yesterday,
            endDateCairo: today,
          ),
          throwsA(_failure('forbidden_org_access')),
        );
        // All-queues query denied for Staff.
        await expectLater(
          fixture.staff.queryDailyQueueStats(
            orgId: fixture.orgId,
            startDateCairo: today,
            endDateCairo: today,
          ),
          throwsA(_failure('forbidden_org_access')),
        );
        // Unassigned Queue denied for Staff.
        await expectLater(
          fixture.staff.queryDailyQueueStats(
            orgId: fixture.orgId,
            queueId: fixture.secondaryQueueId,
            startDateCairo: today,
            endDateCairo: today,
          ),
          throwsA(_failure('forbidden_org_access')),
        );

        // Instant revocation blocks Staff reads immediately.
        await fixture.revokeStaff(fixture.orgId);
        await expectLater(
          fixture.staff.queryDailyQueueStats(
            orgId: fixture.orgId,
            queueId: fixture.primaryQueueId,
            startDateCairo: today,
            endDateCairo: today,
          ),
          throwsA(_failure('forbidden_org_access')),
        );
      },
    );

    test('enforces caller isolation and rejects invalid date ranges', () async {
      await fixture.setClock(DateTime.utc(2026, 12, 20, 8, 0));
      await expectLater(
        fixture.otherOrgAdmin.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('forbidden_org_access')),
      );
      await expectLater(
        fixture.customer.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('forbidden_role')),
      );
      await expectLater(
        fixture.unauthenticated.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('unauthenticated')),
      );
      await expectLater(
        fixture.admin.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-12-21',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('invalid_input')),
      );
      await expectLater(
        fixture.admin.queryDailyQueueStats(
          orgId: fixture.orgId,
          startDateCairo: '2026-02-30',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('invalid_input')),
      );
    });
  });
}

TypeMatcher<ApiFailure> _failure(String code) =>
    isA<ApiFailure>().having((failure) => failure.errorCode, 'errorCode', code);
