import 'package:dawr/core/domain/startup_config.dart';

/// Contract fetch timings for Firebase Remote Config (API-31, AD-09).
abstract final class StartupConfigLimits {
  static const fetchTimeout = Duration(seconds: 10);
  static const prodMinimumFetchInterval = Duration(minutes: 15);
  static const stagingMinimumFetchInterval = Duration(minutes: 5);
}

/// Reads launch-time maintenance and minimum build settings (API-31).
abstract interface class StartupConfigRepository {
  /// Returns activated values on success, otherwise falls back to cached values
  /// and then [StartupConfig.defaults]. Fetch failures must never throw.
  Future<StartupConfig> fetchStartupConfig();
}
