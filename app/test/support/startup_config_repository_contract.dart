import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Controllable [StartupConfigRepository] instance so SPEC-3.1 fakes and
/// SPEC-4.1 Firebase Remote Config adapters share one contract suite.
typedef StartupConfigRepositoryContractTarget = ({
  StartupConfigRepository repository,
  void Function(bool failFetch) setFailFetch,
  void Function(StartupConfig? activated) setActivated,
});

typedef StartupConfigRepositoryFactory =
    StartupConfigRepositoryContractTarget Function({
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
      final target = createRepository(
        activated: activatedConfig,
        cached: cachedConfig,
      );

      expect(await target.repository.fetchStartupConfig(), activatedConfig);
    });

    test('falls back to cached values when initial fetch fails', () async {
      final target = createRepository(
        activated: activatedConfig,
        cached: cachedConfig,
        failFetch: true,
      );

      expect(await target.repository.fetchStartupConfig(), cachedConfig);
    });

    test('retains previously activated values on the same instance after later failure', () async {
      final target = createRepository(
        activated: activatedConfig,
        cached: cachedConfig,
      );
      expect(await target.repository.fetchStartupConfig(), activatedConfig);

      target.setActivated(null);
      target.setFailFetch(true);
      expect(await target.repository.fetchStartupConfig(), activatedConfig);
    });

    test(
      'falls back to bundled defaults when offline without cached values',
      () async {
        final target = createRepository(failFetch: true);

        final config = await target.repository.fetchStartupConfig();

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
        expect(await withCache.repository.fetchStartupConfig(), cachedConfig);

        final empty = createRepository();
        expect(
          await empty.repository.fetchStartupConfig(),
          StartupConfig.defaults,
        );
      },
    );
  });
}
