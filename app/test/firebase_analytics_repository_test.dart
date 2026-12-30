import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/analytics/data/firebase_analytics_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final _updatedAt = DateTime.utc(2026, 12, 20, 12, 0);

Map<String, Object?> _statsJson({
  String orgId = 'org_001',
  String queueId = 'que_001',
  String dateCairo = '2026-12-20',
  Object? completedCount = 5,
  Object? autoClosedCount = 1,
  Object? missedCount = 2,
  Object? canceledCount = 1,
  Object? totalWaitSeconds = 1800,
  Object? waitSampleCount = 6,
  Object? totalValidServiceSeconds = 1500,
  Object? validServiceSampleCount = 5,
  Object? hourlyCounts = const {'00': 1, '09': 3, '23': 2},
  Object? updatedAt,
  Map<String, Object?> extra = const {},
}) => {
  'orgId': orgId,
  'queueId': queueId,
  'dateCairo': dateCairo,
  'completedCount': completedCount,
  'autoClosedCount': autoClosedCount,
  'missedCount': missedCount,
  'canceledCount': canceledCount,
  'totalWaitSeconds': totalWaitSeconds,
  'waitSampleCount': waitSampleCount,
  'totalValidServiceSeconds': totalValidServiceSeconds,
  'validServiceSampleCount': validServiceSampleCount,
  'hourlyCounts': hourlyCounts,
  'staffReadableUntil': Timestamp.fromDate(DateTime.utc(2026, 12, 20, 22, 0)),
  'purgeAt': Timestamp.fromDate(DateTime.utc(2027, 12, 20, 22, 0)),
  'updatedAt': updatedAt ?? Timestamp.fromDate(_updatedAt),
  ...extra,
};

final class _FakeAnalyticsReadGateway implements AnalyticsReadGateway {
  final List<DailyQueueStatsQuery> queries = [];
  DailyQueueStatsReadResult nextResult = (
    items: const <DailyQueueStats>[],
    isFromCache: false,
  );
  Object? error;

  @override
  Future<DailyQueueStatsReadResult> queryDailyQueueStats(
    DailyQueueStatsQuery query,
  ) async {
    queries.add(query);
    if (error != null) throw error!;
    return nextResult;
  }
}

void main() {
  late _FakeAnalyticsReadGateway reads;
  String? currentUid;
  late FirebaseAnalyticsRepository repo;

  setUp(() {
    reads = _FakeAnalyticsReadGateway();
    currentUid = 'admin_1';
    repo = FirebaseAnalyticsRepository.fromGateways(
      reads: reads,
      currentUid: () => currentUid,
    );
  });

  group('parseDailyQueueStats', () {
    test('decodes counts, hourlyCounts, UTC updatedAt, and ignores internal fields', () {
      final stats = parseDailyQueueStats(
        _statsJson(
          hourlyCounts: {'00': 1, '09': 3, '23': 2, 'bad': 99},
          extra: {'futureField': 'ignored'},
        ),
      );
      expect(stats.orgId, 'org_001');
      expect(stats.queueId, 'que_001');
      expect(stats.dateCairo, '2026-12-20');
      expect(stats.completedCount, 5);
      expect(stats.autoClosedCount, 1);
      expect(stats.missedCount, 2);
      expect(stats.canceledCount, 1);
      expect(stats.totalWaitSeconds, 1800);
      expect(stats.waitSampleCount, 6);
      expect(stats.totalValidServiceSeconds, 1500);
      expect(stats.validServiceSampleCount, 5);
      expect(stats.hourlyCounts, {'00': 1, '09': 3, '23': 2});
      expect(stats.updatedAt, _updatedAt);
    });

    test('accepts ISO string updatedAt and defaults missing counts/hours', () {
      final stats = parseDailyQueueStats({
        'orgId': 'org_001',
        'queueId': 'que_001',
        'dateCairo': '2026-12-20',
        'updatedAt': _updatedAt.toIso8601String(),
      });
      expect(stats.completedCount, 0);
      expect(stats.autoClosedCount, 0);
      expect(stats.missedCount, 0);
      expect(stats.canceledCount, 0);
      expect(stats.totalWaitSeconds, 0);
      expect(stats.waitSampleCount, 0);
      expect(stats.totalValidServiceSeconds, 0);
      expect(stats.validServiceSampleCount, 0);
      expect(stats.hourlyCounts, isEmpty);
      expect(stats.updatedAt, _updatedAt);
    });

    test(
      'rejects invalid date, negative/non-int counts, and bad hourly values',
      () {
        final invalidDocs = [
          _statsJson(dateCairo: '2026-02-30'),
          _statsJson(completedCount: -1),
          _statsJson(totalWaitSeconds: 12.5),
          _statsJson(hourlyCounts: {'09': -2}),
          _statsJson(hourlyCounts: {'09': '3'}),
          _statsJson(hourlyCounts: 'invalid'),
          {..._statsJson()}..remove('updatedAt'),
        ];
        for (final doc in invalidDocs) {
          expect(
            () => parseDailyQueueStats(doc),
            throwsA(
              isA<ApiFailure>().having(
                (e) => e.errorCode,
                'errorCode',
                'internal_error',
              ),
            ),
          );
        }
      },
    );
  });

  group('FirebaseAnalyticsRepository (API-29)', () {
    test('routes QR-29, QR-30, and QR-31 accurately', () async {
      final sample = parseDailyQueueStats(_statsJson());
      reads.nextResult = (items: [sample], isFromCache: false);

      // Single-day single-queue -> QR-29 direct get
      final singleDay = await repo.queryDailyQueueStats(
        orgId: 'org_001',
        queueId: 'que_001',
        startDateCairo: '2026-12-20',
        endDateCairo: '2026-12-20',
      );
      expect(singleDay, hasLength(1));
      expect(
        reads.queries.last,
        const SingleDayQueueStatsQuery(
          orgId: 'org_001',
          queueId: 'que_001',
          dateCairo: '2026-12-20',
        ),
      );
      expect(
        (reads.queries.last as SingleDayQueueStatsQuery).documentId,
        'que_001_2026-12-20',
      );

      // All-queue single-day or multi-day -> QR-30
      await repo.queryDailyQueueStats(
        orgId: 'org_001',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      expect(
        reads.queries.last,
        const OrgDateRangeStatsQuery(
          orgId: 'org_001',
          startDateCairo: '2026-12-14',
          endDateCairo: '2026-12-20',
        ),
      );

      // Single-queue multi-day -> QR-31
      await repo.queryDailyQueueStats(
        orgId: 'org_001',
        queueId: 'que_001',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      expect(
        reads.queries.last,
        const QueueDateRangeStatsQuery(
          orgId: 'org_001',
          queueId: 'que_001',
          startDateCairo: '2026-12-14',
          endDateCairo: '2026-12-20',
        ),
      );
    });

    test('returns empty list cleanly on missing QR-29 empty day', () async {
      reads.nextResult = (items: const [], isFromCache: false);
      final rows = await repo.queryDailyQueueStats(
        orgId: 'org_001',
        queueId: 'que_001',
        startDateCairo: '2026-12-20',
        endDateCairo: '2026-12-20',
      );
      expect(rows, isEmpty);
      expect(reads.queries.single, isA<SingleDayQueueStatsQuery>());
    });

    test('rejects cached responses as service_unavailable', () async {
      reads.nextResult = (items: const [], isFromCache: true);
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          queueId: 'que_001',
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('service_unavailable')),
      );
    });

    test('enforces auth, input validation, and org/queue isolation', () async {
      currentUid = null;
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('unauthenticated')),
      );
      expect(reads.queries, isEmpty);

      currentUid = 'admin_1';
      for (final badOrgId in ['', '.', '..', 'org/bad', 'org bad']) {
        await expectLater(
          repo.queryDailyQueueStats(
            orgId: badOrgId,
            startDateCairo: '2026-12-20',
            endDateCairo: '2026-12-20',
          ),
          throwsA(
            _failure('invalid_input')
                .having((e) => e.params['field'], 'field', 'orgId'),
          ),
        );
      }
      for (final badQueueId in ['', '.', '..', 'que/bad']) {
        await expectLater(
          repo.queryDailyQueueStats(
            orgId: 'org_001',
            queueId: badQueueId,
            startDateCairo: '2026-12-20',
            endDateCairo: '2026-12-20',
          ),
          throwsA(
            _failure('invalid_input')
                .having((e) => e.params['field'], 'field', 'queueId'),
          ),
        );
      }
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          startDateCairo: '2026-02-30',
          endDateCairo: '2026-12-20',
        ),
        throwsA(
          _failure('invalid_input')
              .having((e) => e.params['field'], 'field', 'startDateCairo'),
        ),
      );
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          startDateCairo: '2026-12-21',
          endDateCairo: '2026-12-20',
        ),
        throwsA(
          _failure('invalid_input')
              .having((e) => e.params['field'], 'field', 'endDateCairo'),
        ),
      );
      expect(reads.queries, isEmpty);

      // Cross-org row mismatch rejected.
      reads.nextResult = (
        items: [parseDailyQueueStats(_statsJson(orgId: 'org_other'))],
        isFromCache: false,
      );
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          queueId: 'que_001',
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('forbidden_org_access')),
      );

      // Mismatched queueId row rejected.
      reads.nextResult = (
        items: [parseDailyQueueStats(_statsJson(queueId: 'que_other'))],
        isFromCache: false,
      );
      await expectLater(
        repo.queryDailyQueueStats(
          orgId: 'org_001',
          queueId: 'que_001',
          startDateCairo: '2026-12-20',
          endDateCairo: '2026-12-20',
        ),
        throwsA(_failure('internal_error')),
      );
    });

    test('query value equality and hashCode hold across subtypes', () {
      const a = SingleDayQueueStatsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        dateCairo: '2026-12-20',
      );
      const b = SingleDayQueueStatsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        dateCairo: '2026-12-20',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);

      const c = OrgDateRangeStatsQuery(
        orgId: 'org_1',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      const d = OrgDateRangeStatsQuery(
        orgId: 'org_1',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      expect(c, d);
      expect(c.hashCode, d.hashCode);

      const e = QueueDateRangeStatsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      const f = QueueDateRangeStatsQuery(
        orgId: 'org_1',
        queueId: 'que_1',
        startDateCairo: '2026-12-14',
        endDateCairo: '2026-12-20',
      );
      expect(e, f);
      expect(e.hashCode, f.hashCode);
    });
  });
}

TypeMatcher<ApiFailure> _failure(String code) =>
    isA<ApiFailure>().having((failure) => failure.errorCode, 'errorCode', code);
