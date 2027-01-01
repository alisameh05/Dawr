import 'package:dawr/core/data/firebase_app_check_debug.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Compile-time guard keeping [DawrDebugAppCheckProvider] out of profile and
/// release AOT builds (`SC-13`, `AD-14`).
const AndroidAppCheckProvider Function()? _debugAndroidProviderFactory =
    (kDebugMode && !kReleaseMode) ? DawrDebugAppCheckProvider.create : null;

/// Thin SDK adapter seam over `FirebaseAppCheck` (`EXT-04`, `SC-13`, `AD-14`).
abstract interface class AppCheckClient {
  Future<void> activate({required AndroidAppCheckProvider providerAndroid});

  Future<void> setTokenAutoRefreshEnabled(bool isTokenAutoRefreshEnabled);
}

/// Production [AppCheckClient] backed by `firebase_app_check`.
final class FirebaseAppCheckClient implements AppCheckClient {
  FirebaseAppCheckClient(this._appCheck);

  final FirebaseAppCheck _appCheck;

  @override
  Future<void> activate({required AndroidAppCheckProvider providerAndroid}) =>
      _appCheck.activate(providerAndroid: providerAndroid);

  @override
  Future<void> setTokenAutoRefreshEnabled(bool isTokenAutoRefreshEnabled) =>
      _appCheck.setTokenAutoRefreshEnabled(isTokenAutoRefreshEnabled);
}

/// Activates Firebase App Check on startup (`EXT-04`, `SC-13`, `AD-14`).
///
/// The `kDebugMode && !kReleaseMode` guard is a Dart compile-time constant so
/// `AndroidDebugProvider` is completely tree-shaken out of profile/release AOT
/// builds (`dawr-prod`), and `config.mode != DawrRuntimeMode.prod` ensures
/// debug tokens are never used against production even in debug builds.
///
/// Activation failures are caught silently so `API-31` Remote Config and clear
/// GMS guidance still load on non-GMS or offline devices.
Future<void> activateDawrAppCheck(
  DawrRuntimeConfig config, {
  required FirebaseApp? app,
  AppCheckClient? client,
  bool isAndroid = true,
}) async {
  if (!config.usesFirebase || !isAndroid || (app == null && client == null)) {
    return;
  }

  final resolvedClient =
      client ?? FirebaseAppCheckClient(FirebaseAppCheck.instanceFor(app: app!));

  try {
    // Route through selectAndroidAppCheckProvider while keeping the
    // compile-time _debugAndroidProviderFactory guard so
    // DawrDebugAppCheckProvider is tree-shaken out of release AOT builds.
    final providerKind = selectAndroidAppCheckProvider(
      mode: config.mode,
      isDebugMode: kDebugMode,
      isReleaseMode: kReleaseMode,
    );
    final debugProvider = _debugAndroidProviderFactory;
    if (providerKind == DawrAppCheckProviderKind.debug &&
        debugProvider != null) {
      await resolvedClient.activate(providerAndroid: debugProvider());
      await resolvedClient.setTokenAutoRefreshEnabled(
        config.mode != DawrRuntimeMode.emulator,
      );
    } else {
      await resolvedClient.activate(
        providerAndroid: const AndroidPlayIntegrityProvider(),
      );
      await resolvedClient.setTokenAutoRefreshEnabled(true);
    }
  } catch (_) {
    // Non-GMS devices or offline startup still proceed to API-31 and surface
    // `app_check_failed` cleanly when Milestone 2 enforces App Check.
  }
}
