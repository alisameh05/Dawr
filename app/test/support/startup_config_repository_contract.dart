import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Factory supplied by each [StartupConfigRepository] implementation so
/// SPEC-3.1 fakes and SPEC-4.1 Firebase Remote Config adapters share one suite.
typedef StartupConfigRepositoryFactory = StartupConfigRepository Function({
  StartupConfig? activated,
  StartupConfig? cached,
  bool failFetch,
});

/// Runs the API-31 fallback contract against any [StartupConfigRepository].
void defineStartupConfigRepositoryContract({
  required String name,
  required StartupConfigRepositoryFactory createRepository,
}) {
  const cachedConfig = StartupConfig(
    maintenanceEnabled: true,
    maintenanceMessageAr: 'رسالة صيانة مخزنة مؤقتًا.',
    maintenanceMessageEn: 'Cached maintenance notice.',
    minSupportedBuildNumber: 3,
    updateDownloadUrl: 'https://example.com/cached/dawr.apk',
  );
  const activatedConfig = StartupConfig(
    maintenanceEnabled: false,
    maintenanceMessageAr: 'رسالة صيانة مفعلة.',
    maintenanceMessageEn: 'Activated maintenance notice.',
    minSupportedBuildNumber: 5,
    updateDownloadUrl: 'https://example.com/activated/dawr.apk',
  );

  group('$name StartupConfigRepository contract', () {
    test('returns activated values ahead of cached and defaults', () async {
      final repo = createRepository(
        activated: activatedConfig,
        cached: cachedConfig,
      );

      expect(await repo.fetchStartupConfig(), activatedConfig);
    });

    test('falls back to cached values when initial fetch fails', () async {
      final repo = createRepository(
        activated: activatedConfig,
        cached: cachedConfig,
        failFetch: true,
      );

      expect(await repo.fetchStartupConfig(), cachedConfig);
    });

    test(
      'retains previously activated values as cached fallback on later failure',
      () async {
        final repo = createRepository(
          activated: activatedConfig,
          cached: cachedConfig,
        );
        expect(await repo.fetchStartupConfig(), activatedConfig);

        final offlineRepo = createRepository(
          cached: activatedConfig,
          failFetch: true,
        );
        expect(await offlineRepo.fetchStartupConfig(), activatedConfig);
      },
    );

    test(
      'falls back to bundled defaults when offline without cached values',
      () async {
        final repo = createRepository(failFetch: true);

        final config = await repo.fetchStartupConfig();

        expect(config, StartupConfig.defaults);
        expect(config.maintenanceEnabled, isFalse);
        expect(config.minSupportedBuildNumber, 1);
        expect(config.messageFor('ar'), isNotEmpty);
        expect(config.messageFor('en'), isNotEmpty);
        expect(Uri.tryParse(config.updateDownloadUrl)?.scheme, 'https');
      },
    );

    test(
      'falls back to cached values then defaults when no values are activated',
      () async {
        final withCache = createRepository(cached: cachedConfig);
        expect(await withCache.fetchStartupConfig(), cachedConfig);

        final empty = createRepository();
        expect(await empty.fetchStartupConfig(), StartupConfig.defaults);
      },
    );
  });
}
