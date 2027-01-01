import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;

/// Canonical `API.md` / `DAWR_ERROR_SPECS` error codes accepted from Callable
/// `HttpsError.details.errorCode`.
const Set<String> canonicalDawrErrorCodes = {
  'unauthenticated',
  'app_check_failed',
  'forbidden_role',
  'forbidden_org_access',
  'invalid_input',
  'not_found',
  'conflict_retry',
  'internal_error',
  'service_unavailable',
  'rate_limited',
  'role_immutable',
  'reauth_required',
  'email_not_verified',
  'org_must_be_deleted',
  'already_in_organization',
  'queues_not_closed',
  'staff_cap_reached',
  'invite_invalid_or_expired',
  'customer_cannot_redeem_invite',
  'queue_cap_reached',
  'prefix_already_used',
  'prefix_locked_while_open',
  'queue_code_invalid',
  'queue_paused',
  'queue_closed',
  'queue_capacity_reached',
  'already_in_queue',
  'active_ticket_limit_reached',
  'rejoin_cooldown_active',
  'ticket_already_serving',
  'invalid_ticket_state',
  'review_already_submitted',
  'review_window_expired',
  'invalid_queue_transition',
  'serving_ticket_active',
  'queue_empty',
  'active_slot_occupied',
  'recall_session_closed',
};

/// Parses structured `ErrorDetails` or falls back to App Check / gRPC status
/// code mapping without exposing raw exception text to users.
ApiFailure mapFunctionsException(FirebaseFunctionsException error) =>
    mapFunctionsErrorPayload(
      code: error.code,
      details: error.details,
      message: error.message,
    );

/// Pure mapping helper shared by [DawrCallableClient] and contract tests.
ApiFailure mapFunctionsErrorPayload({
  required String code,
  Object? details,
  String? message,
}) {
  if (details is Map) {
    final rawCode = details['errorCode'];
    if (rawCode is String && canonicalDawrErrorCodes.contains(rawCode)) {
      return ApiFailure(
        errorCode: rawCode,
        params: _extractSafeParams(details['params']),
      );
    }
  }
  if (_isAppCheckFailure(code, message: message)) {
    return const ApiFailure(errorCode: 'app_check_failed');
  }
  return ApiFailure(errorCode: mapGrpcCodeToErrorCode(code));
}

/// Maps transport/gRPC error codes to canonical `API.md` error codes.
String mapGrpcCodeToErrorCode(String code) => switch (code.toLowerCase()) {
  'app-check-failed' ||
  'app_check_failed' ||
  'invalid-app-check-token' ||
  'app-check-token-invalid' ||
  'missing-app-check-token' => 'app_check_failed',
  'unauthenticated' => 'unauthenticated',
  'permission-denied' => 'forbidden_org_access',
  'invalid-argument' => 'invalid_input',
  'not-found' => 'not_found',
  'aborted' => 'conflict_retry',
  'already-exists' => 'conflict_retry',
  'resource-exhausted' => 'rate_limited',
  'unavailable' || 'deadline-exceeded' => 'service_unavailable',
  _ => 'internal_error',
};

/// Maps Cloud Firestore `FirebaseException.code` values to [ApiFailure].
///
/// Set [userProfileScope] to `true` for `API-22` (`users/{uid}`) so
/// `permission-denied` maps to `forbidden_role` instead of
/// `forbidden_org_access`.
ApiFailure mapFirestoreException(
  FirebaseException error, {
  bool userProfileScope = false,
}) => mapFirestoreErrorCode(
  error.code,
  userProfileScope: userProfileScope,
  message: error.message,
);

/// Pure mapping helper for Firestore error codes.
ApiFailure mapFirestoreErrorCode(
  String code, {
  bool userProfileScope = false,
  String? message,
}) {
  if (_isAppCheckFailure(code, message: message)) {
    return const ApiFailure(errorCode: 'app_check_failed');
  }
  return switch (code.toLowerCase()) {
    'permission-denied' => ApiFailure(
      errorCode: userProfileScope ? 'forbidden_role' : 'forbidden_org_access',
    ),
    'unauthenticated' => const ApiFailure(errorCode: 'unauthenticated'),
    'unavailable' ||
    'deadline-exceeded' => const ApiFailure(errorCode: 'service_unavailable'),
    'not-found' => const ApiFailure(errorCode: 'not_found'),
    'resource-exhausted' => const ApiFailure(errorCode: 'rate_limited'),
    'aborted' => const ApiFailure(errorCode: 'conflict_retry'),
    'invalid-argument' => const ApiFailure(errorCode: 'invalid_input'),
    _ => const ApiFailure(errorCode: 'internal_error'),
  };
}

/// Maps non-Firebase Callable errors without leaking raw exception text.
ApiFailure mapGenericCallableError(Object error) {
  if (error is ApiFailure) return error;
  if (error is FirebaseFunctionsException) {
    return mapFunctionsException(error);
  }
  if (error is FirebaseException &&
      (error.plugin == 'firebase_app_check' ||
          _isAppCheckFailure(error.code, message: error.message))) {
    return const ApiFailure(errorCode: 'app_check_failed');
  }
  if (error is TimeoutException) {
    return const ApiFailure(errorCode: 'service_unavailable');
  }
  return const ApiFailure(errorCode: 'internal_error');
}

bool _isAppCheckFailure(String code, {String? message}) {
  switch (code.toLowerCase()) {
    case 'app-check-failed':
    case 'app_check_failed':
    case 'invalid-app-check-token':
    case 'app-check-token-invalid':
    case 'missing-app-check-token':
      return true;
    case 'unauthenticated':
    case 'permission-denied':
    case 'failed-precondition':
    case 'internal':
    case 'unknown':
      final normalized = message?.toLowerCase() ?? '';
      return normalized.contains('app check') ||
          normalized.contains('appcheck') ||
          normalized.contains('app_check');
    default:
      return false;
  }
}

Map<String, Object?> _extractSafeParams(Object? rawParams) {
  if (rawParams is! Map) return const {};
  final params = <String, Object?>{};
  for (final entry in rawParams.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is String &&
        (value == null || value is String || value is num || value is bool)) {
      params[key] = value;
    }
  }
  return params;
}
