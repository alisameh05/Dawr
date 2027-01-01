import 'package:dawr/core/domain/runtime_config.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';

/// Firebase Remote Config parameter keys matching `API-31` in `docs/API.md`.
abstract final class RemoteConfigKeys {
  static const String maintenanceEnabled = 'maintenance_enabled';
  static const String maintenanceMessageAr = 'maintenance_message_ar';
  static const String maintenanceMessageEn = 'maintenance_message_en';
  static const String minSupportedBuildNumber = 'min_supported_build_number';
  static const String updateDownloadUrl = 'update_download_url';
}

/// Converts [defaults] to the exact `API-31` Remote Config defaults map.
Map<String, Object> startupConfigToRemoteDefaults(StartupConfig defaults) => {
  RemoteConfigKeys.maintenanceEnabled: defaults.maintenanceEnabled,
  RemoteConfigKeys.maintenanceMessageAr: defaults.maintenanceMessageAr,
  RemoteConfigKeys.maintenanceMessageEn: defaults.maintenanceMessageEn,
  RemoteConfigKeys.minSupportedBuildNumber: defaults.minSupportedBuildNumber,
  RemoteConfigKeys.updateDownloadUrl: defaults.updateDownloadUrl,
};

/// Thin SDK adapter seam over `FirebaseRemoteConfig` (`EXT-05`, `API-31`).
abstract interface class RemoteConfigClient {
  Future<void> setConfigSettings({
    required Duration fetchTimeout,
    required Duration minimumFetchInterval,
  });

  Future<void> setDefaults(Map<String, Object> defaults);

  Future<bool> fetchAndActivate();

  bool getBool(String key);

  int getInt(String key);

  String getString(String key);
}

/// Production [RemoteConfigClient] backed by `firebase_remote_config`.
final class FirebaseRemoteConfigClient implements RemoteConfigClient {
  FirebaseRemoteConfigClient(this._remoteConfig);

  final FirebaseRemoteConfig _remoteConfig;

  @override
  Future<void> setConfigSettings({
    required Duration fetchTimeout,
    required Duration minimumFetchInterval,
  }) => _remoteConfig.setConfigSettings(
    RemoteConfigSettings(
      fetchTimeout: fetchTimeout,
      minimumFetchInterval: minimumFetchInterval,
    ),
  );

  @override
  Future<void> setDefaults(Map<String, Object> defaults) =>
      _remoteConfig.setDefaults(defaults);

  @override
  Future<bool> fetchAndActivate() => _remoteConfig.fetchAndActivate();

  @override
  bool getBool(String key) => _remoteConfig.getBool(key);

  @override
  int getInt(String key) => _remoteConfig.getInt(key);

  @override
  String getString(String key) => _remoteConfig.getString(key);
}

/// Live `Firebase Remote Config` implementation of [StartupConfigRepository]
/// (`API-31`, `EXT-05`, `TR-22`, `AD-09`).
///
/// Configures a `10s` fetch timeout, `15 min` minimum fetch interval in `prod`
/// and `5 min` in `staging`, applies [StartupConfig.defaults], and degrades
/// silently to last activated/cached values or defaults without throwing.
final class FirebaseStartupConfigRepository implements StartupConfigRepository {
  FirebaseStartupConfigRepository({
    required this._client,
    this._fetchTimeout = StartupConfigLimits.fetchTimeout,
    this._minimumFetchInterval = StartupConfigLimits.prodMinimumFetchInterval,
    this._defaults = StartupConfig.defaults,
  });

  /// Resolves the `API-31` minimum fetch interval for [mode].
  factory FirebaseStartupConfigRepository.forMode({
    required RemoteConfigClient client,
    required DawrRuntimeMode mode,
    Duration fetchTimeout = StartupConfigLimits.fetchTimeout,
    StartupConfig defaults = StartupConfig.defaults,
  }) => FirebaseStartupConfigRepository(
    client: client,
    fetchTimeout: fetchTimeout,
    minimumFetchInterval: minimumFetchIntervalForMode(mode),
    defaults: defaults,
  );

  static Duration minimumFetchIntervalForMode(DawrRuntimeMode mode) =>
      mode == DawrRuntimeMode.staging
      ? StartupConfigLimits.stagingMinimumFetchInterval
      : StartupConfigLimits.prodMinimumFetchInterval;

  final RemoteConfigClient _client;
  final Duration _fetchTimeout;
  final Duration _minimumFetchInterval;
  final StartupConfig _defaults;

  bool _settingsApplied = false;
  bool _defaultsApplied = false;

  @override
  Future<StartupConfig> fetchStartupConfig() async {
    final elapsed = Stopwatch()..start();

    Duration remainingTimeout() {
      final remaining = _fetchTimeout - elapsed.elapsed;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    if (!_settingsApplied) {
      try {
        await _client
            .setConfigSettings(
              fetchTimeout: _fetchTimeout,
              minimumFetchInterval: _minimumFetchInterval,
            )
            .timeout(remainingTimeout());
        _settingsApplied = true;
      } catch (_) {
        // Offline or platform error; keep trying defaults and cached reads.
      }
    }

    if (!_defaultsApplied) {
      try {
        await _client
            .setDefaults(startupConfigToRemoteDefaults(_defaults))
            .timeout(remainingTimeout());
        _defaultsApplied = true;
      } catch (_) {
        // Guarded below when reading fields so missing defaults stay safe.
      }
    }

    try {
      await _client.fetchAndActivate().timeout(remainingTimeout());
    } catch (_) {
      // Offline launches, timeouts, and fetch errors fall back silently.
    }

    return _readCurrentConfig();
  }

  StartupConfig _readCurrentConfig() {
    try {
      final maintenanceEnabled = _client.getBool(
        RemoteConfigKeys.maintenanceEnabled,
      );
      final rawMessageAr = _client.getString(
        RemoteConfigKeys.maintenanceMessageAr,
      );
      final rawMessageEn = _client.getString(
        RemoteConfigKeys.maintenanceMessageEn,
      );
      final rawMinBuild = _client.getInt(
        RemoteConfigKeys.minSupportedBuildNumber,
      );
      final rawUpdateUrl = _client.getString(
        RemoteConfigKeys.updateDownloadUrl,
      );

      if (!_defaultsApplied) {
        return StartupConfig(
          maintenanceEnabled: maintenanceEnabled,
          maintenanceMessageAr: rawMessageAr.isEmpty
              ? _defaults.maintenanceMessageAr
              : rawMessageAr,
          maintenanceMessageEn: rawMessageEn.isEmpty
              ? _defaults.maintenanceMessageEn
              : rawMessageEn,
          minSupportedBuildNumber: rawMinBuild < 1
              ? _defaults.minSupportedBuildNumber
              : rawMinBuild,
          updateDownloadUrl: rawUpdateUrl.isEmpty
              ? _defaults.updateDownloadUrl
              : rawUpdateUrl,
        );
      }

      return StartupConfig(
        maintenanceEnabled: maintenanceEnabled,
        maintenanceMessageAr: rawMessageAr,
        maintenanceMessageEn: rawMessageEn,
        minSupportedBuildNumber: rawMinBuild,
        updateDownloadUrl: rawUpdateUrl,
      );
    } catch (_) {
      return _defaults;
    }
  }
}
