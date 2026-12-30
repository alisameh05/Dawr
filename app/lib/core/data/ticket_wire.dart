import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Decodes a [QueuePreview] from `API-15` (`lookupQueue`) Callable JSON,
/// ignoring unknown keys for forward compatibility.
QueuePreview parseQueuePreview(Map<String, Object?> map) {
  final status = parseQueueStatusWire(
    readOptionalNonEmptyString(map, 'status'),
  );
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final hasActiveTicket = map['hasActiveTicket'];
  if (hasActiveTicket is! bool) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return QueuePreview(
    queueId: requireNonEmptyString(map, 'queueId'),
    orgId: requireNonEmptyString(map, 'orgId'),
    orgNameAr: readOptionalNonEmptyString(map, 'orgNameAr'),
    orgNameEn: readOptionalNonEmptyString(map, 'orgNameEn'),
    queueNameAr: readOptionalNonEmptyString(map, 'queueNameAr'),
    queueNameEn: readOptionalNonEmptyString(map, 'queueNameEn'),
    status: status,
    waitingCount: _requireInt(map, 'waitingCount'),
    hasActiveTicket: hasActiveTicket,
    effectiveAvgServiceMinutes: _requireDouble(
      map,
      'effectiveAvgServiceMinutes',
    ),
    capacityCap: _readOptionalInt(map, 'capacityCap'),
    countedSessionTickets: _readIntOrZero(map, 'countedSessionTickets'),
    existingTicketId: readOptionalNonEmptyString(map, 'existingTicketId'),
  );
}

/// Decodes a [PublicQueueProjection] from a Firestore
/// `publicQueueProjections/{queueId}` snapshot (`DB-09`, `QR-19`), parsing
/// `Timestamp`/ISO strings to UTC [DateTime], defaulting absent/invalid
/// `alertThreshold` to [defaultAlertThreshold] (`2`), and ignoring unknown
/// keys for forward compatibility.
PublicQueueProjection parsePublicQueueProjection(
  Map<String, Object?> map, {
  String? fallbackQueueId,
}) {
  final queueId = readOptionalNonEmptyString(map, 'queueId') ?? fallbackQueueId;
  if (queueId == null || queueId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final status = parseQueueStatusWire(
    readOptionalNonEmptyString(map, 'status'),
  );
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final rawActiveStatus = readOptionalNonEmptyString(map, 'activeTicketStatus');
  final activeTicketStatus = rawActiveStatus == null
      ? null
      : _parseActiveTicketStatus(rawActiveStatus);
  if (rawActiveStatus != null && activeTicketStatus == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return PublicQueueProjection(
    queueId: queueId,
    orgId: requireNonEmptyString(map, 'orgId'),
    orgNameAr: readOptionalNonEmptyString(map, 'orgNameAr'),
    orgNameEn: readOptionalNonEmptyString(map, 'orgNameEn'),
    queueNameAr: readOptionalNonEmptyString(map, 'queueNameAr'),
    queueNameEn: readOptionalNonEmptyString(map, 'queueNameEn'),
    status: status,
    sessionId: readOptionalNonEmptyString(map, 'sessionId'),
    effectiveAvgServiceMinutes: _requireDouble(
      map,
      'effectiveAvgServiceMinutes',
    ),
    alertThreshold: _decodeAlertThreshold(map['alertThreshold']),
    capacityCap: _readOptionalInt(map, 'capacityCap'),
    countedSessionTickets: _readIntOrZero(map, 'countedSessionTickets'),
    waitingTicketIds: readStringList(map, 'waitingTicketIds'),
    nowServingNumber: readOptionalNonEmptyString(map, 'nowServingNumber'),
    activeTicketStatus: activeTicketStatus,
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

/// Decodes a [Ticket] from Callable JSON (`API-16`, `API-17`, `API-19`,
/// `API-21`) or a Firestore `tickets/{ticketId}` snapshot (`DB-10`,
/// `QR-21`–`QR-23`), parsing `Timestamp`/ISO strings to UTC [DateTime] and
/// safely ignoring server-only fields (`callNonce`, `approachingAlertSent`,
/// `statsDateCairo`, `purgeAt`).
Ticket parseTicket(Map<String, Object?> map, {String? fallbackTicketId}) {
  final ticketId =
      readOptionalNonEmptyString(map, 'ticketId') ?? fallbackTicketId;
  if (ticketId == null || ticketId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final status = _parseTicketStatus(readOptionalNonEmptyString(map, 'status'));
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final isWalkIn = map['isWalkIn'];
  if (isWalkIn is! bool) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final reviewed = map['reviewed'];
  if (reviewed != null && reviewed is! bool) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return Ticket(
    ticketId: ticketId,
    queueId: requireNonEmptyString(map, 'queueId'),
    orgId: requireNonEmptyString(map, 'orgId'),
    sessionId: requireNonEmptyString(map, 'sessionId'),
    orgNameAr: readOptionalNonEmptyString(map, 'orgNameAr'),
    orgNameEn: readOptionalNonEmptyString(map, 'orgNameEn'),
    queueNameAr: readOptionalNonEmptyString(map, 'queueNameAr'),
    queueNameEn: readOptionalNonEmptyString(map, 'queueNameEn'),
    ticketNumber: requireNonEmptyString(map, 'ticketNumber'),
    sequenceNumber: _requireInt(map, 'sequenceNumber'),
    isWalkIn: isWalkIn,
    customerUid: readOptionalNonEmptyString(map, 'customerUid'),
    displayLabel: readOptionalNonEmptyString(map, 'displayLabel'),
    status: status,
    joinedAt: requireUtcDateTime(map, 'joinedAt'),
    calledAt: _readOptionalUtcDateTime(map, 'calledAt'),
    graceExpiresAt: _readOptionalUtcDateTime(map, 'graceExpiresAt'),
    servingStartedAt: _readOptionalUtcDateTime(map, 'servingStartedAt'),
    completedAt: _readOptionalUtcDateTime(map, 'completedAt'),
    finalizedAt: _readOptionalUtcDateTime(map, 'finalizedAt'),
    waitDurationSeconds: _readOptionalInt(map, 'waitDurationSeconds'),
    serviceDurationSeconds: _readOptionalInt(map, 'serviceDurationSeconds'),
    reviewed: reviewed == true,
  );
}

/// Parses a [QueueStatus] wire string, returning `null` when unrecognized.
QueueStatus? parseQueueStatusWire(String? wire) {
  if (wire == null) return null;
  for (final status in QueueStatus.values) {
    if (status.name == wire) return status;
  }
  return null;
}

int _decodeAlertThreshold(Object? raw) {
  if (raw is int) return PublicQueueProjection.decodeAlertThreshold(raw);
  if (raw is num && raw.isFinite && raw == raw.truncateToDouble()) {
    return PublicQueueProjection.decodeAlertThreshold(raw.toInt());
  }
  return defaultAlertThreshold;
}

ActiveTicketStatus? _parseActiveTicketStatus(String? wire) {
  if (wire == null) return null;
  for (final status in ActiveTicketStatus.values) {
    if (status.name == wire) return status;
  }
  return null;
}

TicketStatus? _parseTicketStatus(String? wire) {
  if (wire == null) return null;
  for (final status in TicketStatus.values) {
    if (status.wireValue == wire) return status;
  }
  return null;
}

DateTime? _readOptionalUtcDateTime(Map<String, Object?> map, String key) {
  final raw = map[key];
  if (raw == null) return null;
  final parsed = parseUtcDateTime(raw);
  if (parsed == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return parsed;
}

int _requireInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw const ApiFailure(errorCode: 'internal_error');
}

int _readIntOrZero(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return 0;
  return _requireInt(map, key);
}

int? _readOptionalInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return null;
  return _requireInt(map, key);
}

double _requireDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is num && value.isFinite) return value.toDouble();
  throw const ApiFailure(errorCode: 'internal_error');
}
