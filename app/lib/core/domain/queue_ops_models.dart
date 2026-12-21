import 'package:dawr/core/domain/ticket_models.dart';

/// API-20 `action` values (R-14).
enum QueueTransitionAction {
  open('open'),
  pause('pause'),
  resume('resume'),
  closeDrain('closeDrain'),
  closeCancel('closeCancel');

  const QueueTransitionAction(this.wireValue);

  final String wireValue;
}

/// API-21 `action` values (R-12, R-15).
enum AdvanceAction {
  callNext('callNext'),
  startServing('startServing'),
  complete('complete'),
  skip('skip'),
  recall('recall');

  const AdvanceAction(this.wireValue);

  final String wireValue;
}

/// API-20 response.
final class QueueTransitionResult {
  QueueTransitionResult({
    required this.queueId,
    required this.status,
    required this.sessionId,
    required this.canceledTicketCount,
    required DateTime updatedAt,
  }) : updatedAt = updatedAt.toUtc();

  final String queueId;
  final QueueStatus status;
  final String? sessionId;
  final int canceledTicketCount;
  final DateTime updatedAt;
}

/// API-21 response.
final class AdvanceTicketResult {
  const AdvanceTicketResult({
    required this.ticket,
    required this.queueStatus,
    required this.effectiveAvgServiceMinutes,
  });

  final Ticket ticket;
  final QueueStatus queueStatus;
  final double effectiveAvgServiceMinutes;
}

/// Longest Walk-in label API-19 accepts, in characters.
const walkInLabelMaxLength = 40;
