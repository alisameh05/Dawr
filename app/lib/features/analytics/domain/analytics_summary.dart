import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/cairo_time.dart';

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
}
