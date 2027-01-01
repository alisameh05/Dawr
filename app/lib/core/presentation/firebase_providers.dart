import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Active compile-time runtime configuration resolved in `main` (and overridden
/// explicitly in `dawrRoot` or tests).
final dawrRuntimeConfigProvider = Provider<DawrRuntimeConfig>(
  (ref) => DawrRuntimeConfig.fromEnvironment(isDebugMode: kDebugMode),
);

/// Shared `europe-west3` Callable Cloud Functions client (`AD-01`, `API.md`).
final dawrCallableClientProvider = Provider<DawrCallableClient>(
  (ref) => DawrCallableClient(
    functions: FirebaseFunctions.instanceFor(region: DawrEmulatorConfig.region),
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  ),
);
