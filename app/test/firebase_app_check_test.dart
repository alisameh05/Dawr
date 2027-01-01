import 'package:dawr/core/data/firebase_app_check_bootstrap.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeAppCheckClient implements AppCheckClient {
  _FakeAppCheckClient({this.failActivate = false});

  final bool failActivate;
  AndroidAppCheckProvider? activatedProvider;
  bool? autoRefreshEnabled;
  int activateCalls = 0;

  @override
  Future<void> activate({
    required AndroidAppCheckProvider providerAndroid,
  }) async {
    activateCalls++;
    if (failActivate) {
      throw FirebaseException(
        plugin: 'firebase_app_check',
        code: 'attestation-failed',
      );
    }
    activatedProvider = providerAndroid;
  }

  @override
  Future<void> setTokenAutoRefreshEnabled(
    bool isTokenAutoRefreshEnabled,
  ) async {
    autoRefreshEnabled = isTokenAutoRefreshEnabled;
  }
}

void main() {
  group('selectAndroidAppCheckProvider', () {
    test('always selects Play Integrity in release, profile, and prod', () {
      for (final mode in [
        DawrRuntimeMode.prod,
        DawrRuntimeMode.staging,
        DawrRuntimeMode.emulator,
      ]) {
        expect(
          selectAndroidAppCheckProvider(
            mode: mode,
            isDebugMode: false,
            isReleaseMode: true,
          ),
          DawrAppCheckProviderKind.playIntegrity,
          reason: 'release build for $mode must use Play Integrity',
        );
        expect(
          selectAndroidAppCheckProvider(
            mode: mode,
            isDebugMode: false,
            isReleaseMode: false,
          ),
          DawrAppCheckProviderKind.playIntegrity,
          reason: 'profile build for $mode must use Play Integrity',
        );
      }

      expect(
        selectAndroidAppCheckProvider(
          mode: DawrRuntimeMode.prod,
          isDebugMode: true,
          isReleaseMode: false,
        ),
        DawrAppCheckProviderKind.playIntegrity,
        reason: 'debug build targeting prod must never use DebugProvider',
      );
    });

    test('permits DebugProvider strictly in debug staging/emulator builds', () {
      expect(
        selectAndroidAppCheckProvider(
          mode: DawrRuntimeMode.staging,
          isDebugMode: true,
          isReleaseMode: false,
        ),
        DawrAppCheckProviderKind.debug,
      );
      expect(
        selectAndroidAppCheckProvider(
          mode: DawrRuntimeMode.emulator,
          isDebugMode: true,
          isReleaseMode: false,
        ),
        DawrAppCheckProviderKind.debug,
      );
    });
  });

  group('activateDawrAppCheck', () {
    test(
      'matches selectAndroidAppCheckProvider for every Firebase mode',
      () async {
        for (final mode in [
          DawrRuntimeMode.prod,
          DawrRuntimeMode.staging,
          DawrRuntimeMode.emulator,
        ]) {
          final expected = selectAndroidAppCheckProvider(
            mode: mode,
            isDebugMode: kDebugMode,
            isReleaseMode: kReleaseMode,
          );
          final client = _FakeAppCheckClient();
          await activateDawrAppCheck(
            DawrRuntimeConfig(mode: mode),
            app: null,
            client: client,
          );
          expect(
            client.activatedProvider,
            expected == DawrAppCheckProviderKind.debug
                ? isA<AndroidDebugProvider>()
                : isA<AndroidPlayIntegrityProvider>(),
            reason: 'activated provider for $mode must match selection rule',
          );
        }
      },
    );

    test('uses Play Integrity even in debug mode when mode is prod', () async {
      final client = _FakeAppCheckClient();
      await activateDawrAppCheck(
        const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
        app: null,
        client: client,
      );

      expect(client.activateCalls, 1);
      expect(client.activatedProvider, isA<AndroidPlayIntegrityProvider>());
      expect(client.autoRefreshEnabled, isTrue);
    });

    test(
      'uses DebugProvider in debug staging with auto-refresh enabled',
      () async {
        final client = _FakeAppCheckClient();
        await activateDawrAppCheck(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.staging),
          app: null,
          client: client,
        );

        expect(client.activateCalls, 1);
        expect(client.activatedProvider, isA<AndroidDebugProvider>());
        expect(client.autoRefreshEnabled, isTrue);
      },
    );

    test(
      'uses DebugProvider in debug emulator with auto-refresh disabled',
      () async {
        final client = _FakeAppCheckClient();
        await activateDawrAppCheck(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.emulator),
          app: null,
          client: client,
        );

        expect(client.activateCalls, 1);
        expect(client.activatedProvider, isA<AndroidDebugProvider>());
        expect(client.autoRefreshEnabled, isFalse);
      },
    );

    test('skips activation in fake mode and non-Android hosts', () async {
      final client = _FakeAppCheckClient();
      await activateDawrAppCheck(
        const DawrRuntimeConfig(mode: DawrRuntimeMode.fake),
        app: null,
        client: client,
      );
      await activateDawrAppCheck(
        const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
        app: null,
        client: client,
        isAndroid: false,
      );
      expect(client.activateCalls, 0);
    });

    test(
      'swallows activation failures so startup reaches API-31 safely',
      () async {
        final client = _FakeAppCheckClient(failActivate: true);
        await expectLater(
          activateDawrAppCheck(
            const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
            app: null,
            client: client,
          ),
          completes,
        );
      },
    );
  });

  group('App Check error mapping', () {
    test(
      'maps structured and raw App Check rejections to app_check_failed',
      () {
        expect(
          mapFunctionsErrorPayload(
            code: 'permission-denied',
            details: const {'errorCode': 'app_check_failed'},
          ).errorCode,
          'app_check_failed',
        );
        expect(
          mapFunctionsErrorPayload(
            code: 'unauthenticated',
            message: 'App Check token is invalid.',
          ).errorCode,
          'app_check_failed',
        );
        expect(
          mapFunctionsErrorPayload(
            code: 'permission-denied',
            message: 'Missing App Check token',
          ).errorCode,
          'app_check_failed',
        );
        expect(
          mapFunctionsErrorPayload(code: 'invalid-app-check-token').errorCode,
          'app_check_failed',
        );
        expect(
          mapFirestoreErrorCode(
            'permission-denied',
            message: 'Invalid AppCheck token',
          ).errorCode,
          'app_check_failed',
        );
        expect(
          mapGenericCallableError(
            FirebaseException(
              plugin: 'firebase_app_check',
              code: 'unknown',
              message: 'Play Integrity unavailable',
            ),
          ).errorCode,
          'app_check_failed',
        );
      },
    );

    test('keeps regular auth and permission denials distinct', () {
      expect(
        mapFunctionsErrorPayload(
          code: 'unauthenticated',
          message: 'Authentication is required.',
        ).errorCode,
        'unauthenticated',
      );
      expect(
        mapFunctionsErrorPayload(
          code: 'permission-denied',
          message: 'Caller does not have access.',
        ).errorCode,
        'forbidden_org_access',
      );
    });
  });
}
