import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/field_patch.dart';

const queueRejoinCooldown = Duration(minutes: 5);

/// How many active Tickets a Customer may hold at once (R-08).
const activeTicketLimit = 3;

/// Default and bounds for the approaching-turn threshold (R-05, DB-09).
const defaultAlertThreshold = 2;
const minAlertThreshold = 1;
const maxAlertThreshold = 10;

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
    this.alertThreshold = defaultAlertThreshold,
    required this.capacityCap,
    required this.countedSessionTickets,
    required List<String> waitingTicketIds,
    required this.nowServingNumber,
    required this.activeTicketStatus,
    required DateTime updatedAt,
  }) : waitingTicketIds = List.unmodifiable(waitingTicketIds),
       updatedAt = updatedAt.toUtc();

  /// Decodes a `DB-09` / `API-24` map without Firebase SDK dependencies (AD-11).
  ///
  /// Defaults [alertThreshold] to [defaultAlertThreshold] (`2`) when absent,
  /// `null`, or outside `1`–`10` for forward compatibility with older docs.
  /// Unknown keys are ignored per `API.md` versioning rules.
  factory PublicQueueProjection.fromMap(Map<String, Object?> data) =>
      PublicQueueProjection(
        queueId: _requiredString(data, 'queueId'),
        orgId: _requiredString(data, 'orgId'),
        orgNameAr: _optionalString(data, 'orgNameAr'),
        orgNameEn: _optionalString(data, 'orgNameEn'),
        queueNameAr: _optionalString(data, 'queueNameAr'),
        queueNameEn: _optionalString(data, 'queueNameEn'),
        status: _requiredEnum(data, 'status', QueueStatus.values),
        sessionId: _optionalString(data, 'sessionId'),
        effectiveAvgServiceMinutes: _requiredDouble(
          data,
          'effectiveAvgServiceMinutes',
        ),
        alertThreshold: decodeAlertThreshold(data['alertThreshold']),
        capacityCap: _optionalInt(data, 'capacityCap'),
        countedSessionTickets: _requiredInt(data, 'countedSessionTickets'),
        waitingTicketIds: _requiredStringList(data, 'waitingTicketIds'),
        nowServingNumber: _optionalString(data, 'nowServingNumber'),
        activeTicketStatus: _optionalEnum(
          data,
          'activeTicketStatus',
          ActiveTicketStatus.values,
        ),
        updatedAt: _requiredUtcDateTime(data, 'updatedAt'),
      );

  /// Returns [raw] when it is an integer within `1`–`10`; otherwise falls back
  /// to [defaultAlertThreshold] (`2`).
  static int decodeAlertThreshold(Object? raw) =>
      raw is int && raw >= minAlertThreshold && raw <= maxAlertThreshold
      ? raw
      : defaultAlertThreshold;

  final String queueId;
  final String orgId;
  final String? orgNameAr;
  final String? orgNameEn;
  final String? queueNameAr;
  final String? queueNameEn;
  final QueueStatus status;
  final String? sessionId;
  final double effectiveAvgServiceMinutes;
  final int alertThreshold;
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

String _requiredString(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value is String) return value;
  throw FormatException('Expected string for "$key".');
}

String? _optionalString(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Expected nullable string for "$key".');
}

int _requiredInt(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value is int) return value;
  throw FormatException('Expected integer for "$key".');
}

int? _optionalInt(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value == null) return null;
  if (value is int) return value;
  throw FormatException('Expected nullable integer for "$key".');
}

double _requiredDouble(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value is num && value.isFinite) return value.toDouble();
  throw FormatException('Expected finite number for "$key".');
}

List<String> _requiredStringList(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value is List) {
    return [
      for (final item in value)
        if (item is String)
          item
        else
          throw FormatException('Expected string element in "$key".'),
    ];
  }
  throw FormatException('Expected list of strings for "$key".');
}

T _requiredEnum<T extends Enum>(
  Map<String, Object?> data,
  String key,
  List<T> values,
) {
  final value = data[key];
  if (value is String) {
    for (final entry in values) {
      if (entry.name == value) return entry;
    }
  }
  throw FormatException('Expected valid ${T.toString()} for "$key".');
}

T? _optionalEnum<T extends Enum>(
  Map<String, Object?> data,
  String key,
  List<T> values,
) {
  final value = data[key];
  if (value == null) return null;
  return _requiredEnum(data, key, values);
}

DateTime _requiredUtcDateTime(Map<String, Object?> data, String key) {
  final value = data[key];
  if (value is DateTime) return value.toUtc();
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toUtc();
  }
  throw FormatException('Expected DateTime or ISO 8601 string for "$key".');
}
