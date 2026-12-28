import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/analytics/domain/analytics_summary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  QueueConfig makeQueue(String id, {bool archived = false}) {
    final now = DateTime.utc(2026, 12, 20, 8);
    return QueueConfig(
      queueId: id,
      orgId: 'org_1',
      nameAr: 'طابور $id',
      nameEn: 'Queue $id',
      prefix: 'A',
      fallbackCode: 'K7M4P9',
      qrUrl: 'https://dawr.app/q/K7M4P9',
      status: archived ? QueueStatus.closed : QueueStatus.open,
      archived: archived,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: archived ? null : 'ses_$id',
      createdAt: now,
      updatedAt: now,
    );
  }

  test('aggregates multiple days and queues per PRD R-19 formulas', () {
    final stats = [
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_1',
        dateCairo: '2026-12-19',
        completedCount: 80,
        autoClosedCount: 4,
        missedCount: 2,
        canceledCount: 2,
        totalWaitSeconds: 40320,
        waitSampleCount: 84,
        totalValidServiceSeconds: 19200,
        validServiceSampleCount: 80,
        hourlyCounts: const {'09': 30, '10': 54},
        updatedAt: DateTime.utc(2026, 12, 19, 18),
      ),
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_2',
        dateCairo: '2026-12-20',
        completedCount: 40,
        autoClosedCount: 2,
        missedCount: 1,
        canceledCount: 0,
        totalWaitSeconds: 20160,
        waitSampleCount: 42,
        totalValidServiceSeconds: 9600,
        validServiceSampleCount: 40,
        hourlyCounts: const {'10': 20, '14': 22},
        updatedAt: DateTime.utc(2026, 12, 20, 16),
      ),
    ];

    final summary = AnalyticsSummary.fromStats(stats);

    expect(summary.hasActivity, isTrue);
    expect(summary.completedCount, 120);
    expect(summary.autoClosedCount, 6);
    expect(summary.totalServed, 126);
    expect(summary.missedCount, 3);
    expect(summary.canceledCount, 2);
    expect(summary.eligibleOutcomeCount, 125);
    expect(summary.avgWaitMinutes, closeTo(8.0, 0.0001));
    expect(summary.avgServiceMinutes, closeTo(4.0, 0.0001));
    expect(summary.completionRatePercent, closeTo(96.0, 0.0001));
    expect(summary.missedRatePercent, closeTo(2.4, 0.0001));
    expect(summary.peakHour, 10);
    expect(summary.peakHourCount, 74);
    expect(summary.hourlyCounts.length, 24);
    expect(summary.hourlyCounts['00'], 0);
    expect(summary.hourlyCounts['09'], 30);
    expect(summary.hourlyCounts['10'], 74);
    expect(summary.hourlyCounts['14'], 22);
    expect(summary.hourlyCounts['23'], 0);
  });

  test('zero-activity stats return null rates/averages and 24 zero hours', () {
    final summary = AnalyticsSummary.fromStats(const []);

    expect(summary.hasActivity, isFalse);
    expect(summary.totalServed, 0);
    expect(summary.eligibleOutcomeCount, 0);
    expect(summary.avgWaitMinutes, isNull);
    expect(summary.avgServiceMinutes, isNull);
    expect(summary.completionRatePercent, isNull);
    expect(summary.missedRatePercent, isNull);
    expect(summary.peakHour, isNull);
    expect(summary.peakHourCount, 0);
    expect(summary.hourlyCounts.length, 24);
    expect(summary.hourlyCounts.values.every((count) => count == 0), isTrue);
  });

  test(
    'only auto-closed visits have activity but null rates and avg service',
    () {
      final summary = AnalyticsSummary.fromStats([
        DailyQueueStats(
          orgId: 'org_1',
          queueId: 'q_1',
          dateCairo: '2026-12-20',
          completedCount: 0,
          autoClosedCount: 2,
          missedCount: 0,
          canceledCount: 0,
          totalWaitSeconds: 600,
          waitSampleCount: 2,
          totalValidServiceSeconds: 0,
          validServiceSampleCount: 0,
          hourlyCounts: const {'11': 2},
          updatedAt: DateTime.utc(2026, 12, 20, 15),
        ),
      ]);

      expect(summary.hasActivity, isTrue);
      expect(summary.totalServed, 2);
      expect(summary.eligibleOutcomeCount, 0);
      expect(summary.avgWaitMinutes, closeTo(5.0, 0.0001));
      expect(summary.avgServiceMinutes, isNull);
      expect(summary.completionRatePercent, isNull);
      expect(summary.missedRatePercent, isNull);
      expect(summary.peakHour, 11);
      expect(summary.peakHourCount, 2);
    },
  );

  test('earliest Cairo hour wins a peak tie', () {
    final summary = AnalyticsSummary.fromStats([
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_1',
        dateCairo: '2026-12-20',
        completedCount: 6,
        autoClosedCount: 0,
        missedCount: 0,
        canceledCount: 0,
        totalWaitSeconds: 1800,
        waitSampleCount: 6,
        totalValidServiceSeconds: 1200,
        validServiceSampleCount: 6,
        hourlyCounts: const {'09': 3, '14': 3},
        updatedAt: DateTime.utc(2026, 12, 20, 16),
      ),
    ]);

    expect(summary.peakHour, 9);
    expect(summary.peakHourCount, 3);
  });

  test('ignores out-of-range hour keys when normalizing to 24 Cairo hours', () {
    final summary = AnalyticsSummary.fromStats([
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_1',
        dateCairo: '2026-12-20',
        completedCount: 1,
        autoClosedCount: 0,
        missedCount: 0,
        canceledCount: 0,
        totalWaitSeconds: 60,
        waitSampleCount: 1,
        totalValidServiceSeconds: 120,
        validServiceSampleCount: 1,
        hourlyCounts: const {'09': 1, '24': 5, 'bad': 2},
        updatedAt: DateTime.utc(2026, 12, 20, 10),
      ),
    ]);

    expect(summary.hourlyCounts.length, 24);
    expect(summary.hourlyCounts['09'], 1);
    expect(summary.hourlyCounts.values.fold(0, (a, b) => a + b), 1);
  });

  test('AnalyticsComparison totals from raw sums and handles idle active and archived queues', () {
    final queues = [
      makeQueue('q_small'),
      makeQueue('q_large'),
      makeQueue('q_idle'),
      makeQueue('q_archived_active', archived: true),
      makeQueue('q_archived_empty', archived: true),
    ];
    final stats = [
      // 1 completed, 10 min wait, 100% completion rate.
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_small',
        dateCairo: '2026-12-20',
        completedCount: 1,
        autoClosedCount: 0,
        missedCount: 0,
        canceledCount: 0,
        totalWaitSeconds: 600,
        waitSampleCount: 1,
        totalValidServiceSeconds: 300,
        validServiceSampleCount: 1,
        hourlyCounts: const {'09': 1},
        updatedAt: DateTime.utc(2026, 12, 20, 10),
      ),
      // 9 completed, 2 min wait, 10 missed -> 9/19 completion rate.
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_large',
        dateCairo: '2026-12-20',
        completedCount: 9,
        autoClosedCount: 0,
        missedCount: 10,
        canceledCount: 0,
        totalWaitSeconds: 1080,
        waitSampleCount: 9,
        totalValidServiceSeconds: 2160,
        validServiceSampleCount: 9,
        hourlyCounts: const {'10': 9},
        updatedAt: DateTime.utc(2026, 12, 20, 12),
      ),
      // Archived queue with historical activity.
      DailyQueueStats(
        orgId: 'org_1',
        queueId: 'q_archived_active',
        dateCairo: '2026-12-18',
        completedCount: 2,
        autoClosedCount: 0,
        missedCount: 0,
        canceledCount: 0,
        totalWaitSeconds: 240,
        waitSampleCount: 2,
        totalValidServiceSeconds: 480,
        validServiceSampleCount: 2,
        hourlyCounts: const {'11': 2},
        updatedAt: DateTime.utc(2026, 12, 18, 12),
      ),
    ];

    final comparison = AnalyticsComparison.fromStats(
      stats: stats,
      queues: queues,
    );

    // Active rows ordered by served desc, idle active included, empty archived excluded.
    expect(comparison.rows.map((r) => r.queueId), [
      'q_large',
      'q_small',
      'q_idle',
      'q_archived_active',
    ]);
    expect(
      comparison.rows
          .firstWhere((r) => r.queueId == 'q_idle')
          .summary
          .hasActivity,
      isFalse,
    );
    expect(
      comparison.rows
          .firstWhere((r) => r.queueId == 'q_archived_active')
          .archived,
      isTrue,
    );

    // Raw-sum totals: (600 + 1080 + 240) / 12 / 60 = 2.6667 min (NOT naive mean of 10, 2, 2 = 4.67).
    expect(comparison.total.totalServed, 12);
    expect(comparison.total.avgWaitMinutes, closeTo(1920 / 12 / 60, 0.0001));
    // Completion rate: 12 / (12 + 10) = 54.5455% (NOT naive mean of 100%, 47.4%, 100%).
    expect(
      comparison.total.completionRatePercent,
      closeTo((12 / 22) * 100, 0.0001),
    );
    expect(comparison.total.avgServiceMinutes, closeTo(2940 / 12 / 60, 0.0001));
  });
}
