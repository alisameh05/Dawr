import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Aggregated KPI view derived from one or more [DailyQueueStats] rows (PRD R-19).
final class AnalyticsSummary {
  AnalyticsSummary({
    required this.completedCount,
    required this.autoClosedCount,
    required this.missedCount,
    required this.canceledCount,
    required this.totalWaitSeconds,
    required this.waitSampleCount,
    required this.totalValidServiceSeconds,
    required this.validServiceSampleCount,
    required Map<String, int> hourlyCounts,
  }) : hourlyCounts = Map.unmodifiable(hourlyCounts);

  factory AnalyticsSummary.fromStats(Iterable<DailyQueueStats> stats) {
    var completedCount = 0;
    var autoClosedCount = 0;
    var missedCount = 0;
    var canceledCount = 0;
    var totalWaitSeconds = 0;
    var waitSampleCount = 0;
    var totalValidServiceSeconds = 0;
    var validServiceSampleCount = 0;
    final hours = <String, int>{
      for (final key in CairoTime.allHourKeys) key: 0,
    };

    for (final row in stats) {
      completedCount += row.completedCount;
      autoClosedCount += row.autoClosedCount;
      missedCount += row.missedCount;
      canceledCount += row.canceledCount;
      totalWaitSeconds += row.totalWaitSeconds;
      waitSampleCount += row.waitSampleCount;
      totalValidServiceSeconds += row.totalValidServiceSeconds;
      validServiceSampleCount += row.validServiceSampleCount;
      for (final entry in row.hourlyCounts.entries) {
        if (hours.containsKey(entry.key)) {
          hours[entry.key] = hours[entry.key]! + entry.value;
        }
      }
    }

    return AnalyticsSummary(
      completedCount: completedCount,
      autoClosedCount: autoClosedCount,
      missedCount: missedCount,
      canceledCount: canceledCount,
      totalWaitSeconds: totalWaitSeconds,
      waitSampleCount: waitSampleCount,
      totalValidServiceSeconds: totalValidServiceSeconds,
      validServiceSampleCount: validServiceSampleCount,
      hourlyCounts: hours,
    );
  }

  final int completedCount;
  final int autoClosedCount;
  final int missedCount;
  final int canceledCount;
  final int totalWaitSeconds;
  final int waitSampleCount;
  final int totalValidServiceSeconds;
  final int validServiceSampleCount;

  /// Always contains all 24 zero-padded Cairo hour keys `"00"`–`"23"`.
  final Map<String, int> hourlyCounts;

  int get totalServed => completedCount + autoClosedCount;

  /// Denominator for completion and missed rates (excludes `completed_auto_closed`).
  int get eligibleOutcomeCount => completedCount + missedCount + canceledCount;

  bool get hasActivity =>
      totalServed > 0 || missedCount > 0 || canceledCount > 0;

  double? get avgWaitMinutes =>
      waitSampleCount == 0 ? null : totalWaitSeconds / waitSampleCount / 60;

  double? get avgServiceMinutes => validServiceSampleCount == 0
      ? null
      : totalValidServiceSeconds / validServiceSampleCount / 60;

  double? get completionRatePercent => eligibleOutcomeCount == 0
      ? null
      : (completedCount / eligibleOutcomeCount) * 100;

  double? get missedRatePercent => eligibleOutcomeCount == 0
      ? null
      : (missedCount / eligibleOutcomeCount) * 100;

  /// Peak Cairo hour (`0`–`23`) with the highest served count, or `null` when
  /// all 24 hours are zero. The earliest hour wins a tie.
  int? get peakHour {
    var maxCount = 0;
    int? peak;
    for (var hour = 0; hour < CairoTime.allHourKeys.length; hour++) {
      final count = hourlyCounts[CairoTime.allHourKeys[hour]] ?? 0;
      if (count > maxCount) {
        maxCount = count;
        peak = hour;
      }
    }
    return peak;
  }

  /// Served count at [peakHour], or `0` when all 24 hours are zero.
  int get peakHourCount {
    final hour = peakHour;
    return hour == null ? 0 : (hourlyCounts[CairoTime.allHourKeys[hour]] ?? 0);
  }
}

/// One Queue's row in the side-by-side Compare Queues view (PRD R-19).
final class QueueComparisonRow {
  const QueueComparisonRow({
    required this.queueId,
    required this.summary,
    required this.archived,
    this.queue,
  });

  final String queueId;
  final QueueConfig? queue;
  final bool archived;
  final AnalyticsSummary summary;
}

/// Per-Queue breakdown and raw-sum total built from a single all-Queues read
/// (PRD R-19, API-29).
final class AnalyticsComparison {
  AnalyticsComparison({
    required List<QueueComparisonRow> rows,
    required this.total,
  }) : rows = List.unmodifiable(rows);

  factory AnalyticsComparison.fromStats({
    required Iterable<DailyQueueStats> stats,
    required Iterable<QueueConfig> queues,
  }) {
    final queuesById = <String, QueueConfig>{
      for (final queue in queues) queue.queueId: queue,
    };
    final allStats = <DailyQueueStats>[];
    final statsByQueue = <String, List<DailyQueueStats>>{};
    for (final row in stats) {
      allStats.add(row);
      statsByQueue.putIfAbsent(row.queueId, () => []).add(row);
    }

    final candidateIds = <String>{
      for (final queue in queues)
        if (!queue.archived) queue.queueId,
      ...statsByQueue.keys,
    };

    final rows = <QueueComparisonRow>[];
    for (final queueId in candidateIds) {
      final queue = queuesById[queueId];
      final archived = queue?.archived ?? false;
      final summary = AnalyticsSummary.fromStats(
        statsByQueue[queueId] ?? const [],
      );
      if (archived && !summary.hasActivity) continue;
      rows.add(
        QueueComparisonRow(
          queueId: queueId,
          queue: queue,
          archived: archived,
          summary: summary,
        ),
      );
    }

    rows.sort((a, b) {
      if (a.archived != b.archived) return a.archived ? 1 : -1;
      final byServed = b.summary.totalServed.compareTo(a.summary.totalServed);
      if (byServed != 0) return byServed;
      return a.queueId.compareTo(b.queueId);
    });

    // Always aggregate directly from raw stats sums, never averages of averages.
    return AnalyticsComparison(
      rows: rows,
      total: AnalyticsSummary.fromStats(allStats),
    );
  }

  final List<QueueComparisonRow> rows;
  final AnalyticsSummary total;
}
