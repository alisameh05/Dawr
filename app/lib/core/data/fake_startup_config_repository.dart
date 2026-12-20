import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';

/// Stateful in-memory [StartupConfigRepository] for isolated frontend runs
/// and tests (AD-11, SPEC-3.1.3).
final class FakeStartupConfigRepository implements StartupConfigRepository {
  FakeStartupConfigRepository({
    this._activated,
    this._cached,
    this._failFetch = false,
    this.delay = Duration.zero,
  });

  StartupConfig? _activated;
  StartupConfig? _cached;
  bool _failFetch;

  /// Optional simulated fetch latency for loading-state tests.
  final Duration delay;

  void setActivated(StartupConfig? config) => _activated = config;

  void setCached(StartupConfig? config) => _cached = config;

  void setFailFetch(bool failFetch) => _failFetch = failFetch;

  @override
  Future<StartupConfig> fetchStartupConfig() async {
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (!_failFetch) {
      final activated = _activated;
      if (activated != null) {
        _cached = activated;
        return activated;
      }
    }
    return _cached ?? StartupConfig.defaults;
  }
}
