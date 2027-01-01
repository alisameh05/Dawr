import 'dart:async';

import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

/// Strict `SC-10` Crashlytics custom-key allowlist.
///
/// Only opaque identifiers and non-PII diagnostic metadata may ever be attached
/// to Crashlytics reports.
const Set<String> allowedCrashlyticsKeys = {
  'uid',
  'orgId',
  'queueId',
  'ticketId',
  'sessionId',
  'requestId',
  'errorCode',
  'role',
  'language',
};

const int _maxCrashlyticsStringLength = 128;

final RegExp _tokenLikeValuePattern = RegExp(
  r'^(?:Bearer\s+|eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)',
  caseSensitive: false,
);

/// Returns whether Crashlytics collection and global error handlers should be
/// active for [config].
///
/// Enabled only in real Firebase environments (`prod`, `staging`) and disabled
/// in `emulator`, `fake`, and automated test runs (`SC-10`, `TR-23`).
bool shouldEnableCrashlytics(DawrRuntimeConfig config, {bool isTest = false}) =>
    !isTest && config.usesCloudEdgeServices;

/// Validates a single value destined for Crashlytics (`SC-10`).
///
/// Returns `null` when the value is unsupported, blank, over 128 characters,
/// non-finite, or resembles an email address, multi-line payload, or auth/App
/// Check token.
Object? sanitizeCrashlyticsValue(Object? value) {
  if (value == null) return null;
  if (value is bool || value is int) return value;
  if (value is double) return value.isFinite ? value : null;
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > _maxCrashlyticsStringLength) {
      return null;
    }
    if (trimmed.contains('@') ||
        trimmed.contains('\n') ||
        trimmed.contains('\r') ||
        _tokenLikeValuePattern.hasMatch(trimmed)) {
      return null;
    }
    return trimmed;
  }
  return null;
}

/// Validates a Firebase UID before sending it to Crashlytics `setUserIdentifier`.
String? sanitizeCrashlyticsUserId(String? uid) {
  final sanitized = sanitizeCrashlyticsValue(uid);
  return sanitized is String ? sanitized : null;
}

/// Filters [attributes] strictly through [allowedCrashlyticsKeys] (`SC-10`).
///
/// Disallowed PII fields (such as `email`, `fcmToken`, `displayName`,
/// `displayLabel`, `comment`, `fallbackCode`, `inviteCode`, auth/App Check
/// tokens) and unsafe values are silently stripped and never forwarded.
Map<String, Object> sanitizeCrashlyticsKeys(Map<String, Object?> attributes) {
  final sanitized = <String, Object>{};
  for (final entry in attributes.entries) {
    if (!allowedCrashlyticsKeys.contains(entry.key)) continue;
    final safeValue = sanitizeCrashlyticsValue(entry.value);
    if (safeValue != null) {
      sanitized[entry.key] = safeValue;
    }
  }
  return sanitized;
}

/// Thin SDK adapter seam over `FirebaseCrashlytics` (`SC-10`, `TR-23`).
abstract interface class CrashlyticsClient {
  Future<void> setCrashlyticsCollectionEnabled(bool enabled);

  Future<void> setUserIdentifier(String identifier);

  Future<void> setCustomKey(String key, Object value);

  Future<void> recordError(
    Object exception,
    StackTrace stack, {
    bool fatal = false,
    String? reason,
  });
}

/// Production [CrashlyticsClient] backed by `firebase_crashlytics`.
final class FirebaseCrashlyticsClient implements CrashlyticsClient {
  FirebaseCrashlyticsClient(this._crashlytics);

  final FirebaseCrashlytics _crashlytics;

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) =>
      _crashlytics.setCrashlyticsCollectionEnabled(enabled);

  @override
  Future<void> setUserIdentifier(String identifier) =>
      _crashlytics.setUserIdentifier(identifier);

  @override
  Future<void> setCustomKey(String key, Object value) =>
      _crashlytics.setCustomKey(key, value);

  @override
  Future<void> recordError(
    Object exception,
    StackTrace stack, {
    bool fatal = false,
    String? reason,
  }) => _crashlytics.recordError(
    exception,
    stack,
    fatal: fatal,
    reason: reason,
    printDetails: kDebugMode,
  );
}

/// Maps known Dart, Flutter, and Firebase error types to stable constant labels
/// that survive `--obfuscate` release builds without leaking exception text
/// (`SC-10`, `TR-23`).
String classifyCrashlyticsErrorType(Object error) {
  if (error is ApiFailure) return 'ApiFailure';
  if (error is TypeError) return 'TypeError';
  if (error is StateError) return 'StateError';
  if (error is RangeError) return 'RangeError';
  if (error is ArgumentError) return 'ArgumentError';
  if (error is FormatException) return 'FormatException';
  if (error is TimeoutException) return 'TimeoutException';
  if (error is PlatformException) return 'PlatformException';
  if (error is FirebaseException) return 'FirebaseException';
  if (error is AssertionError) return 'AssertionError';
  if (error is UnimplementedError) return 'UnimplementedError';
  if (error is UnsupportedError) return 'UnsupportedError';
  if (error is NoSuchMethodError) return 'NoSuchMethodError';
  if (error is ConcurrentModificationError) {
    return 'ConcurrentModificationError';
  }
  return 'UnknownError';
}

/// PII-scrubbed Crashlytics telemetry helper enforcing the `SC-10` allowlist.
///
/// All SDK calls are best-effort so telemetry failures never crash the app.
final class DawrCrashlyticsTelemetry {
  DawrCrashlyticsTelemetry({required this.client, required this.enabled});

  final CrashlyticsClient client;
  final bool enabled;
  final Map<String, Object> _sessionContext = {};
  Future<void> _serial = Future<void>.value();

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _serial.then((_) => action()).catchError((Object _) {});
    _serial = next;
    return next;
  }

  /// Applies [enabled] collection state on the underlying SDK.
  Future<void> configureCollection() async {
    try {
      await client.setCrashlyticsCollectionEnabled(enabled);
    } catch (_) {
      // Unsupported host or test environment.
    }
  }

  /// Records an opaque user identifier (or clears it when null/rejected).
  Future<void> setUserId(String? uid) async {
    if (!enabled) return;
    final safeUid = sanitizeCrashlyticsUserId(uid) ?? '';
    try {
      await client.setUserIdentifier(safeUid);
    } catch (_) {}
  }

  /// Sets only `SC-10` allowlisted custom keys after value sanitization.
  Future<void> setContext(Map<String, Object?> attributes) {
    if (!enabled) return Future<void>.value();
    return _enqueue(() async {
      final sanitized = sanitizeCrashlyticsKeys(attributes);
      _sessionContext.addAll(sanitized);
      for (final entry in sanitized.entries) {
        try {
          await client.setCustomKey(entry.key, entry.value);
        } catch (_) {}
      }
    });
  }

  /// Clears user ID and all allowlisted diagnostic keys (e.g., on sign-out).
  Future<void> clearContext() {
    if (!enabled) return Future<void>.value();
    return _enqueue(() async {
      _sessionContext.clear();
      try {
        await client.setUserIdentifier('');
      } catch (_) {}
      for (final key in allowedCrashlyticsKeys) {
        try {
          await client.setCustomKey(key, '');
        } catch (_) {}
      }
    });
  }

  /// Reports a non-fatal or fatal error using only sanitized `SC-10` context
  /// and an opaque constant label (never raw exception text or obfuscated
  /// `runtimeType.toString()`).
  Future<void> recordError(
    Object error,
    StackTrace stack, {
    bool fatal = false,
    String? errorCode,
    Map<String, Object?> context = const {},
  }) {
    if (!enabled) return Future<void>.value();
    return _enqueue(() async {
      final resolvedCode =
          errorCode ?? (error is ApiFailure ? error.errorCode : null);
      final safeCode = sanitizeCrashlyticsValue(resolvedCode) as String?;
      final callContext = sanitizeCrashlyticsKeys(context);
      final transientKeys = <String>{...callContext.keys, 'errorCode'};

      for (final entry in callContext.entries) {
        try {
          await client.setCustomKey(entry.key, entry.value);
        } catch (_) {}
      }
      try {
        await client.setCustomKey('errorCode', safeCode ?? '');
      } catch (_) {}

      final label = safeCode ?? classifyCrashlyticsErrorType(error);
      try {
        await client.recordError(label, stack, fatal: fatal, reason: safeCode);
      } catch (_) {
      } finally {
        for (final key in transientKeys) {
          try {
            await client.setCustomKey(key, _sessionContext[key] ?? '');
          } catch (_) {}
        }
      }
    });
  }

  /// Wires `FlutterError.onError` and `PlatformDispatcher.instance.onError`
  /// when [enabled] is `true`. Leaves both handlers untouched when disabled.
  void installErrorHandlers({
    FlutterExceptionHandler? previousFlutterHandler,
    bool Function(Object error, StackTrace stack)? previousPlatformHandler,
  }) {
    if (!enabled) return;

    final priorFlutter = previousFlutterHandler ?? FlutterError.onError;
    FlutterError.onError = (details) {
      if (priorFlutter != null) {
        priorFlutter(details);
      } else {
        FlutterError.presentError(details);
      }
      unawaited(
        recordError(
          details.exception,
          details.stack ?? StackTrace.current,
          fatal: true,
        ),
      );
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      if (kDebugMode && previousPlatformHandler == null) {
        debugPrint('$error\n$stack');
      }
      unawaited(recordError(error, stack, fatal: true));
      return previousPlatformHandler?.call(error, stack) ?? true;
    };
  }
}
