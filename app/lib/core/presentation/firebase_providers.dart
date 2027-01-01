import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Active compile-time runtime configuration resolved in `main` (and overridden
/// explicitly in `dawrRoot` or tests).
final dawrRuntimeConfigProvider = Provider<DawrRuntimeConfig>(
  (ref) => DawrRuntimeConfig.fromEnvironment(isDebugMode: kDebugMode),
);

/// Default [FirebaseAuth] SDK instance backing `authRepositoryProvider`.
final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);

/// Default [FirebaseFirestore] SDK instance backing read-only repositories.
final firebaseFirestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

/// Default `europe-west3` [FirebaseFunctions] SDK instance backing Callables.
final firebaseFunctionsProvider = Provider<FirebaseFunctions>(
  (ref) => FirebaseFunctions.instanceFor(region: DawrEmulatorConfig.region),
);

/// Default [FirebaseRemoteConfig] SDK instance backing
/// `startupConfigRepositoryProvider`.
final firebaseRemoteConfigProvider = Provider<FirebaseRemoteConfig>(
  (ref) => FirebaseRemoteConfig.instance,
);

/// Shared `europe-west3` Callable Cloud Functions client (`AD-01`, `API.md`).
final dawrCallableClientProvider = Provider<DawrCallableClient>(
  (ref) => DawrCallableClient(
    functions: ref.watch(firebaseFunctionsProvider),
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  ),
);
