import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/field_patch.dart';

const queueRejoinCooldown = Duration(minutes: 5);

/// How many active Tickets a Customer may hold at once (R-08).
const activeTicketLimit = 3;

/// Queue status from the API.md shared objects.
enum QueueStatus { open, paused, draining, closed }

/// Ticket status from the API.md shared objects.
enum TicketStatus {
  waiting('waiting'),
  called('called'),
  serving('serving'),
  completed('completed'),
  completedAutoClosed('completed_auto_closed'),
  missed('missed'),
  canceled('canceled');

  const TicketStatus(this.wireValue);

  final String wireValue;

  bool get isActive => switch (this) {
    waiting || called || serving => true,
    _ => false,
  };

  bool get isCompleted => switch (this) {
    completed || completedAutoClosed => true,
    _ => false,
  };

  /// The Customer can cancel it, and deleting their account does (API-03).
  bool get canBeCanceled => switch (this) {
    waiting || called => true,
    _ => false,
  };

  /// Only Staff can act on it, and only on a Missed Ticket.
  bool get canBeRecalled => this == missed;
}

/// The status of the single active service slot in a Public Queue Projection.
enum ActiveTicketStatus { called, serving }

enum OrganizationCategory {
  universityOffice('university_office'),
  clinic('clinic'),
  barbershop('barbershop'),
  serviceCenter('service_center'),
  other('other');

  const OrganizationCategory(this.wireValue);

  final String wireValue;
}

final class Organization {
  Organization({
    required this.orgId,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.adminUid,
    required this.activeQueueCount,
    required this.staffCount,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc();

  final String orgId;
  final String? nameAr;
  final String? nameEn;
  final OrganizationCategory category;
  final String adminUid;
  final int activeQueueCount;
  final int staffCount;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class QueueConfig {
  QueueConfig({
    required this.queueId,
    required this.orgId,
    required this.nameAr,
    required this.nameEn,
    required this.prefix,
    required this.fallbackCode,
    required this.qrUrl,
    required this.status,
    required this.archived,
    required this.defaultServiceMinutes,
    required this.alertThreshold,
    required this.graceTimerMinutes,
    required this.capacityCap,
    required this.effectiveAvgServiceMinutes,
    required this.currentSessionId,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc();

  final String queueId;
  final String orgId;
  final String? nameAr;
  final String? nameEn;
  final String prefix;
  final String fallbackCode;
  final String qrUrl;
  final QueueStatus status;
  final bool archived;
  final int defaultServiceMinutes;
  final int alertThreshold;
  final int graceTimerMinutes;
  final int? capacityCap;
  final double effectiveAvgServiceMinutes;
  final String? currentSessionId;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class QueuePreview {
  const QueuePreview({
    required this.queueId,
    required this.orgId,
    required this.orgNameAr,
    required this.orgNameEn,
    required this.queueNameAr,
    required this.queueNameEn,
    required this.status,
    required this.waitingCount,
    required this.hasActiveTicket,
    required this.effectiveAvgServiceMinutes,
    required this.capacityCap,
    required this.countedSessionTickets,
    required this.existingTicketId,
  });

  final String queueId;
  final String orgId;
  final String? orgNameAr;
  final String? orgNameEn;
  final String? queueNameAr;
  final String? queueNameEn;
  final QueueStatus status;
  final int waitingCount;
  final bool hasActiveTicket;
  final double effectiveAvgServiceMinutes;
  final int? capacityCap;
  final int countedSessionTickets;
  final String? existingTicketId;
}

final class PublicQueueProjection {
  PublicQueueProjection({
    required this.queueId,
    required this.orgId,
    required this.orgNameAr,
    required this.orgNameEn,
    required this.queueNameAr,
    required this.queueNameEn,
    required this.status,
    required this.sessionId,
    required this.effectiveAvgServiceMinutes,
    required this.capacityCap,
    required this.countedSessionTickets,
    required List<String> waitingTicketIds,
    required this.nowServingNumber,
    required this.activeTicketStatus,
    required DateTime updatedAt,
  }) : waitingTicketIds = List.unmodifiable(waitingTicketIds),
       updatedAt = updatedAt.toUtc();

  final String queueId;
  final String orgId;
  final String? orgNameAr;
  final String? orgNameEn;
  final String? queueNameAr;
  final String? queueNameEn;
  final QueueStatus status;
  final String? sessionId;
  final double effectiveAvgServiceMinutes;
  final int? capacityCap;
  final int countedSessionTickets;
  final List<String> waitingTicketIds;
  final String? nowServingNumber;
  final ActiveTicketStatus? activeTicketStatus;
  final DateTime updatedAt;

  BilingualName get venueName =>
      BilingualName(arabic: orgNameAr, english: orgNameEn);
  BilingualName get queueName =>
      BilingualName(arabic: queueNameAr, english: queueNameEn);
}

final class Ticket {
  Ticket({
    required this.ticketId,
    required this.queueId,
    required this.orgId,
    required this.sessionId,
    required this.orgNameAr,
    required this.orgNameEn,
    required this.queueNameAr,
    required this.queueNameEn,
    required this.ticketNumber,
    required this.sequenceNumber,
    required this.isWalkIn,
    required this.customerUid,
    required this.displayLabel,
    required this.status,
    required DateTime joinedAt,
    DateTime? calledAt,
    DateTime? graceExpiresAt,
    DateTime? servingStartedAt,
    DateTime? completedAt,
    DateTime? finalizedAt,
    this.waitDurationSeconds,
    this.serviceDurationSeconds,
    this.reviewed = false,
  }) : joinedAt = joinedAt.toUtc(),
       calledAt = calledAt?.toUtc(),
       graceExpiresAt = graceExpiresAt?.toUtc(),
       servingStartedAt = servingStartedAt?.toUtc(),
       completedAt = completedAt?.toUtc(),
       finalizedAt = finalizedAt?.toUtc();

  final String ticketId;
  final String queueId;
  final String orgId;
  final String sessionId;
  final String? orgNameAr;
  final String? orgNameEn;
  final String? queueNameAr;
  final String? queueNameEn;
  final String ticketNumber;
  final int sequenceNumber;
  final bool isWalkIn;
  final String? customerUid;
  final String? displayLabel;
  final TicketStatus status;
  final DateTime joinedAt;
  final DateTime? calledAt;
  final DateTime? graceExpiresAt;
  final DateTime? servingStartedAt;
  final DateTime? completedAt;
  final DateTime? finalizedAt;
  final int? waitDurationSeconds;
  final int? serviceDurationSeconds;
  final bool reviewed;

  BilingualName get venueName =>
      BilingualName(arabic: orgNameAr, english: orgNameEn);
  BilingualName get queueName =>
      BilingualName(arabic: queueNameAr, english: queueNameEn);

  Ticket copyWith({
    required TicketStatus status,
    FieldPatch<String?> customerUid = const FieldPatch.keep(),
    FieldPatch<String?> displayLabel = const FieldPatch.keep(),
    DateTime? calledAt,
    DateTime? graceExpiresAt,
    DateTime? servingStartedAt,
    DateTime? completedAt,
    DateTime? finalizedAt,
    int? waitDurationSeconds,
    int? serviceDurationSeconds,
    bool? reviewed,
  }) => Ticket(
    ticketId: ticketId,
    queueId: queueId,
    orgId: orgId,
    sessionId: sessionId,
    orgNameAr: orgNameAr,
    orgNameEn: orgNameEn,
    queueNameAr: queueNameAr,
    queueNameEn: queueNameEn,
    ticketNumber: ticketNumber,
    sequenceNumber: sequenceNumber,
    isWalkIn: isWalkIn,
    customerUid: customerUid.or(this.customerUid),
    displayLabel: displayLabel.or(this.displayLabel),
    status: status,
    joinedAt: joinedAt,
    calledAt: calledAt ?? this.calledAt,
    graceExpiresAt: status == TicketStatus.called
        ? graceExpiresAt ?? this.graceExpiresAt
        : null,
    servingStartedAt: servingStartedAt ?? this.servingStartedAt,
    completedAt: completedAt ?? this.completedAt,
    finalizedAt: status.isActive ? null : finalizedAt ?? this.finalizedAt,
    waitDurationSeconds: waitDurationSeconds ?? this.waitDurationSeconds,
    serviceDurationSeconds:
        serviceDurationSeconds ?? this.serviceDurationSeconds,
    reviewed: reviewed ?? this.reviewed,
  );
}
