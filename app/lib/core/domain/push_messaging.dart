/// Pure Dart contracts and parsers for Android FCM push alerts (`EXT-02`,
/// `EV-03`–`EV-07`, `AD-12`, `TR-09`, `TR-18`).
library;

/// High-importance Android notification channel shared with the backend
/// `Notification Dispatcher` (`EV-03`–`EV-07`).
const String fcmNotificationChannelId = 'dawr_queue_alerts';

/// Server-supplied reason for an `EV-07` (`queue_closed_canceled`) push.
enum QueueCloseReason {
  manualClose('manual_close'),
  midnightReset('midnight_reset');

  const QueueCloseReason(this.wireValue);

  final String wireValue;

  static QueueCloseReason? fromWireValue(Object? value) => switch (value) {
    'manual_close' => manualClose,
    'midnight_reset' => midnightReset,
    _ => null,
  };
}

/// Push event types emitted by `Notification Dispatcher` (`EV-03`–`EV-07`).
enum PushAlertEventType {
  turnApproaching('turn_approaching'),
  turnCalled('turn_called'),
  ticketMissed('ticket_missed'),
  queuePaused('queue_paused'),
  queueClosedCanceled('queue_closed_canceled');

  const PushAlertEventType(this.wireValue);

  final String wireValue;

  static PushAlertEventType? fromWireValue(Object? value) => switch (value) {
    'turn_approaching' => turnApproaching,
    'turn_called' => turnCalled,
    'ticket_missed' => ticketMissed,
    'queue_paused' => queuePaused,
    'queue_closed_canceled' => queueClosedCanceled,
    _ => null,
  };
}

/// Raw push payload delivered across the [PushMessagingAdapter] seam.
final class PushMessage {
  PushMessage({
    this.messageId,
    DateTime? sentAt,
    required Map<String, Object?> data,
  }) : sentAt = sentAt?.toUtc(),
       data = Map.unmodifiable(data);

  final String? messageId;
  final DateTime? sentAt;
  final Map<String, Object?> data;
}

/// Validated foreground push event parsed from `EV-03`–`EV-07` `data`.
final class PushAlertPayload {
  PushAlertPayload({
    required this.eventType,
    required this.eventId,
    required this.ticketId,
    this.queueId,
    this.ticketNumber,
    DateTime? graceExpiresAt,
    DateTime? sentAt,
    this.closeReason,
  }) : graceExpiresAt = graceExpiresAt?.toUtc(),
       sentAt = sentAt?.toUtc();

  final PushAlertEventType eventType;
  final String eventId;
  final String ticketId;
  final String? queueId;
  final String? ticketNumber;
  final DateTime? graceExpiresAt;
  final DateTime? sentAt;
  final QueueCloseReason? closeReason;
}

/// Outcome of reading the device's FCM registration token.
sealed class PushTokenResult {
  const PushTokenResult();
}

/// Token retrieved cleanly and ready to sync via `API-02`.
final class PushTokenAvailable extends PushTokenResult {
  const PushTokenAvailable(this.token);

  final String token;
}

/// Temporary error (offline, timeout, transient FCM outage); retry later
/// without marking notifications permanently unavailable.
final class PushTokenTransientFailure extends PushTokenResult {
  const PushTokenTransientFailure();
}

/// Permanent registration failure (e.g., missing Google Play Services); report
/// [NotificationAccess.unavailable] so the alerts-off banner is shown while
/// in-app snapshot alerts keep working.
final class PushTokenUnavailable extends PushTokenResult {
  const PushTokenUnavailable();
}

/// Thin platform-SDK seam over Android notification channel setup and FCM.
abstract interface class PushMessagingAdapter {
  /// Ensures the high-importance [fcmNotificationChannelId] channel exists on
  /// Android. Safe and idempotent to call on startup.
  Future<void> registerNotificationChannel();

  /// Fetches the current FCM registration token, classifying permanent vs
  /// transient failures.
  Future<PushTokenResult> getToken();

  /// Emits rotated FCM registration tokens.
  Stream<String> get onTokenRefresh;

  /// Returns the notification that cold-started the app from terminated state,
  /// if any.
  Future<PushMessage?> getInitialMessage();

  /// Emits notifications tapped while the app was in the background.
  Stream<PushMessage> get onMessageOpenedApp;

  /// Emits notifications received while the app is open in the foreground.
  Stream<PushMessage> get onMessage;
}

final RegExp _safeTicketIdPattern = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$',
);

/// Extracts and validates `data.ticketId` as a safe single path segment for
/// Customer Live Ticket deep-linking. Returns `null` when missing or unsafe.
String? extractPushTicketId(Map<String, Object?> data) {
  final raw = data['ticketId'];
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty || !_safeTicketIdPattern.hasMatch(trimmed)) return null;
  return trimmed;
}

/// Parses an `EV-03`–`EV-07` FCM `data` map into a validated
/// [PushAlertPayload], or `null` when malformed or missing required fields.
///
/// For `queue_closed_canceled` (`EV-07`), `data.reason` must be
/// `manual_close` or `midnight_reset`.
PushAlertPayload? parsePushAlertPayload(
  Map<String, Object?> data, {
  DateTime? sentAt,
}) {
  final eventType = PushAlertEventType.fromWireValue(data['eventType']);
  if (eventType == null) return null;

  final rawEventId = data['eventId'];
  if (rawEventId is! String) return null;
  final eventId = rawEventId.trim();
  if (eventId.isEmpty) return null;

  final ticketId = extractPushTicketId(data);
  if (ticketId == null) return null;

  final closeReason = eventType == PushAlertEventType.queueClosedCanceled
      ? QueueCloseReason.fromWireValue(data['reason'])
      : null;
  if (eventType == PushAlertEventType.queueClosedCanceled &&
      closeReason == null) {
    return null;
  }

  final rawQueueId = data['queueId'];
  final queueId = rawQueueId is String && rawQueueId.trim().isNotEmpty
      ? rawQueueId.trim()
      : null;

  final rawTicketNumber = data['ticketNumber'];
  final ticketNumber =
      rawTicketNumber is String && rawTicketNumber.trim().isNotEmpty
      ? rawTicketNumber.trim()
      : null;

  final rawGrace = data['graceExpiresAt'];
  final graceExpiresAt = rawGrace is String && rawGrace.trim().isNotEmpty
      ? DateTime.tryParse(rawGrace.trim())?.toUtc()
      : null;

  return PushAlertPayload(
    eventType: eventType,
    eventId: eventId,
    ticketId: ticketId,
    queueId: queueId,
    ticketNumber: ticketNumber,
    graceExpiresAt: graceExpiresAt,
    sentAt: sentAt,
    closeReason: closeReason,
  );
}

const Set<String> _permanentPushFailureTokens = {
  'missing_instanceid_service',
  'service_missing',
  'service_disabled',
  'service_invalid',
  'play-services-unavailable',
  'missing-play-services',
  'gms_not_available',
  'unsupported',
  'messaging/unsupported-browser',
  'invalid_parameters',
  'invalid_sender',
  'mismatch_sender_id',
  'authentication_failed',
  'phone_registration_error',
};

/// Classifies FCM / Play Services error codes that indicate permanent
/// registration failure (as opposed to transient offline/network errors).
bool isPermanentPushFailureCode(String? code) {
  if (code == null || code.isEmpty) return false;
  return _permanentPushFailureTokens.contains(code.trim().toLowerCase());
}

/// Classifies FCM / Play Services failures using both [code] and [message]
/// because Android's `firebase_messaging` plugin often wraps permanent Play
/// Services errors under code `unknown` (while keeping `SERVICE_NOT_AVAILABLE`
/// transient).
bool isPermanentPushFailure(String? code, {String? message}) {
  if (isPermanentPushFailureCode(code)) return true;
  if (message == null || message.isEmpty) return false;
  final normalized = message.toLowerCase();
  if (normalized.contains('service_not_available')) return false;
  return _permanentPushFailureTokens.any(
    (token) => token != 'unsupported' && normalized.contains(token),
  );
}
