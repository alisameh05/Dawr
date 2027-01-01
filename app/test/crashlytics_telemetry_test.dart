import 'dart:async';

import 'package:dawr/core/data/crashlytics_telemetry.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';

final class _CustomPrivateException implements Exception {
  const _CustomPrivateException();
}

final class _FakeCrashlyticsClient implements CrashlyticsClient {
  bool? collectionEnabled;
  final List<String> userIds = [];
  final Map<String, Object> customKeys = {};
  final List<
    ({
      Object exception,
      StackTrace stack,
      bool fatal,
      String? reason,
      Map<String, Object> customKeysSnapshot,
    })
  >
  errors = [];

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) async {
    collectionEnabled = enabled;
  }

  @override
  Future<void> setUserIdentifier(String identifier) async {
    userIds.add(identifier);
  }

  @override
  Future<void> setCustomKey(String key, Object value) async {
    customKeys[key] = value;
  }

  @override
  Future<void> recordError(
    Object exception,
    StackTrace stack, {
    bool fatal = false,
    String? reason,
  }) async {
    errors.add((
      exception: exception,
      stack: stack,
      fatal: fatal,
      reason: reason,
      customKeysSnapshot: Map<String, Object>.from(customKeys),
    ));
  }
}

void main() {
  group('shouldEnableCrashlytics', () {
    test('enables only in prod/staging outside test mode', () {
      expect(
        shouldEnableCrashlytics(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
        ),
        isTrue,
      );
      expect(
        shouldEnableCrashlytics(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.staging),
        ),
        isTrue,
      );
      expect(
        shouldEnableCrashlytics(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.emulator),
        ),
        isFalse,
      );
      expect(
        shouldEnableCrashlytics(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.fake),
        ),
        isFalse,
      );
      expect(
        shouldEnableCrashlytics(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
          isTest: true,
        ),
        isFalse,
      );
    });
  });

  group('SC-10 allowlist sanitization', () {
    test('retains all permitted opaque IDs and metadata', () {
      final sanitized = sanitizeCrashlyticsKeys({
        'uid': 'user_123',
        'orgId': 'org_456',
        'queueId': 'que_789',
        'ticketId': 'tkt_001',
        'sessionId': 'ses_002',
        'requestId': '550e8400-e29b-41d4-a716-446655440001',
        'errorCode': 'service_unavailable',
        'role': 'customer',
        'language': 'ar',
      });

      expect(sanitized, {
        'uid': 'user_123',
        'orgId': 'org_456',
        'queueId': 'que_789',
        'ticketId': 'tkt_001',
        'sessionId': 'ses_002',
        'requestId': '550e8400-e29b-41d4-a716-446655440001',
        'errorCode': 'service_unavailable',
        'role': 'customer',
        'language': 'ar',
      });
    });

    test('strips all PII fields and auth/App Check tokens', () {
      final sanitized = sanitizeCrashlyticsKeys({
        'email': 'ali@example.com',
        'fcmToken': 'fcm_secret_token',
        'displayName': 'Ali Sameh',
        'displayLabel': 'Walk-in Ahmed',
        'comment': 'Very slow desk today',
        'fallbackCode': 'K7M4P9',
        'inviteCode': 'AB34CD56',
        'Authorization': 'Bearer eyJabc.def.ghi',
        'authorization': 'Bearer xyz',
        'X-Firebase-AppCheck': 'appcheck_jwt',
        'appCheckToken': 'appcheck_jwt',
        'idToken': 'id_jwt',
        'Email': 'capitalized@example.com',
        'unknownKey': 'opaque',
        'ticketId': 'tkt_safe',
      });

      expect(sanitized, {'ticketId': 'tkt_safe'});
    });

    test('rejects email-like, token-like, multiline, non-finite, and oversized values', () {
      final sanitized = sanitizeCrashlyticsKeys({
        'uid': 'user@example.com',
        'orgId': 'Bearer secret-token',
        'queueId': 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig',
        'ticketId': 'line1\nline2',
        'sessionId': 'a' * 129,
        'requestId': '   ',
        'errorCode': double.nan,
        'role': 'staff',
        'language': {'nested': 'object'},
      });

      expect(sanitized, {'role': 'staff'});
      expect(sanitizeCrashlyticsUserId('user@example.com'), isNull);
      expect(sanitizeCrashlyticsUserId('Bearer tok'), isNull);
      expect(sanitizeCrashlyticsUserId('uid_ok'), 'uid_ok');
    });
  });

  group('classifyCrashlyticsErrorType', () {
    test('maps known types to obfuscation-safe constants with UnknownError fallback', () {
      expect(
        classifyCrashlyticsErrorType(
          const ApiFailure(errorCode: 'service_unavailable'),
        ),
        'ApiFailure',
      );
      expect(classifyCrashlyticsErrorType(StateError('bad')), 'StateError');
      expect(
        classifyCrashlyticsErrorType(RangeError('out of range')),
        'RangeError',
      );
      expect(
        classifyCrashlyticsErrorType(ArgumentError('bad arg')),
        'ArgumentError',
      );
      expect(
        classifyCrashlyticsErrorType(const FormatException('bad format')),
        'FormatException',
      );
      expect(
        classifyCrashlyticsErrorType(TimeoutException('slow')),
        'TimeoutException',
      );
      expect(
        classifyCrashlyticsErrorType(PlatformException(code: 'err')),
        'PlatformException',
      );
      expect(
        classifyCrashlyticsErrorType(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        ),
        'FirebaseException',
      );
      expect(
        classifyCrashlyticsErrorType(AssertionError('assert')),
        'AssertionError',
      );
      expect(
        classifyCrashlyticsErrorType(UnsupportedError('nope')),
        'UnsupportedError',
      );
      expect(
        classifyCrashlyticsErrorType(UnimplementedError('todo')),
        'UnimplementedError',
      );
      expect(
        classifyCrashlyticsErrorType(ConcurrentModificationError('race')),
        'ConcurrentModificationError',
      );
      expect(
        classifyCrashlyticsErrorType(const _CustomPrivateException()),
        'UnknownError',
      );
    });
  });

  group('DawrCrashlyticsTelemetry', () {
    test(
      'forwards only SC-10 keys and omits raw exception text in recordError',
      () async {
        final client = _FakeCrashlyticsClient();
        final telemetry = DawrCrashlyticsTelemetry(
          client: client,
          enabled: true,
        );

        await telemetry.configureCollection();
        await telemetry.setUserId('uid_42');
        await telemetry.setContext({
          'orgId': 'org_1',
          'email': 'secret@example.com',
          'displayName': 'Private Name',
          'comment': 'Private feedback',
          'fallbackCode': 'K7M4P9',
          'inviteCode': 'ABCD1234',
          'fcmToken': 'fcm_tok',
          'Authorization': 'Bearer tok',
          'X-Firebase-AppCheck': 'ac_tok',
        });
        await telemetry.recordError(
          StateError('Failed for user ali@example.com with token xyz'),
          StackTrace.current,
          context: {'queueId': 'que_1', 'displayLabel': 'Ahmed'},
        );
        await telemetry.recordError(
          const ApiFailure(
            errorCode: 'app_check_failed',
            params: {'email': 'leak@example.com'},
          ),
          StackTrace.current,
        );

        expect(client.collectionEnabled, isTrue);
        expect(client.userIds, ['uid_42']);
        expect(client.errors.first.customKeysSnapshot, {
          'orgId': 'org_1',
          'queueId': 'que_1',
          'errorCode': '',
        });
        expect(client.errors.first.exception, 'StateError');
        expect(client.errors.last.customKeysSnapshot, {
          'orgId': 'org_1',
          'queueId': '',
          'errorCode': 'app_check_failed',
        });
        expect(client.errors.last.exception, 'app_check_failed');
        expect(client.errors.last.reason, 'app_check_failed');

        await telemetry.clearContext();
        expect(client.userIds.last, '');
        expect(client.customKeys.values, everyElement(''));
      },
    );

    test(
      'clears per-call errorCode and context before subsequent reports',
      () async {
        final client = _FakeCrashlyticsClient();
        final telemetry = DawrCrashlyticsTelemetry(
          client: client,
          enabled: true,
        );

        await telemetry.setContext({'orgId': 'org_1'});
        await telemetry.recordError(
          const ApiFailure(errorCode: 'service_unavailable'),
          StackTrace.current,
          context: {'queueId': 'que_1'},
        );
        await telemetry.recordError(
          StateError('unrelated failure'),
          StackTrace.current,
        );

        expect(client.errors, hasLength(2));
        expect(client.errors[0].customKeysSnapshot['orgId'], 'org_1');
        expect(client.errors[0].customKeysSnapshot['queueId'], 'que_1');
        expect(
          client.errors[0].customKeysSnapshot['errorCode'],
          'service_unavailable',
        );
        expect(client.errors[1].customKeysSnapshot['orgId'], 'org_1');
        expect(client.errors[1].customKeysSnapshot['queueId'], '');
        expect(client.errors[1].customKeysSnapshot['errorCode'], '');
      },
    );

    test(
      'serializes concurrent recordError calls without swapping errorCode',
      () async {
        final client = _FakeCrashlyticsClient();
        final telemetry = DawrCrashlyticsTelemetry(
          client: client,
          enabled: true,
        );

        final first = telemetry.recordError(
          const ApiFailure(errorCode: 'service_unavailable'),
          StackTrace.current,
        );
        final second = telemetry.recordError(
          StateError('concurrent failure'),
          StackTrace.current,
        );
        await Future.wait([first, second]);

        expect(client.errors, hasLength(2));
        expect(
          client.errors[0].customKeysSnapshot['errorCode'],
          'service_unavailable',
        );
        expect(client.errors[1].customKeysSnapshot['errorCode'], '');
      },
    );

    test('uses UnknownError for unmapped private exception types', () async {
      final client = _FakeCrashlyticsClient();
      final telemetry = DawrCrashlyticsTelemetry(client: client, enabled: true);

      await telemetry.recordError(
        const _CustomPrivateException(),
        StackTrace.current,
      );
      expect(client.errors.single.exception, 'UnknownError');
    });

    test('prints original async error in debug console while scrubbing Crashlytics report', () async {
      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      final originalDebugPrint = debugPrint;
      final printed = <String>[];
      debugPrint = (message, {wrapWidth}) {
        if (message != null) printed.add(message);
      };
      addTearDown(() {
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
        debugPrint = originalDebugPrint;
      });

      final client = _FakeCrashlyticsClient();
      final telemetry = DawrCrashlyticsTelemetry(client: client, enabled: true);
      telemetry.installErrorHandlers();

      final handled = PlatformDispatcher.instance.onError!(
        StateError('secret debug detail ali@example.com'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);

      expect(handled, isTrue);
      expect(
        printed.join('\n'),
        contains('secret debug detail ali@example.com'),
      );
      expect(client.errors.single.exception, 'StateError');
      expect(
        client.errors.single.exception.toString(),
        isNot(contains('secret debug detail')),
      );
    });

    test('scrubs FlutterError.onError through recordError and keeps PlatformDispatcher wired', () async {
      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
      });

      final presented = <FlutterErrorDetails>[];
      final client = _FakeCrashlyticsClient();
      final telemetry = DawrCrashlyticsTelemetry(client: client, enabled: true);
      telemetry.installErrorHandlers(previousFlutterHandler: presented.add);

      final details = FlutterErrorDetails(
        exception: const FormatException('bad input', 'ali@example.com'),
        stack: StackTrace.current,
      );
      FlutterError.onError!(details);
      await Future<void>.delayed(Duration.zero);

      final handled = PlatformDispatcher.instance.onError!(
        StateError('async crash ali@example.com'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);

      expect(presented, [details]);
      expect(handled, isTrue);
      expect(client.errors, hasLength(2));
      expect(client.errors[0].fatal, isTrue);
      expect(client.errors[0].exception, 'FormatException');
      expect(client.errors[0].exception.toString(), isNot(contains('ali@')));
      expect(client.errors[0].reason, isNull);
      expect(client.errors[1].fatal, isTrue);
      expect(client.errors[1].exception, 'StateError');
      expect(client.errors[1].exception.toString(), isNot(contains('ali@')));
    });

    test(
      'stays inert and leaves global error handlers untouched when disabled',
      () async {
        final originalFlutter = FlutterError.onError;
        final originalPlatform = PlatformDispatcher.instance.onError;
        addTearDown(() {
          FlutterError.onError = originalFlutter;
          PlatformDispatcher.instance.onError = originalPlatform;
        });

        void sentinelFlutter(FlutterErrorDetails _) {}
        bool sentinelPlatform(Object _, StackTrace _) => false;
        FlutterError.onError = sentinelFlutter;
        PlatformDispatcher.instance.onError = sentinelPlatform;

        final client = _FakeCrashlyticsClient();
        final telemetry = DawrCrashlyticsTelemetry(
          client: client,
          enabled: false,
        );

        await telemetry.configureCollection();
        await telemetry.setUserId('uid_42');
        await telemetry.setContext({'orgId': 'org_1'});
        await telemetry.recordError(StateError('ignored'), StackTrace.current);
        telemetry.installErrorHandlers();

        expect(client.collectionEnabled, isFalse);
        expect(client.userIds, isEmpty);
        expect(client.customKeys, isEmpty);
        expect(client.errors, isEmpty);
        expect(FlutterError.onError, same(sentinelFlutter));
        expect(PlatformDispatcher.instance.onError, same(sentinelPlatform));
      },
    );
  });
}
