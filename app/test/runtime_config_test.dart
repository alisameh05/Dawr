import 'dart:io';

import 'package:dawr/core/domain/runtime_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DawrRuntimeConfig', () {
    test('defaults to emulator in debug and prod in release when unset', () {
      final debug = DawrRuntimeConfig.resolve(rawEnv: '', isDebugMode: true);
      final release = DawrRuntimeConfig.resolve(rawEnv: '', isDebugMode: false);

      expect(debug.mode, DawrRuntimeMode.emulator);
      expect(debug.usesFirebase, isTrue);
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

    test('validates Firebase project ID against staging and prod modes', () {
      expect(
        () =>
            validateFirebaseProjectId(DawrRuntimeMode.staging, 'dawr-staging'),
        returnsNormally,
      );
      expect(
        () => validateFirebaseProjectId(DawrRuntimeMode.prod, 'dawr-prod'),
        returnsNormally,
      );
      expect(
        () => validateFirebaseProjectId(DawrRuntimeMode.staging, 'dawr-prod'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('dawr-staging'), contains('dawr-prod')),
          ),
        ),
      );
      expect(
        () => validateFirebaseProjectId(DawrRuntimeMode.prod, 'dawr-staging'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('dawr-prod'), contains('dawr-staging')),
          ),
        ),
      );
      expect(
        () => validateFirebaseProjectId(DawrRuntimeMode.fake, 'anything'),
        returnsNormally,
      );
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
      expect(
        manifest,
        contains(
          'com.google.firebase.messaging.default_notification_channel_id',
        ),
      );
      expect(manifest, contains('android:value="dawr_queue_alerts"'));
      expect(
        manifest,
        contains('android:name="firebase_crashlytics_collection_enabled"'),
      );
      expect(manifest, contains('android:value="false"'));
    });

    test(
      'MainActivity registers high-importance dawr_queue_alerts channel',
      () {
        final mainActivity = File(
          'android/app/src/main/kotlin/com/dawr/dawr/MainActivity.kt',
        ).readAsStringSync();
        expect(mainActivity, contains('dawr_queue_alerts'));
        expect(mainActivity, contains('NotificationManager.IMPORTANCE_HIGH'));
        expect(mainActivity, contains('ensureQueueAlertsChannel'));
        expect(mainActivity, contains('dawr/notifications'));
      },
    );

    test('debug manifest scopes cleartext strictly to local and configured emulator hosts', () {
      final debugManifest = File('android/app/src/debug/AndroidManifest.xml')
          .readAsStringSync();
      expect(
        debugManifest,
        contains(
          'android:networkSecurityConfig="@xml/network_security_config"',
        ),
      );
      expect(
        debugManifest,
        isNot(contains('android:usesCleartextTraffic="true"')),
      );

      final releaseManifest = File(
        'android/app/src/release/AndroidManifest.xml',
      ).readAsStringSync();
      expect(releaseManifest, contains('android:usesCleartextTraffic="false"'));

      final profileManifest = File(
        'android/app/src/profile/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        profileManifest,
        isNot(contains('android:usesCleartextTraffic="true"')),
      );

      final appGradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(appGradle, contains('GenerateDebugNetworkSecurityConfigTask'));
      expect(
        appGradle,
        contains('<base-config cleartextTrafficPermitted="false" />'),
      );
      expect(appGradle, contains('DAWR_EMULATOR_HOST'));
      expect(appGradle, contains('"10.0.2.2", "127.0.0.1", "localhost"'));
      expect(appGradle, contains('withBuildType("debug")'));
      expect(appGradle, contains('addGeneratedSourceDirectory'));
    });

    test('release Gradle config enables R8 shrinking and conditional key.properties signing without tracking secrets', () {
      final appGradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(appGradle, contains('isMinifyEnabled = true'));
      expect(appGradle, contains('isShrinkResources = true'));
      expect(appGradle, contains('rootProject.file("key.properties")'));
      expect(appGradle, contains('create("release")'));
      expect(appGradle, contains('signingConfigs.getByName("release")'));
      expect(appGradle, contains('storeFile'));
      expect(appGradle, contains('storePassword'));
      expect(appGradle, contains('keyAlias'));
      expect(appGradle, contains('keyPassword'));

      final androidGitignore = File('android/.gitignore').readAsStringSync();
      expect(androidGitignore, contains('key.properties'));
      expect(androidGitignore, contains('*.jks'));
      expect(androidGitignore, contains('*.keystore'));

      final trackedSecrets = Process.runSync('git', const [
        'ls-files',
        '--',
        'android/key.properties',
        'android/app/key.properties',
        '**/*.jks',
        '**/*.keystore',
      ]);
      if (trackedSecrets.exitCode == 0) {
        expect((trackedSecrets.stdout as String).trim(), isEmpty);
      }
    });

    test('Gradle applies google-services and crashlytics conditionally and tracks no Firebase config files', () {
      final settings = File('android/settings.gradle.kts').readAsStringSync();
      final appGradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(settings, contains('com.google.gms.google-services'));
      expect(settings, contains('com.google.firebase.crashlytics'));
      expect(
        appGradle,
        contains(
          'val hasGoogleServicesConfig = file("google-services.json").exists()',
        ),
      );
      expect(appGradle, contains('if (hasGoogleServicesConfig)'));
      expect(
        appGradle,
        contains('apply(plugin = "com.google.firebase.crashlytics")'),
      );
      expect(appGradle, contains('if (!hasGoogleServicesConfig)'));
      expect(appGradle, contains('resValues = true'));
      expect(
        appGradle,
        contains('com.google.firebase.crashlytics.mapping_file_id'),
      );

      final tracked = Process.runSync('git', const [
        'ls-files',
        '--',
        'android/app/google-services.json',
        'lib/firebase_options.dart',
      ]);
      if (tracked.exitCode == 0) {
        expect((tracked.stdout as String).trim(), isEmpty);
      }
    });
  });
}
