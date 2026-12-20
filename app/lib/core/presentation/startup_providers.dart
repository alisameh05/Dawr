import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Replaceable API-31 startup config source; overridden with Firebase Remote
/// Config in SPEC-4.1 and with scenario fakes in tests.
final startupConfigRepositoryProvider = Provider<StartupConfigRepository>(
  (ref) => FakeStartupConfigRepository(),
);

/// Resolves [StartupConfig] safely within [StartupConfigLimits.fetchTimeout]
/// so a slow or failing fetch never blocks launch (API-31, TR-22).
final startupConfigProvider = FutureProvider<StartupConfig>((ref) async {
  try {
    return await ref
        .watch(startupConfigRepositoryProvider)
        .fetchStartupConfig()
        .timeout(StartupConfigLimits.fetchTimeout);
  } catch (_) {
    return StartupConfig.defaults;
  }
});
