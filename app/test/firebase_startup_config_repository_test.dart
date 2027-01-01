import 'dart:async';

import 'package:dawr/core/data/firebase_startup_config_repository.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:dawr/core/presentation/startup_providers.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/startup_config_repository_contract.dart';

final class _FakeRemoteConfigClient implements RemoteConfigClient {
  _FakeRemoteConfigClient({
    StartupConfig? activated,
    StartupConfig? cached,
    this.failFetch = false,
    this.failSettings = false,
    this.failDefaults = false,
    this.failRead = false,
    this.hangFetch = false,
  }) : _remoteActivated = activated,
       _localActivated = cached == null ? null : _toMap(cached);

  StartupConfig? _remoteActivated;
  Map<String, Object>? _localActivated;
  Map<String, Object> _defaults = const {};

  bool failFetch;
  bool failSettings;
  bool failDefaults;
  bool failRead;
  bool hangFetch;

  Duration? recordedFetchTimeout;
  Duration? recordedMinimumFetchInterval;
  Map<String, Object>? recordedDefaults;
  int settingsCalls = 0;
  int defaultsCalls = 0;
  int fetchCalls = 0;
  Completer<bool>? _hungCompleter;

  void setRemoteActivated(StartupConfig? config) => _remoteActivated = config;

  void releaseHungFetch() {
    final completer = _hungCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(false);
    }
  }

  static Map<String, Object> _toMap(StartupConfig config) =>
      startupConfigToRemoteDefaults(config);

  Object? _read(String key) {
    if (failRead) {
      throw FirebaseException(plugin: 'firebase_remote_config', code: 'boom');
    }
    final local = _localActivated;
    if (local != null && local.containsKey(key)) return local[key];
    return _defaults[key];
  }

  @override
  Future<void> setConfigSettings({
    required Duration fetchTimeout,
    required Duration minimumFetchInterval,
  }) async {
    settingsCalls++;
    if (failSettings) {
      throw FirebaseException(
        plugin: 'firebase_remote_config',
        code: 'internal',
      );
    }
    recordedFetchTimeout = fetchTimeout;
    recordedMinimumFetchInterval = minimumFetchInterval;
  }

  @override
  Future<void> setDefaults(Map<String, Object> defaults) async {
    defaultsCalls++;
    if (failDefaults) {
      throw FirebaseException(
        plugin: 'firebase_remote_config',
        code: 'internal',
      );
    }
    recordedDefaults = Map<String, Object>.from(defaults);
    _defaults = recordedDefaults!;
  }

  @override
  Future<bool> fetchAndActivate() async {
    fetchCalls++;
    if (hangFetch) {
      _hungCompleter = Completer<bool>();
      return _hungCompleter!.future;
    }
    if (failFetch) {
      throw FirebaseException(
        plugin: 'firebase_remote_config',
        code: 'network-error',
      );
    }
    final remote = _remoteActivated;
    if (remote == null) return false;
    _localActivated = _toMap(remote);
    return true;
  }

  @override
  bool getBool(String key) {
    final value = _read(key);
    return value is bool ? value : false;
  }

  @override
  int getInt(String key) {
    final value = _read(key);
    return value is int ? value : 0;
  }

  @override
  String getString(String key) {
    final value = _read(key);
    return value is String ? value : '';
  }
}

void main() {
  defineStartupConfigRepositoryContract(
    name: 'FirebaseStartupConfigRepository',
    createRepository: ({activated, cached, failFetch = false}) {
      final client = _FakeRemoteConfigClient(
        activated: activated,
        cached: cached,
        failFetch: failFetch,
      );
      final repo = FirebaseStartupConfigRepository.forMode(
        client: client,
        mode: DawrRuntimeMode.prod,
      );
      return (
        repository: repo,
        setFailFetch: (fail) => client.failFetch = fail,
        setActivated: client.setRemoteActivated,
      );
    },
  );

  group('FirebaseStartupConfigRepository API-31 configuration', () {
    test(
      'sets 10s timeout, 15 min prod interval, and bundled defaults once',
      () async {
        final client = _FakeRemoteConfigClient();
        final repo = FirebaseStartupConfigRepository.forMode(
          client: client,
          mode: DawrRuntimeMode.prod,
        );

        final first = await repo.fetchStartupConfig();
        final second = await repo.fetchStartupConfig();

        expect(first, StartupConfig.defaults);
        expect(second, StartupConfig.defaults);
        expect(client.recordedFetchTimeout, const Duration(seconds: 10));
        expect(
          client.recordedMinimumFetchInterval,
          const Duration(minutes: 15),
        );
        expect(client.recordedDefaults, {
          'maintenance_enabled': false,
          'maintenance_message_ar': StartupConfig.defaults.maintenanceMessageAr,
          'maintenance_message_en': StartupConfig.defaults.maintenanceMessageEn,
          'min_supported_build_number': 1,
          'update_download_url': StartupConfig.defaults.updateDownloadUrl,
        });
        expect(client.settingsCalls, 1);
        expect(client.defaultsCalls, 1);
        expect(client.fetchCalls, 2);
      },
    );

    test('sets 5 min minimum fetch interval in staging', () async {
      final client = _FakeRemoteConfigClient();
      final repo = FirebaseStartupConfigRepository.forMode(
        client: client,
        mode: DawrRuntimeMode.staging,
      );

      await repo.fetchStartupConfig();

      expect(client.recordedFetchTimeout, StartupConfigLimits.fetchTimeout);
      expect(client.recordedMinimumFetchInterval, const Duration(minutes: 5));
    });

    test(
      'evaluates active maintenance notice and minimum build block',
      () async {
        const maintenance = StartupConfig(
          maintenanceEnabled: true,
          maintenanceMessageAr: 'صيانة طارئة.',
          maintenanceMessageEn: 'Emergency maintenance.',
          minSupportedBuildNumber: 1,
          updateDownloadUrl:
              'https://github.com/alisameh05/Dawr/releases/latest',
        );
        final client = _FakeRemoteConfigClient(activated: maintenance);
        final repo = FirebaseStartupConfigRepository.forMode(
          client: client,
          mode: DawrRuntimeMode.prod,
        );

        final fetched = await repo.fetchStartupConfig();
        expect(fetched, maintenance);
        expect(
          evaluateStartupGate(config: fetched, installedBuildNumber: 10),
          isA<MaintenanceGateBlocked>(),
        );

        const minBuild = StartupConfig(
          maintenanceEnabled: false,
          maintenanceMessageAr: 'صيانة',
          maintenanceMessageEn: 'Maintenance',
          minSupportedBuildNumber: 7,
          updateDownloadUrl:
              'https://github.com/alisameh05/Dawr/releases/latest',
        );
        client.setRemoteActivated(minBuild);
        final updated = await repo.fetchStartupConfig();
        expect(updated, minBuild);
        expect(
          evaluateStartupGate(config: updated, installedBuildNumber: 6),
          isA<UpdateGateBlocked>(),
        );
        expect(
          evaluateStartupGate(config: updated, installedBuildNumber: 7),
          isA<StartupGateAllowed>(),
        );
      },
    );

    test('degrades cleanly to cached config when fetch times out', () async {
      const cached = StartupConfig(
        maintenanceEnabled: true,
        maintenanceMessageAr: 'صيانة مخزنة.',
        maintenanceMessageEn: 'Cached notice.',
        minSupportedBuildNumber: 3,
        updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
      );
      final client = _FakeRemoteConfigClient(cached: cached, hangFetch: true);
      addTearDown(client.releaseHungFetch);
      final repo = FirebaseStartupConfigRepository(
        client: client,
        fetchTimeout: const Duration(milliseconds: 25),
      );

      final result = await repo.fetchStartupConfig();
      expect(result, cached);
    });

    test(
      'falls back to defaults when settings/defaults fail and no cache exists',
      () async {
        final client = _FakeRemoteConfigClient(
          failSettings: true,
          failDefaults: true,
          failFetch: true,
        );
        final repo = FirebaseStartupConfigRepository(client: client);

        expect(await repo.fetchStartupConfig(), StartupConfig.defaults);
        expect(client.settingsCalls, 1);
        expect(client.defaultsCalls, 1);

        // Retries setup on the next check after prior setup failure.
        client
          ..failSettings = false
          ..failDefaults = false
          ..failFetch = false;
        expect(await repo.fetchStartupConfig(), StartupConfig.defaults);
        expect(client.settingsCalls, 2);
        expect(client.defaultsCalls, 2);
      },
    );

    testWidgets(
      'startupConfigProvider resolves to cached maintenance config when fetch hangs',
      (tester) async {
        const cached = StartupConfig(
          maintenanceEnabled: true,
          maintenanceMessageAr: 'صيانة مخزنة.',
          maintenanceMessageEn: 'Cached maintenance notice.',
          minSupportedBuildNumber: 3,
          updateDownloadUrl:
              'https://github.com/alisameh05/Dawr/releases/latest',
        );
        final client = _FakeRemoteConfigClient(cached: cached, hangFetch: true);
        final repo = FirebaseStartupConfigRepository(client: client);
        final container = ProviderContainer(
          overrides: [startupConfigRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(() {
          client.releaseHungFetch();
          container.dispose();
        });

        final future = container.read(startupConfigProvider.future);
        await tester.pump(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 1));
        expect(await future, cached);
      },
    );

    test('falls back to defaults when SDK getters throw', () async {
      final client = _FakeRemoteConfigClient(failRead: true);
      final repo = FirebaseStartupConfigRepository(client: client);

      expect(await repo.fetchStartupConfig(), StartupConfig.defaults);
    });
  });
}
