import 'dart:math' as math;

import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// In-app Customer visit history retention window (PRD R-20, TR-11).
const historyRetentionWindow = Duration(days: 365);

/// Wait time in whole minutes (minimum 1) only when the Customer was served
/// (`completed` or `completed_auto_closed`).
int? visitWaitMinutes(Ticket ticket) {
  final seconds = ticket.waitDurationSeconds;
  if (!ticket.status.isCompleted || seconds == null) return null;
  return math.max(1, (seconds / 60).round());
}

/// Whether [ticket] falls strictly inside the 12-month retention window at [now].
bool isWithinHistoryRetention(Ticket ticket, DateTime now) {
  final finalizedAt = ticket.finalizedAt;
  if (finalizedAt == null) return false;
  final cutoff = now.toUtc().subtract(historyRetentionWindow);
  return finalizedAt.isAfter(cutoff);
}

/// One `Africa/Cairo` calendar day section of finalized visits.
final class VisitDateGroup {
  VisitDateGroup({
    required this.dateCairo,
    required this.isToday,
    required List<Ticket> visits,
  }) : visits = List.unmodifiable(visits);

  final String dateCairo;
  final bool isToday;
  final List<Ticket> visits;
}

/// Filters out visits older than 12 months and groups the remainder by
/// `Africa/Cairo` calendar date, preserving incoming newest-first order.
List<VisitDateGroup> groupVisitsByCairoDate(
  Iterable<Ticket> tickets, {
  required DateTime now,
}) {
  final todayCairo = CairoTime.dateString(now);
  final grouped = <String, List<Ticket>>{};
  for (final ticket in tickets) {
    if (!isWithinHistoryRetention(ticket, now)) continue;
    final dateCairo = CairoTime.dateString(ticket.finalizedAt!);
    grouped.putIfAbsent(dateCairo, () => <Ticket>[]).add(ticket);
  }
  return List.unmodifiable([
    for (final entry in grouped.entries)
      VisitDateGroup(
        dateCairo: entry.key,
        isToday: entry.key == todayCairo,
        visits: entry.value,
      ),
  ]);
}
