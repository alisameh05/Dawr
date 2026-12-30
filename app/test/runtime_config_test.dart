import 'dart:io';

import 'package:dawr/core/domain/runtime_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DawrRuntimeConfig', () {
    test('defaults to fake in debug and prod in release when unset', () {
      final debug = DawrRuntimeConfig.resolve(rawEnv: '', isDebugMode: true);
      final release = DawrRuntimeConfig.resolve(rawEnv: '', isDebugMode: false);

      expect(debug.mode, DawrRuntimeMode.fake);
      expect(debug.usesFirebase, isFalse);
      expect(release.mode, DawrRuntimeMode.prod);
      expect(release.usesFirebase, isTrue);
    });

    test('resolves prod, staging, emulator, and debug-only fake', () {
      expect(
        DawrRuntimeConfig.resolve(rawEnv: 'prod', isDebugMode: false).mode,
        DawrRuntimeMode.prod,
      );
      expect(
        DawrRuntimeConfig.resolve(rawEnv: ' STAGING ', isDebugMode: false).mode,
        DawrRuntimeMode.staging,
      );
      expect(
        DawrRuntimeConfig.resolve(rawEnv: 'emulator', isDebugMode: true).mode,
        DawrRuntimeMode.emulator,
      );
      expect(
        DawrRuntimeConfig.resolve(rawEnv: 'fake', isDebugMode: true).mode,
        DawrRuntimeMode.fake,
      );
    });

    test('rejects fake mode in non-debug builds and unknown env names', () {
      expect(
        () => DawrRuntimeConfig.resolve(rawEnv: 'fake', isDebugMode: false),
        throwsStateError,
      );
      expect(
        () => DawrRuntimeConfig.resolve(rawEnv: 'qa', isDebugMode: true),
        throwsArgumentError,
      );
    });

    test('resolves emulator host for Android, loopback, and overrides', () {
      const defaults = DawrEmulatorConfig();
      expect(defaults.authPort, 9099);
      expect(defaults.firestorePort, 8080);
      expect(defaults.functionsPort, 5001);
      expect(DawrEmulatorConfig.region, 'europe-west3');
      expect(defaults.resolvedHost(isAndroid: true), '10.0.2.2');
      expect(defaults.resolvedHost(isAndroid: false), '127.0.0.1');

      const overridden = DawrEmulatorConfig(host: ' 192.168.1.10 ');
      expect(overridden.resolvedHost(isAndroid: true), '192.168.1.10');
      expect(overridden.resolvedHost(isAndroid: false), '192.168.1.10');
    });
  });

  group('Android Firebase & cleartext configuration', () {
    test('main manifest disables backup and cleartext traffic', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:fullBackupContent="false"'));
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
      expect(manifest, contains('android.permission.INTERNET'));
    });

    test(
      'debug manifest scopes cleartext strictly to local emulator hosts',
      () {
        final debugManifest = File('android/app/src/debug/AndroidManifest.xml')
            .readAsStringSync();
        expect(
          debugManifest,
          contains(
            'android:networkSecurityConfig="@xml/network_security_config"',
          ),
        );

        final config = File(
          'android/app/src/debug/res/xml/network_security_config.xml',
        ).readAsStringSync();
        expect(
          config,
          contains('<base-config cleartextTrafficPermitted="false"'),
        );
        expect(config, contains('10.0.2.2'));
        expect(config, contains('127.0.0.1'));
        expect(config, contains('localhost'));
      },
    );

    test(
      'Gradle applies google-services conditionally without committed JSON',
      () {
        final settings = File('android/settings.gradle.kts').readAsStringSync();
        final appGradle = File('android/app/build.gradle.kts')
            .readAsStringSync();
        expect(settings, contains('com.google.gms.google-services'));
        expect(
          appGradle,
          contains('if (file("google-services.json").exists())'),
        );
        expect(File('android/app/google-services.json').existsSync(), isFalse);
        expect(File('lib/firebase_options.dart').existsSync(), isFalse);
      },
    );
  });
}
