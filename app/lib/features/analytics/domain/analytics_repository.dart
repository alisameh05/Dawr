import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/cairo_time.dart';

/// Preset Cairo calendar date ranges for Admin Analytics (PRD R-19).
enum AnalyticsDateRange {
  today(1),
  last7Days(7),
  last30Days(30);

  const AnalyticsDateRange(this.dayCount);

  final int dayCount;

  ({String startDateCairo, String endDateCairo}) boundsEndingAt(
    String todayCairo,
  ) => (
    startDateCairo: CairoTime.addDays(todayCairo, -(dayCount - 1)),
    endDateCairo: todayCairo,
  );
}

/// Read-only access to pre-aggregated daily Queue statistics (API-29, AD-06).
abstract interface class AnalyticsRepository {
  /// API-29: query pre-aggregated daily stats ordered ascending by `dateCairo`.
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  });
}
