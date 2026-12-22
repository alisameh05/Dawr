import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/features/analytics/domain/analytics_summary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    expect(summary.hourlyCounts.length, 24);
    expect(summary.hourlyCounts.values.every((count) => count == 0), isTrue);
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
}
