/// Pre-aggregated daily Queue statistics matching API.md `DailyQueueStats` (API-29, DB-12).
final class DailyQueueStats {
  DailyQueueStats({
    required this.orgId,
    required this.queueId,
    required this.dateCairo,
    required this.completedCount,
    required this.autoClosedCount,
    required this.missedCount,
    required this.canceledCount,
    required this.totalWaitSeconds,
    required this.waitSampleCount,
    required this.totalValidServiceSeconds,
    required this.validServiceSampleCount,
    required Map<String, int> hourlyCounts,
    required DateTime updatedAt,
  }) : hourlyCounts = Map.unmodifiable(hourlyCounts),
       updatedAt = updatedAt.toUtc();

  final String orgId;
  final String queueId;
  final String dateCairo;
  final int completedCount;
  final int autoClosedCount;
  final int missedCount;
  final int canceledCount;
  final int totalWaitSeconds;
  final int waitSampleCount;
  final int totalValidServiceSeconds;
  final int validServiceSampleCount;
  final Map<String, int> hourlyCounts;
  final DateTime updatedAt;
}

/// Private, immutable post-service Review matching API.md `Review` (API-30, DB-13).
/// Intentionally carries zero Customer identity fields (TR-14, SC-06).
final class Review {
  Review({
    required this.reviewId,
    required this.orgId,
    required this.queueId,
    required this.ticketId,
    required this.ticketNumber,
    required this.rating,
    required this.comment,
    required DateTime createdAt,
  }) : createdAt = createdAt.toUtc();

  final String reviewId;
  final String orgId;
  final String queueId;
  final String ticketId;
  final String ticketNumber;
  final int rating;
  final String? comment;
  final DateTime createdAt;
}
