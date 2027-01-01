import 'package:dawr/core/data/firebase_startup_config_repository.dart';
import 'package:dawr/core/domain/startup_config.dart';
import 'package:dawr/core/domain/startup_config_repository.dart';
import 'package:dawr/core/presentation/firebase_providers.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Replaceable API-31 startup config source backed by Firebase Remote Config
/// by default; overridden in tests, emulator mode, and debug fake mode.
final startupConfigRepositoryProvider = Provider<StartupConfigRepository>((
  ref,
) {
  final runtimeConfig = ref.watch(dawrRuntimeConfigProvider);
  return FirebaseStartupConfigRepository.forMode(
    client: FirebaseRemoteConfigClient(FirebaseRemoteConfig.instance),
    mode: runtimeConfig.mode,
  );
});

/// Resolves [StartupConfig] safely within [StartupConfigLimits.fetchTimeout]
/// (plus a safety margin so the repository's own deadline always expires first
/// and returns cached values before this fallback triggers).
final startupConfigProvider = FutureProvider<StartupConfig>((ref) async {
  try {
    return await ref
        .watch(startupConfigRepositoryProvider)
        .fetchStartupConfig()
        .timeout(StartupConfigLimits.fetchTimeout + const Duration(seconds: 2));
  } catch (_) {
    return StartupConfig.defaults;
  }
});
