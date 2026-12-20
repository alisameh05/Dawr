import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/startup_config_repository_contract.dart';

void main() {
  defineStartupConfigRepositoryContract(
    name: 'FakeStartupConfigRepository',
    createRepository: ({activated, cached, failFetch = false}) {
      final repo = FakeStartupConfigRepository(
        activated: activated,
        cached: cached,
        failFetch: failFetch,
      );
      return (
        repository: repo,
        setFailFetch: repo.setFailFetch,
        setActivated: repo.setActivated,
      );
    },
  );

  group('FakeStartupConfigRepository live scenario updates', () {
    test(
      'caches fetched activated config before a subsequent failure',
      () async {
        const activated = StartupConfig(
          maintenanceEnabled: true,
          maintenanceMessageAr: 'صيانة نشطة',
          maintenanceMessageEn: 'Active maintenance',
          minSupportedBuildNumber: 4,
          updateDownloadUrl: 'https://example.com/dawr-v4.apk',
        );
        final repo = FakeStartupConfigRepository(activated: activated);

        expect(await repo.fetchStartupConfig(), activated);

        repo
          ..setActivated(null)
          ..setFailFetch(true);
        expect(await repo.fetchStartupConfig(), activated);
      },
    );
  });

  group('StartupConfig', () {
    test('selects localized maintenance message with non-blank fallback', () {
      const bilingual = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: '  رسالة عربية  ',
        maintenanceMessageEn: '  English message  ',
        minSupportedBuildNumber: 1,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );
      expect(bilingual.messageFor('ar'), 'رسالة عربية');
      expect(bilingual.messageFor('ar-EG'), 'رسالة عربية');
      expect(bilingual.messageFor('en'), 'English message');

      const arabicOnly = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: 'صيانة',
        maintenanceMessageEn: '   ',
        minSupportedBuildNumber: 1,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );
      expect(arabicOnly.messageFor('en'), 'صيانة');

      const englishOnly = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: '',
        maintenanceMessageEn: 'Maintenance',
        minSupportedBuildNumber: 1,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );
      expect(englishOnly.messageFor('ar'), 'Maintenance');

      const blankBoth = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: ' ',
        maintenanceMessageEn: '',
        minSupportedBuildNumber: 1,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );
      expect(
        blankBoth.messageFor('ar'),
        StartupConfig.defaults.maintenanceMessageAr,
      );
      expect(
        blankBoth.messageFor('en'),
        StartupConfig.defaults.maintenanceMessageEn,
      );
    });

    test('parses only absolute HTTPS update URLs with a host', () {
      const valid = StartupConfig(
        maintenanceEnabled: false,
        maintenanceMessageAr: 'a',
        maintenanceMessageEn: 'b',
        minSupportedBuildNumber: 2,
        updateDownloadUrl:
            '  https://github.com/alisameh05/Dawr/releases/latest  ',
      );
      expect(
        valid.updateUri,
        Uri.parse('https://github.com/alisameh05/Dawr/releases/latest'),
      );

      for (final bad in [
        '',
        '   ',
        'http://github.com/alisameh05/Dawr/releases/latest',
        'javascript:alert(1)',
        'https://',
        '/releases/latest',
      ]) {
        final config = StartupConfig(
          maintenanceEnabled: false,
          maintenanceMessageAr: 'a',
          maintenanceMessageEn: 'b',
          minSupportedBuildNumber: 2,
          updateDownloadUrl: bad,
        );
        expect(
          config.updateUri,
          isNull,
          reason: 'Expected rejection for "$bad"',
        );
      }
    });
  });

  group('evaluateStartupGate', () {
    test('checks maintenance before minimum build', () {
      const config = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: 'صيانة',
        maintenanceMessageEn: 'Maintenance',
        minSupportedBuildNumber: 10,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );

      expect(
        evaluateStartupGate(config: config, installedBuildNumber: 1),
        isA<MaintenanceGateBlocked>(),
      );
    });

    test('blocks below minimum build and allows at or above', () {
      const config = StartupConfig(
        maintenanceEnabled: false,
        maintenanceMessageAr: 'صيانة',
        maintenanceMessageEn: 'Maintenance',
        minSupportedBuildNumber: 4,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );

      expect(
        evaluateStartupGate(config: config, installedBuildNumber: 3),
        isA<UpdateGateBlocked>()
            .having((d) => d.installedBuildNumber, 'installedBuildNumber', 3)
            .having(
              (d) => d.minSupportedBuildNumber,
              'minSupportedBuildNumber',
              4,
            ),
      );
      expect(
        evaluateStartupGate(config: config, installedBuildNumber: 4),
        isA<StartupGateAllowed>(),
      );
      expect(
        evaluateStartupGate(config: config, installedBuildNumber: 5),
        isA<StartupGateAllowed>(),
      );
    });

    test('treats non-positive remote minimum build as 1', () {
      const config = StartupConfig(
        maintenanceEnabled: false,
        maintenanceMessageAr: 'صيانة',
        maintenanceMessageEn: 'Maintenance',
        minSupportedBuildNumber: 0,
        updateDownloadUrl: 'https://example.com/dawr.apk',
      );

      expect(
        evaluateStartupGate(config: config, installedBuildNumber: 1),
        isA<StartupGateAllowed>(),
      );
    });
  });
}
